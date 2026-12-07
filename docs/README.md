# Financial KYC/AML Agent

The Financial KYC/AML Agent runs on your project's operator API: you send it one customer or one transaction, it asks a platform-hosted model for a risk score, and it queues the result as a proposal that an admin approves in the platform approval queue before it becomes a record. It adds routes for customer checks (KYC), transaction monitoring (AML), SAR drafts, compliance cases, a customer risk score, the screening lists you load and erasure of one customer's records. It screens customer names against the lists you load and against nothing else. It connects to no system outside the platform.

This page is for the evaluator and the integrator. The task-by-task path is in [usage-guide.md](usage-guide.md). Every route, record and error is in [api-reference.md](api-reference.md).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

The first call is `POST /kyc/evaluate`. It needs the following in place.

- **The extension is installed and enabled** in the project (section 3). The routes answer only in that project.
- **An operator token with `PROJECT_EDITOR`**, sent as `Authorization: Bearer`. Export it as `K9O_OPERATOR_TOKEN`.
- **An admin** of the same project, who approves each proposal in the platform approval queue (the Approvals page of the Console).
- **A sanctions list loaded** through `PUT /screening/lists/<list-id>` (section 4). Without one, `POST /kyc/evaluate` holds the case with the reason `screening not configured`.
- **The four collections the agent proposes into**: `kyc_cases`, `aml_findings`, `sar_drafts` and `compliance_cases` (section 6). The manifest grants the extension `documents` propose, read and delete on them. They hold no records until a proposal is approved, and reads return approved records only.
- **The environment variables set:** `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([section 8](#8-placeholders)).

`POST /kyc/evaluate` requires `customer_id` (1 to 128 characters), `jurisdiction` (one of `US`, `EU`, `UK`, `SG`, `CA`, `AU`) and `application_data` with `full_name` and `nationality`. The fields, the answer and the errors are in [api-reference.md](api-reference.md#post-kycevaluate). The usage guide walks the first task step by step: [Send a customer and read the proposal](usage-guide.md#1-send-a-customer-and-read-the-proposal).

Make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X POST "$BASE/kyc/evaluate" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "customer_id": "cust-1001",
  "jurisdiction": "UK",
  "application_data": {
    "full_name": "Ada Example",
    "nationality": "GB",
    "national_id_redacted": "****1234"
  },
  "identity_documents": [
    "file-1",
    "file-2"
  ]
}'
```

The [usage guide](usage-guide.md) walks through each task, and [snippets/illustrative/evaluate-a-customer.sh](snippets/illustrative/evaluate-a-customer.sh) is the complete script for this call.

## 2. What it does and does not do

**It does**

