# Financial KYC/AML Agent: usage guide

This page is for the integrator and the operator. Each task starts from a project with the extension installed and ends in a result you can see. Task 8 loads the sanctions list that task 1 needs, so do it first. Task 9 is optional. Tasks 1 and 2 then give a working result; the rest are the jobs you do afterwards. The page uses the placeholders listed in [README.md](README.md#8-placeholders).

Operators reach this extension only through the extension forwarder, signed in with a Console or CLI session. A personal access token is refused.

## Contents

1. [Send a customer and read the proposal](#1-send-a-customer-and-read-the-proposal)
2. [Approve the proposal and read the result](#2-approve-the-proposal-and-read-the-result)
3. [Evaluate a transaction](#3-evaluate-a-transaction)
4. [Open a case and read it](#4-open-a-case-and-read-it)
5. [Draft a SAR and propose its filing](#5-draft-a-sar-and-propose-its-filing)
6. [Close or escalate a case](#6-close-or-escalate-a-case)
7. [Erase a customer's records](#7-erase-a-customers-records)
8. [Load a screening list](#8-load-a-screening-list)
9. [Store customer names and turn on the daily re-screen](#9-store-customer-names-and-turn-on-the-daily-re-screen)

A concept every task relies on: every route that creates or changes something queues a **proposal** and answers `queued`. The result is not a record until an admin approves it in the platform approval queue (the Approvals page of the Console). Reads return approved records only. A read right after a proposal answers as if the record does not exist.

## Create the collections

Before the first call, an operator creates the four collections the agent uses, in the Console under Data > Collections. The extension does not create them. Use these exact names:

- `_ext_financial_kyc_aml_agent.kyc_cases`
- `_ext_financial_kyc_aml_agent.aml_findings`
- `_ext_financial_kyc_aml_agent.sar_drafts`
- `_ext_financial_kyc_aml_agent.compliance_cases`

A route that reaches a collection that does not exist answers `409` with code `COLLECTION_MISSING` and the collection's name. Create that collection and call again.

## 1. Send a customer and read the proposal

**Goal.** Send one customer for a KYC check and read the proposed decision.

**Before you start.**

- The extension is installed in the project.
- A sanctions list is loaded (task 8). Without one the case is held.
- You hold an operator token with `PROJECT_EDITOR` and export it as `K9O_OPERATOR_TOKEN`.
- You know `<gateway-url>` and `<project-slug>`.

**Steps.**

1. Send `POST /kyc/evaluate` with `customer_id`, `jurisdiction` and `application_data` (`full_name` and `nationality`). `identity_documents` and `application_data.national_id_redacted` are optional. Put your operator token in `Authorization: Bearer`. The fields and limits are in the [API reference](api-reference.md#post-kycevaluate).
2. Read the response. It carries `kyc_case_id`, `decision` (`approve`, `edd_required` or `held`), `decision_rationale`, `screening`, `risk_score`, `pending_change_id` and `proposal_status`. The full list is under Output in the same entry.

**Check.** `proposal_status` is `queued` and `pending_change_id` is set. `decision` is a proposal, not a record. `screening.sanctions.state` is `hit` or `clear`, and `lists_checked` names the lists the name was compared with. `screening.pep.state` is `hit` or `clear` when you loaded a PEP list, and `off` when you did not; `off` means PEP screening did not run. When `decision` is `held`, no sanctions list is loaded: `hold_reason` is `screening not configured`, `screening.sanctions.state` is `not_configured`, the model was not called and `risk_score` is `null`. Load a list and evaluate the customer again.

**When it goes wrong.**

- `400` `K9O_VALIDATION_ERROR` with `jurisdiction must be one of US, EU, UK, SG, CA, AU`: use one of those six. Other fields fail the same way and the text names the field.
- `502` `FINANCIAL_KYC_AML_AGENT_INFERENCE_FAILED`: the model call failed. Send the call again. Nothing was queued.
- `502` `FINANCIAL_KYC_AML_AGENT_SCREENING_UNAVAILABLE`: the stored lists could not be read. Send the call again. Nothing was queued.
- The gateway refuses the call before the function runs when the token lacks `PROJECT_EDITOR` in this project.

**Next.** Task 2.

## 2. Approve the proposal and read the result

**Goal.** Turn the proposal into a record and read the customer's risk score.

**Before you start.** Task 1 is done. An admin of the project is available to approve.

**Steps.**

1. The admin opens the Approvals page of the Console, finds the proposal with the `pending_change_id` from task 1 and approves it.
2. Run `snippets/illustrative/read-risk-score.sh` (curl twin: `snippets/illustrative/read-risk-score.sh`).

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X POST "$BASE/risk/score" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "customer_id": "cust-1001"
}'
```

**Check.** The call answers `200` with a `score` from 0 to 1. `risk_band` is `low` below 0.3, `medium` from 0.3, `high` from 0.7.

**When it goes wrong.**

- `404` `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` with `No approved KYC case or AML finding exists for this customer. They may still be waiting for their checker.`: the proposal is not approved yet. Approve it and call again.
- `502` `FINANCIAL_KYC_AML_AGENT_READ_FAILED`: send the call again.

**Next.** Task 3.

## 3. Evaluate a transaction

**Goal.** Send one transaction for monitoring and read the proposed finding.

**Before you start.** The extension is installed and you hold `PROJECT_EDITOR`.

**Steps.**

1. Run `snippets/illustrative/evaluate-a-transaction.sh` (curl twin: `snippets/illustrative/evaluate-a-transaction.sh`).

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X POST "$BASE/aml/evaluate" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "transaction_id": "tx-5001",
  "context": {
    "customer_id": "cust-1001",
    "amount": 9400,
    "currency": "USD",
    "country_code": "us",
    "occurred_at": "2026-03-02T10:15:00Z",
    "channel": "wire",
    "prior_transaction_count_30d": 4
  }
}'
```

2. Read the response: `finding_id`, `pattern`, `risk_score`, `action`, `sar_recommended`, `narrative` (the model's text) and the proposal fields. The fields are in the [API reference](api-reference.md#post-amlevaluate).

3. An admin approves the proposal in the approval queue.

**Check.** `pattern` names the fixed rule that matched (an amount of 9,400 sits in the 3000 to 9998 band of `sub_threshold`). `action` follows the score: 70 or more is `file_sar`. After approval the customer's risk score from task 2 is the highest of the KYC and AML scores.

**When it goes wrong.**

- `400` `K9O_VALIDATION_ERROR` with `context.amount must be a non-negative number`: send an amount of 0 or more.
- `502` `FINANCIAL_KYC_AML_AGENT_INFERENCE_FAILED` or `..._WRITE_FAILED`: send the call again.
- `pattern` is `null` and the action is `no_action` for an ordinary transaction. That is a valid result.

**Next.** Task 4.

## 4. Open a case and read it

**Goal.** Open a case from an approved finding and read its detail.

**Before you start.** Task 3 is done and its proposal is approved. You have its `finding_id`.

**Steps.**

1. Run `snippets/illustrative/open-a-case.sh` (curl twin: `snippets/illustrative/open-a-case.sh`) with `<finding-id>` replaced by the `finding_id` from task 3.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X POST "$BASE/cases/open" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "customer_id": "cust-1001",
  "initiating_event_id": "<finding-id>"
}'
```

2. An admin approves the case proposal in the approval queue.
3. Read it with `snippets/illustrative/read-a-case.sh` (curl twin: `snippets/illustrative/read-a-case.sh`), with `<case-id>` replaced.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X GET "$BASE/cases/<case-id>" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

The detail holds the case fields, the customer's `kyc_decisions` and `aml_findings`, the case's `sar_drafts`, the `transactions` behind the findings and the `officer_notes`. For a case just opened, `sar_drafts` and `officer_notes` are empty arrays. The fields are in the [API reference](api-reference.md#get-casescase-id).

**Check.** The open call answers `queued`. After approval, `GET /cases` lists the case with status `open`, and the detail answers `200`.

**When it goes wrong.**

- `404` `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` on open: the id is not an approved finding or KYC case of this customer. Approve the finding first, or correct the id.
- `404` on read right after the open: the case proposal is not approved yet.
- `400` on `GET /cases?status=pending`: the filter must be `open`, `closed` or `escalated`.

**Next.** Task 5.

## 5. Draft a SAR and propose its filing

**Goal.** Draft a suspicious activity report for a case and queue the filing.

**Before you start.**

- Task 4 is done and the case is approved. The customer has at least one approved AML finding.
- For the filing step you hold the gate token for `sar_file` and export it as `K9O_GATE_TOKEN`.

**Steps.**

1. Run `snippets/illustrative/draft-a-sar.sh` (curl twin: `snippets/illustrative/draft-a-sar.sh`) with `<case-id>` replaced.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X POST "$BASE/sar/draft" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "case_id": "<case-id>",
  "reason": "Transaction just under the reporting threshold"
}'
```

2. An admin approves the draft in the approval queue. `snippets/illustrative/list-sars.sh` (curl twin: `snippets/illustrative/list-sars.sh`) then lists it; it filters on `status=filed`, so change the query to `status=drafted` to see the draft.
3. An officer reviews the narrative and runs `snippets/illustrative/file-a-sar.sh` (curl twin: `snippets/illustrative/file-a-sar.sh`) with `<sar-id>` replaced.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN (operator token) and K9O_GATE_TOKEN (gate token for sar_file).
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X POST "$BASE/sar/<sar-id>/file" \
  -H "X-K9O-Gate-Token: $K9O_GATE_TOKEN" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "officer_signature": "A. Officer",
  "officer_narrative": "Reviewed the cited transaction and the customer history; filing."
}'
```

4. An admin approves the filing in the approval queue. `GET /sar?status=filed` then returns the SAR with `status` `filed`, `filed_at` and `officer_signature`.

**Withdraw or keep a draft.** A draft that you will not file can be withdrawn: `POST /sar/<sar-id>/withdraw` with `{ "reason": "..." }` queues a proposal, and once an admin approves it the draft is withdrawn and the next customer erase removes it. A filed SAR, a signed one and one pending filing are never withdrawn. Every draft carries `retain_until`, five years after creation. `POST /sar/<sar-id>/retention` with `{ "retain_until": "2034-01-31T00:00:00Z" }` queues a later time; an earlier time answers 409 `FINANCIAL_KYC_AML_AGENT_RETENTION_CANNOT_BE_SHORTENED`. Customer erasure keeps a draft until its retain-until time has passed.

**Check.** The draft response lists at least one id in `cited_transaction_ids`. After the approval the list shows `status: filed`. Nothing has been sent to a regulator: transmit the report through your own channel.

**When it goes wrong.**

- `422` `FINANCIAL_KYC_AML_AGENT_AGENT_PROVENANCE_VIOLATION`: either the customer has no approved AML finding (`The case's customer has no approved AML finding to cite.`) or the model text named no transaction id (`The draft did not cite any approved transaction.`). Approve the findings and draft again.
- `403` `K9O_GATE_REQUIRED` on the filing: the gateway found no valid gate token. Send it in `X-K9O-Gate-Token`.
- `409` `FINANCIAL_KYC_AML_AGENT_SAR_ALREADY_FILED`: the latest approved version is already `filed`.
- `409` `FINANCIAL_KYC_AML_AGENT_SAR_WITHDRAWN`: the draft was withdrawn and cannot be filed.
- `400` `officer_signature must be a string of 1 to 200 characters`: send both officer fields.

A `404` `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` means the case or the SAR draft is not approved yet.

**Next.** Task 6.

## 6. Close or escalate a case

**Goal.** Record the outcome of a case.

**Before you start.** The case is approved and its status is `open` or `escalated`.

**Steps.**

1. Run `snippets/illustrative/close-a-case.sh` (curl twin: `snippets/illustrative/close-a-case.sh`) with `<case-id>` replaced. Use the outcome `escalated_to_counsel` to escalate; any other outcome closes the case.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X POST "$BASE/cases/<case-id>/close" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
  "outcome": "sar_filed",
  "officer_note": "SAR filed after review."
}'
```

2. An admin approves the proposal in the approval queue.

**Check.** After approval `GET /cases?status=closed` lists the case, and the case detail carries your `officer_note` in `officer_notes`.

**When it goes wrong.**

- `409` `FINANCIAL_KYC_AML_AGENT_CASE_ALREADY_CLOSED`: the approved case is already closed.
- `400` `outcome must be one of sar_filed, no_action, escalated_to_counsel, false_positive`: use one of the four.

**Next.** Task 7.

## 7. Erase a customer's records

**Goal.** Remove the records the agent holds for one customer.

**Before you start.** You hold `PROJECT_ADMIN`. You know the `customer_id`. A proposal still waiting for approval is not removed; approve or reject it first.

**Steps.**

1. Run `snippets/illustrative/erase-customer-records.sh` (curl twin: `snippets/illustrative/erase-customer-records.sh`).

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
curl -sS -X DELETE "$BASE/customers/cust-1001/records" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
```

2. Run it again to confirm.

**Check.** The second call answers `deleted: 0`. The first call answers `customer_id` and a `deleted` count of the records it removed, the customer's stored name for the daily re-screen (task 9) included. Erasure keeps every version of a SAR that is filed, signed or pending filing, and any other SAR draft until its retain-until time has passed (a withdrawn draft goes at once). The answer does not say whether one was kept.

**When it goes wrong.**

- `409` `FINANCIAL_KYC_AML_AGENT_ERASE_QUEUED`: a project approval policy queued a delete. Nothing was deleted by that step and the erasure is not complete. Approve the queued change or lift the policy, then call again.
- `502` `FINANCIAL_KYC_AML_AGENT_ERASE_FAILED`: a read or delete failed part-way. Call again; records already removed stay removed.

**Subject erasure by the platform.** When the platform erases a subject, it calls `POST /erasure/subject`. The agent stores no email or platform user id, so it answers `done` with `deleted` 0 and `not_found` set to the number of declared rows it could not match (at least 1). Those records stay until you run this task for the customer id they are keyed by.

**Next.** Task 8.

## 8. Load a screening list

**Goal.** Load the list the agent screens customer names against, and see what is loaded.

**Before you start.**

- You hold `PROJECT_ADMIN` to load, replace or remove a list, and `PROJECT_VIEWER` to see what is loaded.
- You have the list as a file you downloaded from its publisher, in one of the formats in the [README](README.md#screening-lists). The agent ships and fetches no list.

**Steps.**

1. Read the file and send it with `PUT /screening/lists/<list-id>`, with a body of `kind` (`sanctions` or `pep`), `format` and `content` (the file's text). Run `snippets/illustrative/load-a-screening-list.sh` (curl twin: `snippets/illustrative/load-a-screening-list.sh`).

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Usage: ./load-a-screening-list.sh <list-id> <sanctions|pep> <format> <file>
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
LIST_ID="$1"; KIND="$2"; FORMAT="$3"; FILE="$4"
# jq builds the JSON body so the file's text is escaped correctly.
jq -n --arg kind "$KIND" --arg format "$FORMAT" --rawfile content "$FILE" '{kind: $kind, format: $format, content: $content}' |
  curl -sS -X PUT "$BASE/screening/lists/$LIST_ID" \
    -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
    -H "Content-Type: application/json" \
    --data-binary @-
```

2. Run `snippets/illustrative/read-screening-lists.sh` (curl twin: `snippets/illustrative/read-screening-lists.sh`), which calls `GET /screening/lists`.
3. To replace a list, load the same `<list-id>` again. To remove one, send `POST /screening/lists/<list-id>/remove`.

**Check.** `GET /screening/lists` shows each list with `kind`, `format`, `entry_count` and `skipped_count`, never its entries. `sanctions_screening` is `configured` once a sanctions list is loaded and `not_configured` before that; while it is `not_configured`, every KYC evaluation is held with the reason `screening not configured`. `pep_screening` is `on` once a PEP list is loaded and `off` before that. Matching is whole-word by default; an administrator can set `screening_match_method` to `fuzzy` (with `fuzzy_min_similarity`, 70 to 100, 85 when not set), and a `POST /kyc/evaluate` call can widen the method for itself with `match_method` and `min_similarity` but never weaken it (`403` `FINANCIAL_KYC_AML_AGENT_SCREENING_OVERRIDE_WEAKENS`). The response states the method, threshold and source used. Neither method is a licensed screening provider's matching: check a few known names, written several ways, against your lists before relying on it.

**When it goes wrong.**

- `400` `K9O_VALIDATION_ERROR`: the list id, `kind` or `format` is invalid, the content is empty or over 16,000,000 characters, the list holds more than 250,000 entries, or the content holds no entry in the stated format. The message names the problem. Nothing is stored and a list loaded earlier stays in use.
- `502` `FINANCIAL_KYC_AML_AGENT_LIST_WRITE_FAILED`: the list could not be stored. A list loaded earlier stays in use. Send the call again.
- `404` on remove: no list has that id.

**Next.** Task 9, or [api-reference.md](api-reference.md), which lists every route, record and error.

## 9. Store customer names and turn on the daily re-screen

**Goal.** Have the agent compare the customer names you hold with the lists as they are loaded now, once a day, and propose a case for each match.

**Before you start.**

- A sanctions list is loaded (task 8). With none, the daily run answers `skipped: "screening_not_configured"` and proposes nothing.
- The `compliance_cases` collection exists and an admin approves proposals in the approval queue.
- You hold `PROJECT_EDITOR` to store names, and an administrator turns the setting on.

**Steps.**

1. Store the names with `PUT /screening/customers`. Run `snippets/illustrative/store-customer-names.sh` (curl twin: `snippets/illustrative/store-customer-names.sh`). A request carries up to 200 customers; a name is at most 200 characters; an install holds up to 2,000.

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Usage: ./store-customer-names.sh <customer-id> <full-name>
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
CUSTOMER_ID="$1"; FULL_NAME="$2"
# jq builds the JSON body so the name is escaped correctly.
jq -n --arg id "$CUSTOMER_ID" --arg name "$FULL_NAME" '{customers: [{customer_id: $id, full_name: $name}]}' |
  curl -sS -X PUT "$BASE/screening/customers" \
    -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
    -H "Content-Type: application/json" \
    --data-binary @-
```

2. In the Console, an administrator sets the install setting `scheduled_screening_recheck_enabled` to on (it needs a fresh step-up). Optionally set `rescreen_max_proposals` (1 to 100, 25 when not set). The run uses the name-matching settings (`screening_match_method`, `fuzzy_min_similarity`); if they cannot be read it does nothing and answers `settings_unavailable`.
3. From the next scheduled run, each stored name that matches a loaded list is proposed as an open compliance case with the id `rescreen-<customer-id>-<fingerprint>`. An admin approves or rejects each in the approval queue, and `GET /cases` shows the approved ones.
4. To stop checking one customer, `POST /screening/customers/<customer-id>/remove`. To stop all checking, turn the setting off.

**Check.** After the proposals are approved, `GET /cases` lists the new cases as `open`. The case carries the ids of the lists that matched and never the matched entry or the name. The scheduler's answer is counts only: `screened`, `stored`, `hits`, `proposed`, `skipped_existing`, `capped` and, when a bound ended the run, `stopped`.

**When it goes wrong.**

- `413` `FINANCIAL_KYC_AML_AGENT_CUSTOMER_NAME_TOO_LONG`: a name is over 200 characters. Nothing was stored.
- `429` `FINANCIAL_KYC_AML_AGENT_CUSTOMER_LIMIT`: more than 200 customers in the request, or more than 2,000 in the install. Nothing was stored.
- No proposals appear: the setting is off or unreadable (`disabled`, `settings_unavailable`), no sanctions list is loaded (`screening_not_configured`), the store is over its cap (`store_over_cap`), or no stored name matches. A match whose case is already approved for the current lists is skipped.
- A run proposes only up to `rescreen_max_proposals` cases a day. Matches left over are reached on later days.

No retention period is declared for a stored name: it stays until you remove it or erase the customer (task 7).

**Next.** [api-reference.md](api-reference.md) lists every route, record and error.