- Takes one customer in the request body (`POST /kyc/evaluate`), screens the name against the lists you load, asks the model for a risk score and risk factors, applies fixed decision rules and queues a KYC case proposal. The decision is `approve` or `edd_required` (enhanced due diligence).
- Holds a customer when sanctions screening has no list to run against. With no sanctions list loaded, the screening stage does not pass: the case is queued with the decision `held` and the reason `screening not configured`, the model is not called, and the response reports the sanctions stage as `not_configured`.
- Screens against the lists you load. You load each list through `PUT /screening/lists/<list-id>`, in one format per list (see [Screening lists](#screening-lists)). `GET /screening/lists` shows what is loaded.
- Stores the customer names you send with `PUT /screening/customers` and, once an administrator turns on the daily re-screen (off by default), compares each stored name once a day with the lists as they are loaded now. Each name that matches is proposed as an open compliance case for a compliance officer to approve (see [Daily re-screen](#daily-re-screen)). The re-screen calls no model and sends no message.
- Takes one transaction in the request body (`POST /aml/evaluate`), tests it against five fixed patterns, asks the model for a risk score and queues an AML finding proposal. The action is `file_sar`, `monitor` or `no_action`.
- Drafts a suspicious activity report (SAR) for an approved case from the customer's approved AML findings, and refuses a draft that cites none of them.
- Queues proposals to open a case, to close or escalate a case, and to record the filing of a SAR.
- Reads approved cases, SARs and case details back, and computes a customer's risk score from approved records.
- Removes the records it holds for one customer (`DELETE /customers/<customer-id>/records`, project admin), except filed SARs.
- Answers the platform's subject-erasure call (`POST /erasure/subject`) with counts of what it erased and of what it could not match to the subject.
- Shows a read-only Console page at `/extensions/financial-kyc-aml-agent/*`. It reads, through the Console and as the signed-in operator, the approved cases (`GET /cases`, filtered by status, with Show more), one case with its linked records (`GET /cases/<case-id>`), the approved SARs (`GET /sar`, filtered by status) and the screening lists you loaded (`GET /screening/lists`). It has links to Approvals and the Audit log. It writes nothing: evaluations, SAR drafts and filings, case changes and list loads stay calls to the routes in this document, and their proposals are decided in Approvals. It shows no risk timeline and no alert feed, because no read route returns them.

**It does not**

- Write anything on its own authority. Every KYC, AML, SAR and case route queues a proposal and answers `queued`. Nothing is stored until an admin approves it in the platform approval queue. "Approved" means an admin approved the proposal. It does not mean a person in a named compliance role. With the project's governance set to permissive, one admin can approve their own request.
- Approve a customer automatically. Every decision is a proposal.
- Ship, fetch or update a list. It holds only the lists you load, and what a list covers is what you load into it. It makes no claim of coverage of any named list and no claim of sanctions compliance.
- Screen for politically exposed persons (PEP) unless you load a PEP list and `pep_database_enabled` is on. With none loaded, or with the setting off, PEP screening is off and the response reports `off`, never a clear and never "no hit".
- Match like a licensed screening provider. It has two name-matching methods, whole-word (the default) and fuzzy (section 4). Neither is a licensed screening provider's matching, and no accuracy is claimed for either: a fuzzy match finds more names and more of what it finds is not the same person, and a whole-word match misses a name written another way. Check both against names you know before relying on them.
- Guarantee the list file layouts. The `ofac_sdn_csv`, `eu_csv`, `un_xml` and `uk_ofsi_csv` parsers are tested against sample files written for the tests, not against files published by the list owners. Check a load with `GET /screening/lists`, which shows the entry count and the number of entries skipped.
- Search media or call an identity provider. No media source is read and no identity check runs; the model's risk score is the only signal besides the lists and the high-risk country list.
- Read identity documents. `identity_documents` takes file ids; the agent counts them and stores the count. It holds no file permission.
- Pull customers or transactions from a source. It takes them from the request body, and the names you store for the daily re-screen only from `PUT /screening/customers`. It does not subscribe to a transaction stream or a form.
- Transmit anything to a regulator. A "filed" SAR is a proposal to record the filing. Filing with a regulator happens outside this extension.
- Accept a model in the request. The model is the install setting `default_inference_model` (`phi-3-mini` unless an administrator changes it). A `model` field in a body is ignored.
- Let you change the prompts, the decision rules or the pattern thresholds. They are fixed in the extension.
- Promise an audit event for a run. The daily re-screen tries to emit one audit event per run; the emit is best effort, a failed emit does not change the run, and nothing relies on it. The agent writes no other event of its own and does not read your core banking system.
- Return a `decline` decision. The decision rules produce `approve` or `edd_required`.

## 3. Requirements

| Need | Detail |
|---|---|
| Project | A project with the extension installed. The extension runs as one sandbox function, `bff`, on the Bun runtime. Version 1.8.4. |
| Caller | An operator token: the access token from a Console sign-in or from CLI device login. A personal access token is refused. Reads need `PROJECT_VIEWER`, every proposing route needs `PROJECT_EDITOR`, loading, replacing or removing a screening list and erasure need `PROJECT_ADMIN`. |
| Approver | An admin of the same project, working in the Approvals page of the Console. The proposal is the request; the approval queue is the control. |
| Gate token | `POST /sar/<sar-id>/file` is the irreversible action `sar_file`. The gateway requires a gate token in the `X-K9O-Gate-Token` header and answers `K9O_GATE_REQUIRED` (403) without one. |
| Model | `phi-3-mini`, hosted by the platform. `mistral-7b` is declared compatible and is used only when an administrator sets `default_inference_model` to it and lists it in `inference_models_allowlist`. |
| Vault, external accounts | None. |
| Permissions it holds | `documents` propose, read and delete on its four collections; `ai` generate; `tables` read and write on its own schema. It holds no write, file, user or webhook permission. |
| To run the snippets | `curl`. |

## 4. Install and configure

Install the extension from the catalogue into the project. Screening is configured by loading lists (the section after the table). The manifest declares eight install settings, all protected: two for the daily re-screen, two for name matching, one for the PEP stage, two for the model and one for the audit of model calls. A change to any of them needs a fresh step-up.

| Setting | Type | Default | What it does |
|---|---|---|---|
| `scheduled_screening_recheck_enabled` | yes or no | off | Turns the daily re-screen on. While it is off, or while the setting cannot be read, the daily re-screen does nothing. |
| `rescreen_max_proposals` | whole number, 1 to 100 | 25 | The most cases one daily run proposes. It is read only while the re-screen is on. A value outside the range, or not a whole number, stops the re-screen until it is corrected. |
| `screening_match_method` | `word_boundary` or `fuzzy` | `word_boundary` | How a customer name is compared with the lists, for every screening, the daily re-screen included. See Name matching below. A value that cannot be read stops screening and the daily re-screen; nothing falls back to another method. |
| `fuzzy_min_similarity` | whole number, 70 to 100 | 85 | The least similarity, in percent, at which `fuzzy` pairs a word of a list entry with a word of the name. 100 accepts only identical words. A value outside the range, or not a whole number, stops screening and the daily re-screen until it is corrected. |
| `pep_database_enabled` | yes or no | on | Whether names are compared with the PEP lists you load. Off weakens the control: the PEP stage is reported as `off` even with a PEP list loaded, and a person on a PEP list is not flagged. Sanctions screening is not affected. A value that cannot be read stops screening and the daily re-screen. |
| `inference_models_allowlist` | list of `phi-3-mini`, `mistral-7b` | `phi-3-mini` | The models the agent may call. The default model must be on the list; if it is not, or the list is empty, the model routes answer 409 and nothing is sent to the model. A value that cannot be read answers 503. |
| `default_inference_model` | `phi-3-mini` or `mistral-7b` | `phi-3-mini` | The model every KYC evaluation, AML evaluation and SAR draft uses. A request never selects a model. The daily re-screen calls no model. |
| `audit_inference_execution_enabled` | yes or no | off | When on, each model call tries to emit one audit event with the route, the model and the outcome. The emit is best effort and the platform stores no extension audit event yet. |

| Fixed behaviour | Value |
|---|---|
| Model | The install setting `default_inference_model` (`phi-3-mini` unless changed), for every route that calls a model. |
| Model output cap | 2048 tokens per call. |
| High-risk countries | `IR`, `KP`, `SY`, `RU`, `MM`. A KYC nationality or an AML counterparty country in this list is flagged. |
| KYC rule | `held` when no sanctions list is loaded. Otherwise `edd_required` when a loaded sanctions list matches, a loaded PEP list matches or the score is 70 or more; else `approve`. |
| AML action | `file_sar` at a score of 70 or more, `monitor` at 40 to 69, `no_action` below 40. |
| Unparseable model answer | KYC scores 75 and becomes `edd_required`. AML scores 80 and becomes `file_sar`. |
| Risk score on the wire | 0 to 1. The model scores 0 to 100 and the routes divide by 100. |

### Screening lists

You load each list with `PUT /screening/lists/<list-id>` (project admin). The body carries `kind` (`sanctions` or `pep`), `format` and `content`, the text of the list file. A list has exactly one format. A list id is 1 to 64 characters: lower-case letters, digits and hyphens. Loading an id that exists replaces that list; the previous load stays in use until the replacement is stored in full. You can load several lists of each kind, and a name is checked against all of them.

| `format` | What the agent reads |
|---|---|
| `plain_text` | One name per line. Blank lines and lines that start with `#` are ignored. |
| `ofac_sdn_csv` | The layout of the OFAC SDN CSV file: no header row, the name in the second column, the type in the third. A name written `LAST, FIRST` is also matched as `FIRST LAST` only when the type is `individual`; the name of an entity, a vessel or an aircraft is kept as written. Aliases are not read. |
| `eu_csv` | The layout of the EU consolidated list CSV file: semicolon-separated, a header row, the name in the `NameAlias_WholeName` column. |
| `un_xml` | The layout of the UN consolidated list XML file: the name parts of each `INDIVIDUAL` and `ENTITY`, and each `ALIAS_NAME`. |
| `uk_ofsi_csv` | The layout of the UK OFSI consolidated list CSV file: a header row, the columns `Name 1` to `Name 6` joined in order (or a `Name` column). |

These are file layouts the agent can read. The agent ships none of these lists, fetches none and does not say that any of them is covered; you download a list from its publisher and load it, and you reload it when the publisher updates it.

Entries are lower-cased, whitespace is collapsed and duplicates are merged. An entry shorter than 3 characters is skipped and counted in `skipped_count`, because it would match almost every name. A list of more than 250,000 entries, content over 16,000,000 characters, or content with no entry in the stated format is refused and nothing is stored.

| Screening state | Sanctions stage | PEP stage |
|---|---|---|
| No list of the kind loaded | `not_configured`: the stage does not pass and the case is held, reason `screening not configured` | `off`: reported as off, the case is not held |
| List loaded, no entry matches the name | `clear` | `clear` |
| List loaded, an entry matches the name | `hit`: `edd_required` | `hit`: `edd_required` |

If the stored lists cannot be read, `POST /kyc/evaluate` answers `502` `FINANCIAL_KYC_AML_AGENT_SCREENING_UNAVAILABLE` and proposes nothing. An unreadable list is never treated as an empty one.

### Name matching

Two methods compare a customer name with the entries of the loaded lists. Both ignore case and diacritics and read punctuation as a space, so `José García` and `jose garcia` are the same, and `Al-Rashid` is the two words `al` and `rashid`.

| Method | A list entry matches when | Finds | Does not find |
|---|---|---|---|
| `word_boundary` (default) | its words occur in the customer's name in the same order and next to each other | `Mr John Smith Jr` for the entry `john smith`; the entry `rob` only as a whole word | `Robert` for the entry `rob`; `Smith John` for `john smith`; `AlRashid` for `al rashid` |
| `fuzzy` | each word of the entry pairs with a different word of the name at a similarity of at least `fuzzy_min_similarity` percent, and so does the average of the pairs | the same as `word_boundary`, plus reordered names, extra words in the name, a small spelling difference in a word, two words written as one (`Al Rashid`, `AlRashid`) | an entry word with no similar word in the name; a word of fewer than 3 characters that is not identical |

A name is matched in the script it is written in: a name in a non-Latin script is compared with list entries in that script, and nothing converts it to another script. Similarity is the edit distance between two words (a substitution, an insertion, a deletion or the swap of two neighbouring letters is one edit), as a percent of the longer word. A joined or split word must reach 90 percent whatever the setting. Every `word_boundary` match is also a `fuzzy` match at any threshold, and a lower threshold never loses a match found at a higher one. Each matched entry carries a `score`: 100 for `word_boundary`; for `fuzzy` the average similarity of the pairs, rounded down. At most 10 matches per list are reported, highest score first.

**The setting and the request.** `screening_match_method` and `fuzzy_min_similarity` are protected install settings. A `POST /kyc/evaluate` request can carry `match_method` and `min_similarity` to widen the match for that call only: `fuzzy` over a `word_boundary` setting, or a lower `min_similarity` over a `fuzzy` setting (never below 70). The same as the setting is allowed. A request for a weaker match, `word_boundary` over a `fuzzy` setting or a higher `min_similarity`, answers `403` `FINANCIAL_KYC_AML_AGENT_SCREENING_OVERRIDE_WEAKENS`, and nothing is screened or proposed. To weaken the match, an administrator changes the setting. A field that is not one of the allowed values answers `400`. `fuzzy` turned on by a request over a `word_boundary` setting uses 85, the default, not a stored threshold; the response's `min_similarity` shows it. The daily re-screen has no request: it always uses the settings.

**What is recorded.** Every outcome, a clear one and a held case included, reports and records the method used (`match_method`), its threshold (`min_similarity`, `null` for `word_boundary`) and where it came from (`match_method_source`: `setting`, or `request` only when the method or threshold in force differs from the setting's; an equal request, or a `min_similarity` sent under `word_boundary`, records `setting`). The response carries them, the KYC case record carries them as `match_method`, `match_min_similarity` and `match_method_source`, a daily re-screen case carries them the same way (source `setting`), and the re-screen's summary and audit event name them. The audit event of a screening carries the method name, the threshold, the source and counts, never a name.

### Daily re-screen

The re-screen checks names you already hold against the lists as they are loaded now, so a name that was clear when the customer was evaluated is checked again after a list is reloaded. It reads only what you give it.

1. **Store the names.** Send up to 200 customers per request to `PUT /screening/customers` (editor or above), each as `customer_id` and `full_name`. A name is at most 200 characters (longer: `413`), a request carries at most 200 customers and an install holds at most 2,000 (more: `429`); a refused request stores nothing. Sending a customer id again replaces its name. `POST /screening/customers/<customer-id>/remove` removes one name. The store is written only by `PUT /screening/customers`.
2. **Turn it on.** An administrator sets `scheduled_screening_recheck_enabled` to on. It is off until then.
3. **What a run does.** Once a day (UTC) the platform's scheduler calls `POST /schedules/screening-recheck`. The run reads the setting first. Off answers `skipped: "disabled"`; a setting that cannot be read answers `skipped: "settings_unavailable"`. It then reads the loaded lists and the stored names and compares each name with the lists, by the install settings' match method, the one onboarding screening uses unless a request widens it. A match setting that cannot be read, or is invalid, answers `skipped: "settings_unavailable"`, never a weaker method. With no sanctions list loaded it answers `skipped: "screening_not_configured"`, never a clean result. A store of more than 2,000 names answers `skipped: "store_over_cap"`; a read that does not finish in the 20 second budget answers `skipped: "time_budget"`. The names are compared in order of customer id from a start position that moves by 500 names each UTC day (wrapping), so a run that stops on the 20 second budget reaches other names the next day. The answer carries `screened` (names compared) and `stored` (names in the store); a run that stopped early says `stopped: "time_budget"` and has `screened` below `stored`. Only a run with `screened` equal to `stored` and no `stopped` covered every name. A run is never reported clean from part of the store.
4. **What it proposes.** For each name that matches a sanctions or PEP list, one open compliance case, through Maker-Checker, under the fixed id `rescreen-<customer-id>-<fingerprint>`. The fingerprint identifies the set of lists as loaded, so loading a list again makes new ids and the name is proposed again; with the lists unchanged, a name whose case is already approved is skipped. A proposal that is still pending cannot be read back, so a run that finds one proposes it again under the same id, at most `rescreen_max_proposals` a day. The case carries the ids of the lists that matched, never the matched entry or the name. At most `rescreen_max_proposals` cases are proposed per run; matches left over are reached on later days, because each day's run starts further along the matches (in order of customer id).
5. **What it does not do.** It calls no model, sends no message and writes nothing but its proposals. It reads at most 2,000 stored names and 5 pages of 500, and stops at the 20 second budget; the response names the bound in `stopped`. It tries to emit one audit event per run, best effort, and nothing relies on it.

No retention period is declared for a stored name: it stays until you remove it or erase the customer with `DELETE /customers/<customer-id>/records`. A retention period is declared when the platform's retention field exists.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| `404` `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` right after a successful evaluation | The proposal is not approved yet. Reads return approved records only. | Have an admin approve it in the approval queue, then repeat the read. |
| Nothing changes after a call that answered `queued` | The proposal waits for an approver. | Approve it in the Approvals page. |
| `decision` is `held`, `hold_reason` is `screening not configured` | No sanctions list is loaded. | Load one with `PUT /screening/lists/<list-id>`, then evaluate the customer again. |
| `screening.pep.state` is `off` | No PEP list is loaded, or the install setting `pep_database_enabled` is off. | Load a PEP list, and have an administrator turn `pep_database_enabled` on, if you want PEP screening. |
| `503` `FINANCIAL_KYC_AML_AGENT_SETTINGS_UNAVAILABLE` | A model setting (or, on `GET /screening/lists`, the PEP setting) could not be read or holds an invalid value. Nothing was sent to the model and nothing was proposed. | Send the call again; if it persists, correct the setting. |
| `409` `FINANCIAL_KYC_AML_AGENT_MODEL_NOT_ALLOWED` | `default_inference_model` is not on `inference_models_allowlist`, or the list is empty. Nothing was sent to the model. | An administrator puts the default model on the list. |
| A name you expected to match is `clear` | `word_boundary` finds only whole words in the same order; a reordered name or a different spelling is not found. | Set `screening_match_method` to `fuzzy`, or send `match_method: "fuzzy"` for one call; or add the variants to a list. |
| `403` `FINANCIAL_KYC_AML_AGENT_SCREENING_OVERRIDE_WEAKENS` | The request asked for a weaker match than the install setting. Nothing was screened. | Remove `match_method` and `min_similarity`, or ask for a wider match; an administrator changes the setting to weaken it. |
| `409` `FINANCIAL_KYC_AML_AGENT_SCREENING_NOT_CONFIGURED` on `/risk/score` | The customer's latest KYC case is held and has no score. | Load a sanctions list and evaluate the customer again. |
| `502` `FINANCIAL_KYC_AML_AGENT_SCREENING_UNAVAILABLE` | The stored lists or the match settings could not be read. Nothing was proposed. | Send the call again. |
| `403` `K9O_GATE_REQUIRED` on `/sar/<sar-id>/file` | No valid gate token. The gateway answers, not the extension. | Send the gate token in `X-K9O-Gate-Token`. |
| `422` `FINANCIAL_KYC_AML_AGENT_AGENT_PROVENANCE_VIOLATION` | The customer has no approved AML finding, or the draft cited none. | Evaluate and approve the transactions first, then draft again. |
| `409` `FINANCIAL_KYC_AML_AGENT_ERASE_QUEUED` | An approval policy queued a delete. Nothing was deleted. | Approve the queued change or lift the policy, then call again. |
| `502` `..._INFERENCE_FAILED`, `..._WRITE_FAILED`, `..._READ_FAILED`, `..._ERASE_FAILED` | The model call, a proposal, a read or a delete failed. | Send the call again. Erasure is safe to repeat. |
| `skipped` answered by the daily re-screen | The setting is off or unreadable, no sanctions list is loaded, the lists or names could not be read in full, or the store is over its cap. The value names which. | Turn the setting on, load a sanctions list, or remove stored names, as the value says. |
| `400` `K9O_VALIDATION_ERROR` | A field is missing or out of range. The message names the field. | Fix the field. |

Every code, status and next step is in [api-reference.md](api-reference.md#7-errors).

## 6. What it stores and where it sends data

**Collections the routes write (after approval).** Each run adds a new record. The customer id is an attribute of the record, not its key. A case and a SAR change by adding a new version; reads return the latest approved version.

| Collection | Holds |
|---|---|
| `kyc_cases` | One record per KYC evaluation: customer id, nationality, jurisdiction, count of identity documents, stage, decision, risk score, the sanctions and PEP screening states, the ids of the lists that matched, the high-risk flag, risk factors, model narrative, evaluation time. |
| `aml_findings` | One record per transaction evaluation: transaction id, customer id, pattern, risk score, action, SAR recommended, model narrative, channel, amount, currency, counterparty country, occurrence and evaluation times. |
| `sar_drafts` | One record per SAR version: ids, status (`drafted`, `filed` or `withdrawn`), reason, narrative, cited transaction ids, drafting and filing times, retain-until time, withdrawal time and reason, officer signature and officer narrative. |
| `compliance_cases` | One record per case version: ids, status, initiating event id, the ids of the lists a daily re-screen matched, outcome, officer note, times. |

The applicant's full name and the redacted national id are sent to the model in the prompt. They are not stored. SAR narratives, model narratives and officer notes are free text that names customers and transactions. They are stored as plain text in the extension's own collections.

**Tables.** The migrations leave three tables in the extension's own schema. `screening_lists` and `screening_entries` hold the lists you load: one row per list, and the entries of its current load, lower-cased. They hold list entries only, never customer data, and the list routes read and write them. `screening_customers` holds the names you store for the daily re-screen: your customer id, the name and the time it was stored. It is written by `PUT /screening/customers` only and removed by the remove route and by erasing the customer.

**Retention.** The extension sets no expiry on cases and findings: they stay until you erase the customer. A SAR draft carries a retain-until time, five years after it is created. `POST /sar/<sar-id>/retention` can lengthen it and never shortens it. Erasure keeps every version of a SAR that is filed, signed or pending filing, whatever its retain-until time, and keeps any other SAR draft until its retain-until time has passed. A draft you withdraw with `POST /sar/<sar-id>/withdraw` is not kept: the next erasure removes it. The erase answer does not say whether a SAR was kept.

**Personal data declaration.** The agent stores no email, phone number or platform user id. The screening tables are keyed by a random `load_id`, so each table entry has the subject kind `external` and the manifest declares an erasure hook, `POST /erasure/subject`. The platform calls the hook when a subject is erased. The agent cannot match a platform subject to those ids, so the answer says so in counts: `deleted` is 0 and `not_found` is the number of declared rows it could not map, and at least 1. Records keyed by your customer id are removed with `DELETE /customers/<customer-id>/records`. The four collections are named `_ext_financial_kyc_aml_agent.<name>` and are declared under those full names, each with the subject kind `external` because they hold your customer id and no email or platform user id; the hook counts them in `not_found` like the tables. `screening_customers` is declared the same way (the customer id and the name are identifiers) and the customer erase route removes its row; the hook counts it in `not_found` like the other tables. `screening_lists` holds no personal data. `screening_entries` holds the names of the people on the lists you load. They are reference data you supplied, not records about your customers: no row carries a customer id, so erasing a customer never removes or shortens a list. The entries leave through the list routes only: loading again replaces the previous load, and removing a list removes its entries.

**Where it sends data.** To the gateway only: reads, deletes, proposals and model calls go to the platform's own services. Prompts go to the platform-hosted model the install setting `default_inference_model` names (`phi-3-mini` unless changed). The extension calls no external host, so there is nothing to allow-list.

## 7. Limits

| Limit | Value |
|---|---|
| `customer_id`, `transaction_id`, case, SAR and file ids | 1 to 128 characters |
| `application_data.full_name` | 1 to 200 characters |
| Stored customer name (`PUT /screening/customers`) | 1 to 200 characters; longer is refused with `413` |
| Customers per `PUT /screening/customers` request | up to 200; more is refused with `429` |
| Customers stored per install | up to 2,000; more is refused with `429` |
| Daily re-screen | reads up to 2,000 names (5 pages of 500) in a 20 second budget; proposes up to `rescreen_max_proposals` (1 to 100, default 25) cases per run |
| `application_data.national_id_redacted` | up to 32 characters |
| `identity_documents` | up to 20 ids |
| Screening list id | 1 to 64 characters: lower-case letters, digits, hyphens |
| Screening list | at most 250,000 entries and 16,000,000 characters of content; entries of 3 or more characters |
| `context.prior_transaction_count_30d` | integer 0 to 1,000,000 |
| `reason` (SAR draft) | 1 to 1000 characters |
| `officer_signature` | 1 to 200 characters |
| `officer_narrative` | 1 to 4000 characters |
| `officer_note` | 1 to 2000 characters |
| List page size | `limit` 1 to 500, default 50 |
| Records read per collection by a list, a detail or a score | the 500 most recent |
| Case detail | 20 KYC decisions and 50 AML findings |
| SAR draft | cites from the customer's 20 newest approved findings |
| Model output | 2048 tokens |

The extension sets no rate limit and no body-size cap of its own.

## 8. Placeholders

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The address of your gateway, with scheme. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `K9O_OPERATOR_TOKEN` | Environment variable holding an operator token (a JWT). Snippets send it as `Authorization: Bearer`. |
| `K9O_GATE_TOKEN` | Environment variable holding the gate token for the `sar_file` action. |
| `<finding-id>`, `<case-id>`, `<sar-id>` | Ids returned by earlier calls. |

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | `<gateway-url>` |
| `K9O_PROJECT_SLUG` | `<project-slug>` |
| `K9O_OPERATOR_TOKEN` | The operator token. |
| `K9O_GATE_TOKEN` | The gate token for the `sar_file` action. |

Routes are served under `<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api`.

## 9. Where to go next

- [usage-guide.md](usage-guide.md): the tasks an operator does, start to finish.
- [api-reference.md](api-reference.md): every route, record, setting and error.
