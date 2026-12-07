# Financial KYC/AML Agent: API reference

This page is for the operator and the integrator. It lists every route, record, setting and error the extension exposes. For the order to do things in, see [usage-guide.md](usage-guide.md). For what the extension is, see [README.md](README.md).

## Contents

1. [Functions](#1-functions)
2. [Routes and webhooks](#2-routes-and-webhooks)
3. [Tables](#3-tables)
4. [Schedules](#4-schedules)
5. [Settings](#5-settings)
6. [Events the extension writes](#6-events-the-extension-writes)
7. [Errors](#7-errors)

## 1. Functions

The extension has one function. It is not called directly; the gateway dispatches each route in section 2 to it.

| | |
|---|---|
| Name | `bff` |
| Runtime | Bun, in the sandbox |
| Serves | the twenty routes in section 2 |

## 2. Routes and webhooks

Base path: `<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api`. Every route needs an operator token in `Authorization: Bearer`. The extension has no webhook routes.

A failure body is always `{ "ok": false, "error": string, "code": string }`; `COLLECTION_MISSING` adds `"collection": string`. The `error` text names a field, never its value.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

A proposing route answers `200` with `pending_change_id` (string) and `proposal_status` (always `queued`). The proposal waits for an admin to approve it in the platform approval queue. A read does not see it until it is approved.

Risk scores are 0 to 1 on every route except the case detail, which returns stored records with scores 0 to 100.

### `POST /kyc/evaluate`

Screens the name against the lists you loaded, asks the model for a risk score and queues one KYC case proposal. With no sanctions list loaded it holds the case instead and does not call the model.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call queues a new record with a new `kyc_case_id`. |
| Limits | one customer per call; model output capped at 2048 tokens |

Matching is by the install setting `screening_match_method`: `word_boundary` (default) or `fuzzy` (the README's Name matching section describes both). A request can widen the method for the call and never weaken it. Neither method is a licensed screening provider's matching. If no sanctions list is loaded the screening stage does not pass: the case is queued with `decision` `held`, `hold_reason` `screening not configured` and `risk_score` `null`, and the model is not called. The PEP stage is `off` when no PEP list is loaded and does not hold the case. If the stored lists or the match settings cannot be read the route answers `502` and queues nothing; there is no fallback to another method. Otherwise the decision rules apply, first match wins: sanctions list match gives `edd_required`; PEP list match gives `edd_required`; model score of 70 or more gives `edd_required`; otherwise `approve`. The decision the model names is not used. A nationality in `IR`, `KP`, `SY`, `RU` or `MM` is stored as `high_risk_jurisdiction` and told to the model; it does not change the decision by itself.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `customer_id` | string | yes | | 1 to 128 characters. |
| `jurisdiction` | string | yes | | One of `US`, `EU`, `UK`, `SG`, `CA`, `AU`. |
| `application_data` | object | yes | | Keys other than the three below are ignored. |
| `application_data.full_name` | string | yes | | 1 to 200 characters, not blank. Sent to the model, not stored. |
| `application_data.nationality` | string | yes | | Two letters. Stored in upper case. |
| `application_data.national_id_redacted` | string | no | empty | Up to 32 characters. Sent to the model, not stored. |
| `identity_documents` | array of string | no | none | Up to 20 file ids of 1 to 128 characters. Counted, never read; only the count is stored. |
| `match_method` | string | no | the setting | `word_boundary` or `fuzzy`. Widens the install setting for this call; `word_boundary` over a `fuzzy` setting is refused with 403. |
| `min_similarity` | integer | no | the setting | 70 to 100. The `fuzzy` threshold for this call; a value above the setting's is refused with 403. Without effect while the method in force is `word_boundary`. `fuzzy` over a `word_boundary` setting with no `min_similarity` uses 85, the default, not a stored threshold; `min_similarity` in the response shows it. A name is matched in the script it is written in; nothing converts it to another script. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `customer_id` | string | Echo of the input. |
| `kyc_case_id` | string | Id of the proposed record. |
| `current_stage` | string | `decision_proposed`, or `screening_held` for a held case. |
| `decision` | string | `approve`, `edd_required` or `held`. |
| `hold_reason` | string | Only on a held case: `screening not configured`. |
| `decision_rationale` | string | The rule that decided. |
| `screening` | object | `sanctions` and `pep`, each `{ state, lists_checked, matches }`. `sanctions.state` is `hit`, `clear` or `not_configured` (no list loaded: the stage did not pass). `pep.state` is `hit`, `clear` or `off` (no list loaded: the stage did not run). `lists_checked` holds the ids of the lists compared with; `matches` holds up to 10 `{ listId, entry, score }` per list, highest score first. `lists_checked` and `matches` are absent when the state is `not_configured` or `off`. |
| `match_method` | string | The method used: `word_boundary` or `fuzzy`. Present on every outcome, a clear or held one included. `screening` carries `method` and `min_similarity` too. |
| `min_similarity` | integer or null | The `fuzzy` threshold used; `null` for `word_boundary`. |
| `match_method_source` | string | `setting`, or `request` only when the method or threshold used differs from the setting's. An equal request, or a `min_similarity` sent under `word_boundary`, is `setting`. |
| `risk_score` | number or null | 0 to 1; `null` for a held case. |
| `pending_change_id` | string | The proposal. |
| `proposal_status` | string | `queued`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing, mistyped or out of range. | Fix the named field. |
| `FINANCIAL_KYC_AML_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_SETTINGS_UNAVAILABLE` | 503 | A model setting could not be read or holds an invalid value. Nothing was sent to the model or queued. | Correct the setting, or send the call again. |
| `FINANCIAL_KYC_AML_AGENT_MODEL_NOT_ALLOWED` | 409 | `default_inference_model` is not on `inference_models_allowlist`, or the list is empty. Nothing was sent to the model or queued. | An administrator puts the default model on the list. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as `pending`. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_SCREENING_OVERRIDE_WEAKENS` | 403 | `match_method` or `min_similarity` asks for a weaker match than the install setting. Nothing was screened or queued. | Ask for the same or a wider match; an administrator changes the setting to weaken it. |
| `FINANCIAL_KYC_AML_AGENT_SCREENING_UNAVAILABLE` | 502 | The stored lists, or the match settings, could not be read or hold an invalid value. Nothing was queued. | Correct the setting, or send the call again. |

**Example**: `snippets/illustrative/evaluate-a-customer.sh`

### `POST /aml/evaluate`

Tests one transaction against five patterns, asks the model for a risk score and queues one AML finding proposal.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call queues a new record with a new `finding_id`. |
| Limits | one transaction per call; model output capped at 2048 tokens |

Patterns, first match wins: `geographic_anomaly` (counterparty country in `IR`, `KP`, `SY`, `RU`, `MM`); `dormant_reactivation` (30-day count is 0 and amount above 5000); `rapid_movement` (30-day count above 20 and counterparty country not `US`); `sub_threshold` (amount from 3000 up to but not including 9999); `structuring` (amount from 9999 up to but not including 10000). When none matches, the stored pattern is the model's pattern or `null`. Action: score 70 or more is `file_sar`, 40 to 69 is `monitor`, below 40 is `no_action`. The route opens no case and drafts no SAR.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `transaction_id` | string | yes | | 1 to 128 characters. |
| `context` | object | yes | | |
| `context.customer_id` | string | yes | | 1 to 128 characters. |
| `context.amount` | number | yes | | 0 or more. Stored as sent. |
| `context.currency` | string | no | empty | 1 to 8 characters. |
| `context.country_code` | string | no | empty | Two letters, the counterparty country. Stored in upper case. |
| `context.occurred_at` | ISO 8601 timestamp | no | now | |
| `context.channel` | string | no | `wire` | One of `wire`, `ach`, `crypto`, `cash`, `card`. |
| `context.prior_transaction_count_30d` | integer | no | unknown | 0 to 1,000,000. When omitted it counts as 1, so the dormant and rapid-movement rules do not fire. |

Other keys, including `context.counterparty`, are ignored.

**Output**

| Field | Type | Notes |
|---|---|---|
| `transaction_id` | string | Echo of the input. |
| `finding_id` | string | Id of the proposed record. |
| `pattern` | string or null | One of `structuring`, `rapid_movement`, `geographic_anomaly`, `dormant_reactivation`, `sub_threshold`; `null` when none applies. |
| `risk_score` | number | 0 to 1. |
| `action` | string | `file_sar`, `monitor` or `no_action`. |
| `sar_recommended` | boolean | `true` when `action` is `file_sar`. |
| `narrative` | string | Model text. |
| `pending_change_id` | string | The proposal. |
| `proposal_status` | string | `queued`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing, mistyped or out of range. | Fix the named field. |
| `FINANCIAL_KYC_AML_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_SETTINGS_UNAVAILABLE` | 503 | A model setting could not be read or holds an invalid value. Nothing was sent to the model or queued. | Correct the setting, or send the call again. |
| `FINANCIAL_KYC_AML_AGENT_MODEL_NOT_ALLOWED` | 409 | `default_inference_model` is not on `inference_models_allowlist`, or the list is empty. Nothing was sent to the model or queued. | An administrator puts the default model on the list. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as `pending`. | Send the call again. |

**Example**: `snippets/illustrative/evaluate-a-transaction.sh`

### `POST /sar/draft`

Drafts a SAR narrative for an approved case and queues it as a proposal with status `drafted`.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call queues a new SAR with a new `sar_id`. |
| Limits | cites only the customer's 20 newest approved AML findings |

The narrative must contain at least one of those transaction ids exactly. `cited_transaction_ids` lists the ones it contains. A draft that cites none is not proposed.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `case_id` | string | yes | | Id of an approved case. 1 to 128 characters. |
| `reason` | string | yes | | 1 to 1000 characters, not blank. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `sar_id` | string | Id of the proposed SAR. |
| `case_id` | string | Echo of the input. |
| `narrative` | string | The draft, Markdown. |
| `cited_transaction_ids` | array of string | Transactions the narrative names. |
| `status` | string | `drafted`. |
| `retain_until` | ISO 8601 timestamp | Five years after creation. Lengthen it with `POST /sar/<sar-id>/retention`; it is never shortened. |
| `pending_change_id` | string | The proposal. |
| `proposal_status` | string | `queued`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of range. | Fix the named field. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No approved case has this id. | Approve the case proposal, then retry. |
| `FINANCIAL_KYC_AML_AGENT_AGENT_PROVENANCE_VIOLATION` | 422 | The customer has no approved AML finding, or the draft cites none. | Approve the transaction findings, then draft again. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The case or findings could not be read. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_INFERENCE_FAILED` | 502 | The model call failed or answered with empty text. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_SETTINGS_UNAVAILABLE` | 503 | A model setting could not be read or holds an invalid value. Nothing was sent to the model or queued. | Correct the setting, or send the call again. |
| `FINANCIAL_KYC_AML_AGENT_MODEL_NOT_ALLOWED` | 409 | `default_inference_model` is not on `inference_models_allowlist`, or the list is empty. Nothing was sent to the model or queued. | An administrator puts the default model on the list. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as `pending`. | Send the call again. |

**Example**: `snippets/illustrative/draft-a-sar.sh`

### `POST /sar/<sar-id>/file`

Queues a proposal that records the filing of an approved SAR draft: a new version with status `filed`, the filing time, the officer signature and the officer narrative.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project, and a gate token in `X-K9O-Gate-Token` (the `sar_file` irreversible action) |
| Idempotent | no. A SAR whose filing is still a pending proposal is not visible to this route, so a second call queues a second proposal. The approver is the control. |
| Limits | none set by the extension |

Nothing is transmitted to a regulator.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `sar_id` (path) | string | yes | | 1 to 128 characters. |
| `officer_signature` | string | yes | | 1 to 200 characters, not blank. |
| `officer_narrative` | string | yes | | 1 to 4000 characters, not blank. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `sar_id` | string | Echo of the path. |
| `status` | string | `filing_pending`. The filing is not in effect until the proposal is approved. |
| `filed_at` | ISO 8601 timestamp | Time of the proposal. |
| `officer_signature` | string | Echo of the input. |
| `pending_change_id` | string | The proposal. |
| `proposal_status` | string | `queued`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of range. | Fix the named field. |
| `K9O_GATE_REQUIRED` | 403 | No valid gate token. Answered by the gateway before the function runs. | Send the gate token for `sar_file`. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No approved SAR draft has this id. | Approve the draft proposal, then retry. |
| `FINANCIAL_KYC_AML_AGENT_SAR_ALREADY_FILED` | 409 | The latest approved version is `filed`. | None; it is filed. |
| `FINANCIAL_KYC_AML_AGENT_SAR_WITHDRAWN` | 409 | The draft was withdrawn. | Draft a new SAR. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The SAR could not be read. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as `pending`. | Send the call again. |

**Example**: `snippets/illustrative/file-a-sar.sh`

### `POST /sar/<sar-id>/withdraw`

Queues a proposal that withdraws an approved SAR draft that is not filed: a new version with status `withdrawn`. A withdrawn draft is removed by the next customer erase, without waiting for its retain-until time.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. A draft that is already withdrawn answers 409. |
| Limits | none set by the extension |

A SAR is never withdrawn when any approved version of it is filed, carries an officer signature, or has the status `filing_pending`. A filing that is still a pending proposal is not visible to this route; the approver is the control.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `sar_id` (path) | string | yes | | 1 to 128 characters. |
| `reason` | string | yes | | 1 to 1000 characters, not blank. Stored with the withdrawn version as `withdrawal_reason`. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `sar_id` | string | Echo of the path. |
| `status` | string | `withdrawn`. It is not in effect until the proposal is approved. |
| `withdrawn_at` | ISO 8601 timestamp | Time of the proposal. |
| `pending_change_id` | string | The proposal. |
| `proposal_status` | string | `queued`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of range. | Fix the named field. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No approved SAR draft has this id. | Approve the draft proposal, then retry. |
| `FINANCIAL_KYC_AML_AGENT_SAR_ALREADY_FILED` | 409 | A version of the SAR is filed, signed or pending filing. | None; it cannot be withdrawn. |
| `FINANCIAL_KYC_AML_AGENT_SAR_WITHDRAWN` | 409 | The latest approved version is already `withdrawn`. | None. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The SAR could not be read. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as `pending`. | Send the call again. |

### `POST /sar/<sar-id>/retention`

Queues a proposal that sets a later retain-until time on an approved SAR draft. A draft is created with a retain-until time five years after its creation. The time can be lengthened and never shortened.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | yes for the same time; each call queues a proposal |
| Limits | none set by the extension |

The time in force is the latest retain-until of any approved version of the SAR; a draft stored before retention was recorded counts as five years after its drafting time. The customer erase route keeps a SAR draft until that time has passed.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `sar_id` (path) | string | yes | | 1 to 128 characters. |
| `retain_until` | ISO 8601 timestamp | yes | | With a UTC offset, for example `2034-01-31T00:00:00Z`. Not earlier than the time in force. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `sar_id` | string | Echo of the path. |
| `status` | string | The SAR's current status. |
| `retain_until` | ISO 8601 timestamp | The proposed time, in UTC. It is not in effect until the proposal is approved. |
| `pending_change_id` | string | The proposal. |
| `proposal_status` | string | `queued`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `retain_until` is missing, not an ISO 8601 time with an offset, or not a valid time. | Fix the field. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No approved SAR draft has this id. | Approve the draft proposal, then retry. |
| `FINANCIAL_KYC_AML_AGENT_RETENTION_CANNOT_BE_SHORTENED` | 409 | `retain_until` is earlier than the time in force. The text names that time. | Send a later time. |
| `FINANCIAL_KYC_AML_AGENT_SAR_WITHDRAWN` | 409 | The draft was withdrawn. | None. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The SAR could not be read. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as `pending`. | Send the call again. |

### `GET /sar`

Lists approved SARs: the latest approved version of each, newest first by record time.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500; reads the 500 most recent approved SAR versions |

**Input** (query string)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `status` | string | no | all | `drafted`, `ratified`, `filed`, `rejected` or `withdrawn`. Only `drafted`, `filed` and `withdrawn` are written, so `ratified` and `rejected` return an empty list. |
| `limit` | integer | no | 50 | 1 to 500. |
| `cursor` | string | no | first page | The `next_cursor` of a previous call. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each item has `sar_id`, `case_id`, `narrative`, `cited_transaction_ids` (array of string), `status`, `drafted_at`, `retain_until`, and, for a filed SAR, `filed_at` and `officer_signature`, and, for a withdrawn one, `withdrawn_at`. |
| `next_cursor` | string | Present when more items follow. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `status`, `limit` or `cursor` is invalid. | Fix the parameter. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The read failed. | Send the call again. |

**Example**: `snippets/illustrative/list-sars.sh`

### `POST /cases/open`

Queues a proposal for a new case with status `open`.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call queues a new case with a new `case_id`. |
| Limits | none set by the extension |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `customer_id` | string | yes | | 1 to 128 characters. |
| `initiating_event_id` | string | yes | | A `finding_id` or `kyc_case_id` of the same customer, already approved. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `case_id` | string | Id of the proposed case. |
| `customer_id` | string | Echo of the input. |
| `status` | string | `open`. |
| `initiating_event_id` | string | Echo of the input. |
| `created_at` | ISO 8601 timestamp | |
| `pending_change_id` | string | The proposal. |
| `proposal_status` | string | `queued`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or out of range. | Fix the named field. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No approved finding or KYC case of this customer has that id. | Approve the finding first, or correct the id. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The initiating event could not be read. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as `pending`. | Send the call again. |

**Example**: `snippets/illustrative/open-a-case.sh`

### `POST /cases/<case-id>/close`

Queues a proposal that closes an approved case, or escalates it to counsel.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. Each call queues a new version of the case. |
| Limits | none set by the extension |

The outcome `escalated_to_counsel` records status `escalated` with no closing time. Any other outcome records `closed` with the closing time. An escalated case can still be closed. The outcome `sar_filed` does not check that a SAR exists.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `case_id` (path) | string | yes | | 1 to 128 characters. |
| `outcome` | string | yes | | `sar_filed`, `no_action`, `escalated_to_counsel` or `false_positive`. |
| `officer_note` | string | yes | | 1 to 2000 characters, not blank. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `case_id`, `customer_id`, `initiating_event_id`, `created_at` | string | From the approved case. |
| `status` | string | `closed` or `escalated`. |
| `closed_at` | ISO 8601 timestamp | Only when `status` is `closed`. |
| `outcome` | string | Echo of the input. |
| `pending_change_id` | string | The proposal. |
| `proposal_status` | string | `queued`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing or the outcome is not listed. | Fix the named field. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No approved case has this id. | Approve the case, then retry. |
| `FINANCIAL_KYC_AML_AGENT_CALLER_NOT_ALLOWED` | 403 | `POST /schedules/screening-recheck` from a caller that is not the scheduler's `screening-recheck` schedule. | no | None. |
| `FINANCIAL_KYC_AML_AGENT_CUSTOMER_NAME_TOO_LONG` | 413 | `PUT /screening/customers` with a name over 200 characters. Nothing is stored. | after the fix | Shorten the name. |
| `FINANCIAL_KYC_AML_AGENT_CUSTOMER_LIMIT` | 429 | `PUT /screening/customers` with more than 200 customers, or an install that would hold more than 2,000. Nothing is stored. | after the fix | Send fewer, or remove names. |
| `FINANCIAL_KYC_AML_AGENT_CASE_ALREADY_CLOSED` | 409 | The latest approved version has status `closed`. | None; it is closed. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The case could not be read. | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The proposal was not accepted as `pending`. | Send the call again. |

**Example**: `snippets/illustrative/close-a-case.sh`

### `GET /cases`

Lists approved cases: the latest approved version of each, newest first by `created_at`.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 500; reads the 500 most recent approved case versions |

**Input** (query string): `status` (`open`, `closed` or `escalated`; default all), `limit` (integer, 1 to 500, default 50) and `cursor` (string, from a previous `next_cursor`), as for `GET /sar`.

**Output**

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Each item has `case_id`, `customer_id`, `status`, `initiating_event_id`, `created_at`, and, when set, `closed_at` and `outcome`. |
| `next_cursor` | string | Present when more items follow. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `status`, `limit` or `cursor` is invalid. | Fix the parameter. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The read failed. | Send the call again. |

### `GET /cases/<case-id>`

Returns one approved case with the approved records of the same customer.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | 20 KYC decisions, 50 AML findings |

**Output**

| Field | Type | Notes |
|---|---|---|
| `case_id`, `customer_id`, `status`, `initiating_event_id`, `created_at`, `closed_at`, `outcome` | | As in the case list. |
| `kyc_decisions` | array of object | The customer's newest approved KYC cases. Each has the fields of the `kyc_cases` record in camel case (`kyc_case_id`, `nationality`, `jurisdiction`, `stage`, `decision`, `risk_score`, `sanctions_hit`, `pep_hit`, `high_risk_jurisdiction`, `flags`, `risk_factors`, `narrative`, `evaluated_at`). `risk_score` is 0 to 100 here. |
| `aml_findings` | array of object | The customer's newest approved AML findings, with the fields of the `aml_findings` record in camel case. `risk_score` is 0 to 100 here. |
| `sar_drafts` | array of object | The case's SARs, newest first, in the shape of `GET /sar` items. |
| `transactions` | array of object | One per finding: `transaction_id`, `amount`, `currency`, `channel`, `counterparty_country`, `occurred_at`. |
| `officer_notes` | array of object | One per case version that has a note: `note_id`, `text`, `added_at`. No author is recorded. |

The KYC and AML arrays hold the customer's records, not only those that led to this case.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `case_id` is not 1 to 128 characters. | Fix the id. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No approved case has this id. | Approve the case proposal, then retry. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | A read failed. | Send the call again. |

**Example**: `snippets/illustrative/read-a-case.sh`

### `POST /risk/score`

Returns a customer's risk score from approved records. It reads only; it uses POST because the customer id is in the body.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | reads the 500 most recent approved records per collection |

The score is the highest of the latest approved KYC case's score and every approved AML finding's score, divided by 100. A held KYC case has no score: when the customer's latest approved KYC case is held, the route answers `409` `FINANCIAL_KYC_AML_AGENT_SCREENING_NOT_CONFIGURED` and no band. The band is `prohibited` when the latest approved KYC case has a sanctions hit on a loaded list, otherwise `high` at 0.7 or more, `medium` at 0.3 or more, else `low`.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `customer_id` | string | yes | | 1 to 128 characters. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `customer_id` | string | Echo of the input. |
| `score` | number | 0 to 1. |
| `risk_band` | string | `low`, `medium`, `high` or `prohibited`. |
| `computed_at` | ISO 8601 timestamp | |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `customer_id` is missing or too long. | Fix the field. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | The customer has no approved KYC case or AML finding. | Approve the proposals, then retry. |
| `FINANCIAL_KYC_AML_AGENT_SCREENING_NOT_CONFIGURED` | 409 | The customer's latest approved KYC case is held (screening not configured). | Load a sanctions list and evaluate the customer again. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | A read failed. | Send the call again. |

**Example**: `snippets/illustrative/read-risk-score.sh`

### `GET /screening/lists`

Lists the screening lists you loaded and says whether sanctions and PEP screening are configured. It never returns a list's entries.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER` in the project |
| Idempotent | yes (read only) |
| Limits | none |

**Output**

| Field | Type | Notes |
|---|---|---|
| `lists` | array of object | Each: `list_id`, `kind` (`sanctions` or `pep`), `format`, `entry_count`, `skipped_count`, `loaded_at` (ISO 8601 timestamp). Ordered by `list_id`. |
| `sanctions_screening` | string | `configured` when a sanctions list with entries is loaded, else `not_configured` (KYC cases are held). |
| `pep_screening` | string | `on` when a PEP list with entries is loaded and the install setting `pep_database_enabled` is on, else `off`. An unreadable or invalid setting answers `503` `FINANCIAL_KYC_AML_AGENT_SETTINGS_UNAVAILABLE`. |
| `on_not_configured` | string | The reason a case carries while sanctions screening is not configured: `screening not configured`. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The stored lists could not be read. | Send the call again. |

**Example**: `snippets/illustrative/read-screening-lists.sh`

### `PUT /screening/lists/<list-id>`

Loads a screening list, or replaces the list with the same id. A list has one format. The previous load stays in use until the replacement is stored in full, so a failed replace never leaves a part-loaded list in use.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN` in the project |
| Idempotent | yes. The same body replaces the list with the same entries. |
| Limits | 250,000 entries after parsing; 16,000,000 characters of `content`; entries of 3 or more characters |

The agent reads these file layouts. It ships none of the lists, fetches none and makes no claim about what a list covers.

| `format` | What is read |
|---|---|
| `plain_text` | One name per line. Blank lines and lines that start with `#` are ignored. |
| `ofac_sdn_csv` | The layout of the OFAC SDN CSV file: no header row, the name in the second column, `-0-` ignored, the type in the third column. A name written `LAST, FIRST` is also matched as `FIRST LAST` only when the type is `individual`; the name of an entity, a vessel or an aircraft, and of a row with no type column, is kept as written. Aliases in other columns are not read. |
| `eu_csv` | The layout of the EU consolidated list CSV file: semicolon-separated, a header row, the name in the `NameAlias_WholeName` column. |
| `un_xml` | The layout of the UN consolidated list XML file: the name parts of each `INDIVIDUAL` and `ENTITY` joined in order, and each `ALIAS_NAME`. |
| `uk_ofsi_csv` | The layout of the UK OFSI consolidated list CSV file: the header row is located, then the columns `Name 1` to `Name 6` are joined in order (or a `Name` column is read). |

Entries are lower-cased, runs of whitespace become one space and duplicates are merged. An entry shorter than 3 characters is skipped and counted in `skipped_count`.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `list_id` (path) | string | yes | | 1 to 64 characters: lower-case letters, digits and hyphens, starting with a letter or digit. |
| `kind` | string | yes | | `sanctions` or `pep`. |
| `format` | string | yes | | One of the formats above. |
| `content` | string | yes | | The text of the list file. |

**Output**: `list_id`, `kind`, `format`, `entry_count`, `skipped_count`, `loaded_at`.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The list id, `kind` or `format` is invalid; `content` is empty or over the limit; the list holds more than 250,000 entries; or `content` holds no usable entry in the stated format. Nothing is stored. | Fix the named problem. |
| `FINANCIAL_KYC_AML_AGENT_LIST_WRITE_FAILED` | 502 | The list could not be stored. A list loaded earlier stays in use. | Send the call again. |

**Example**: `snippets/illustrative/load-a-screening-list.sh`

### `POST /screening/lists/<list-id>/remove`

Removes a loaded list and its entries. Removing the last sanctions list returns sanctions screening to `not_configured`, so KYC cases are held; removing the last PEP list turns PEP screening off.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN` in the project |
| Idempotent | no. A second call answers `404`. |
| Limits | none |

**Output**: `list_id` and `removed` (`true`).

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The list id is invalid. | Fix the id. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No list has that id. | None. |
| `FINANCIAL_KYC_AML_AGENT_LIST_WRITE_FAILED` | 502 | The list could not be removed. | Send the call again. |

### `PUT /screening/customers`

Stores customer names for the daily re-screen. Up to 200 customers per request, each `{ customer_id, full_name }`; a customer id that is already stored has its name replaced. This is the only route that writes the store of names: the schedule route, the model and every other route never write it.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | yes. The same body stores the same names. |
| Limits | a name of up to 200 characters; 200 customers per request; 2,000 customers per install; a `customer_id` once per request |

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `customers` | array | yes | | 1 to 200 entries. |
| `customers[].customer_id` | string | yes | | 1 to 128 characters. |
| `customers[].full_name` | string | yes | | 1 to 200 characters; surrounding whitespace is trimmed. |

**Output**: `stored` (customers in the request), `added` (not stored before) and `replaced`. The answer never carries a name.

No retention period is declared for a stored name. It stays until `POST /screening/customers/<customer-id>/remove` removes it or `DELETE /customers/<customer-id>/records` erases the customer. A retention period is declared when the platform's retention field exists.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The body is not an object, `customers` is not a non-empty array, an id or a name is invalid, or an id appears twice. Nothing is stored. | Fix the named problem. |
| `FINANCIAL_KYC_AML_AGENT_CUSTOMER_NAME_TOO_LONG` | 413 | A name is longer than 200 characters. Nothing is stored. | Shorten the name. |
| `FINANCIAL_KYC_AML_AGENT_CUSTOMER_LIMIT` | 429 | More than 200 customers in the request, or the install would hold more than 2,000. Nothing is stored. | Send fewer, or remove names first. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The names could not be stored. | Send the call again. |

**Example**: `snippets/illustrative/store-customer-names.sh`

### `POST /screening/customers/<customer-id>/remove`

Removes one stored customer name. It writes nothing.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR` in the project |
| Idempotent | no. A second call answers `404`. |
| Limits | none |

**Output**: `customer_id` and `removed` (`true`).

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The customer id is not 1 to 128 characters. | Fix the id. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No customer with that id is stored. | None. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | The name could not be removed. | Send the call again. |

### `POST /schedules/screening-recheck`

The platform scheduler's daily re-screen (schedule `screening-recheck`, `@daily`, UTC). An operator cannot call it: the route takes no operator role, and any caller that is not the scheduler's `screening-recheck` schedule is refused with `403` before anything is read. The body is empty and is ignored.

| | |
|---|---|
| Called by | the platform scheduler |
| Needs | the `scheduled_screening_recheck_enabled` setting on |
| Idempotent | yes. A repeated run proposes the same ids; a case already approved under its id is skipped. |
| Limits | 2,000 stored names (5 pages of 500); a 20 second budget; at most `rescreen_max_proposals` proposals per run |

The setting is read first, on every run. Off answers `{ "skipped": "disabled" }`. A setting that cannot be read, or an invalid `rescreen_max_proposals`, answers `{ "skipped": "settings_unavailable" }`. Neither reads the lists or the names, and the run never falls back to on.

The run then reads the loaded lists and the stored names and compares each name with the lists as loaded now, by the install settings' match method (`screening_match_method`, `fuzzy_min_similarity`), read after the enable. A match setting that cannot be read, or is invalid, answers `{ "skipped": "settings_unavailable" }`; there is no fallback to another method. A request never changes it. Each name with a sanctions or PEP match is proposed, through Maker-Checker, as an open compliance case in `compliance_cases`:

| Field | Value |
|---|---|
| `case_id` | `rescreen-<customerId>-<fingerprint>`. The fingerprint is the first 16 hex characters of the SHA-256 of the sorted `list_id:loadId` pairs of the loaded lists. |
| `customer_id` | The stored customer id. |
| `status` | `open` |
| `initiating_event_id` | `rescreen:<fingerprint>` |
| `matched_lists` | The ids of the lists that matched, sorted. Never the matched entry or the name. |
| `match_method`, `match_min_similarity`, `match_method_source` | The method used, its threshold (`null` for `word_boundary`) and the source, always `setting`. |
| `created_at`, `recorded_at` | The run time. |

Loading a list again changes the fingerprint, so the same customer is proposed again under a new id. With the lists unchanged, a match whose id already has an approved record is skipped. A proposal that is still pending cannot be read back, so each run proposes it again under the same id, within the run's cap. The names are compared in order of customer id, starting at a position that moves by 500 names each UTC day (wrapping), so a run that stops on the time budget reaches other names the next day. The matches are taken in order of customer id, starting at an offset that moves by `rescreen_max_proposals` each day, so a match the cap left over is reached on a later day. The run calls no model, sends no message and writes nothing but its proposals.

**Output.** Counts only, never a customer id, name or list entry.

| Field | Type | Notes |
|---|---|---|
| `skipped` | string | Present when the run did not compare names: `disabled`, `settings_unavailable`, `lists_unreadable` (a list could not be read in full), `screening_not_configured` (no sanctions list is loaded: never a clean result), `store_over_cap` (more than 2,000 names, or more than 5 pages), `time_budget` (the 20 second budget ran out while reading names). A skipped run proposes nothing. |
| `screened` | integer | Stored names compared with the lists. |
| `stored` | integer | Names in the store when the run read it. A run covered every name only when `screened` equals `stored` and `stopped` is absent. |
| `hits` | integer | Names with a sanctions or PEP match. |
| `match_method`, `min_similarity`, `match_method_source` | string, integer or null, string | The method the run used, its threshold and `setting`. Present on a run and on a skip that happened after the settings were read. |
| `proposed` | integer | Cases proposed in this run. |
| `skipped_existing` | integer | Matches whose id already has an approved record. |
| `capped` | integer | Matches this run did not reach. |
| `stopped` | string | Present when a bound ended the run early: `proposal_cap`, `time_budget` (the 20 second budget ended the name walk or the proposals; `screened` can be below `stored`) or `read_failed`. |
| `audit` | string | `emitted` or `failed`. The run tries to emit one audit event, best effort. Nothing relies on it and a failure does not change the run. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `FINANCIAL_KYC_AML_AGENT_CALLER_NOT_ALLOWED` | 403 | The caller is not the scheduler's `screening-recheck` schedule. | None; only the scheduler calls it. |
| `COLLECTION_MISSING` | 409 | The `compliance_cases` collection does not exist. | An operator creates it. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | The stored names could not be read. | None; the next run continues. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | A case could not be proposed. | None; the next run continues. |

### `POST /erasure/subject`

The platform's subject-erasure call. The manifest declares it as the erasure hook, with auth `erasure` and no minimum role. An operator cannot call it.

| | |
|---|---|
| Called by | the platform, when a subject is erased |
| Needs | the platform's erasure call; no operator role |
| Idempotent | yes. A retry with the same `deliveryId` answers the same. |
| Limits | `matches` has at most 64 entries; the answer is far under 4 KiB |

The agent stores no email, phone number or platform user id. It keeps records by the customer, applicant and load ids your systems supply, so it cannot match any of them to the platform subject. It deletes nothing here and says so in counts. Remove the records you hold for a customer with `DELETE /customers/<customer-id>/records`.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `deliveryId` | string | yes | | 1 to 128 characters. Stable across retries. |
| `erasureId` | string | yes | | 1 to 128 characters. |
| `subjectId` | string | yes | | 1 to 128 characters. The opaque platform subject id. |
| `matches` | array | yes | | Per declared table or collection: `{ kind, name, count }`, with `name` of lowercase letters, digits and underscores (a collection's full name carries one dot, `_ext_financial_kyc_aml_agent.<name>`) and `count` a non-negative integer. |

**Output**

`{ "status": "done", "outcome": { ... } }`. Every `outcome` value is an integer.

| Field | Notes |
|---|---|
| `deleted` | Records this call deleted for the subject. Always 0. |
| `not_found` | The sum of the declared matches the agent could not map to the subject, and at least 1, so the answer is never a silent zero. |

The answer carries no other key. Records keyed by your customer id are removed with `DELETE /customers/<customer-id>/records`.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | The body is not an object with the fields above. | None; the platform sends the shape above. |

### `DELETE /customers/<customer-id>/records`

Removes the records the agent holds for one customer, except filed SARs.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN` in the project |
| Idempotent | yes. A rerun finds nothing left and answers `deleted: 0`. |
| Limits | none; it pages through everything held for the customer |

It removes the customer's stored name (the `screening_customers` row), the customer's records in `kyc_cases`, `aml_findings` and `compliance_cases`, and the versions of a SAR that is not filed once its retain-until time has passed, or at once when its latest version is `withdrawn`. It keeps every version of a SAR where any version is filed, has the status `filing_pending`, a filing time or an officer signature, or has a status the extension does not write. It keeps every other SAR draft until the latest retain-until time of its versions has passed, and keeps a draft whose time cannot be read. The answer is the same whether or not a SAR was kept. A proposal that is still pending is not reachable and is not removed.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `customer_id` (path) | string | yes | | 1 to 128 characters. |

**Output**

| Field | Type | Notes |
|---|---|---|
| `customer_id` | string | Echo of the path. |
| `deleted` | integer | Records this call removed, the stored name included. It is not a running total across calls. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `customer_id` is not 1 to 128 characters. | Fix the id. |
| `COLLECTION_MISSING` | 409 | A route reached a collection that does not exist in the project. The body adds `collection`, the full collection name; the text reads `The collection "<name>" does not exist in this project. An operator creates it in the Console (Data > Collections) before this route can be used.` | after the collection is created | An operator creates the named collection, then call again. |
| `FINANCIAL_KYC_AML_AGENT_SCREENING_NOT_CONFIGURED` | 409 | `POST /risk/score` for a customer whose latest approved KYC case is held: it has no score. | after a list is loaded and the customer is evaluated again | Load a sanctions list and evaluate the customer again. |
| `FINANCIAL_KYC_AML_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a delete. It was not applied, no `deleted` count is returned, and earlier removals stay removed. | Approve the queued change or lift the policy, then call again. |
| `FINANCIAL_KYC_AML_AGENT_SCREENING_OVERRIDE_WEAKENS` | 403 | `POST /kyc/evaluate`: the request asks for a weaker match than the install setting. Nothing was screened or queued. | no | Ask for the same or a wider match. |
| `FINANCIAL_KYC_AML_AGENT_SETTINGS_UNAVAILABLE` | 503 | `POST /kyc/evaluate`, `POST /aml/evaluate` or `POST /sar/draft`: a model setting could not be read or holds an invalid value; `GET /screening/lists`: the PEP setting could not be read or is invalid. Nothing was sent to the model and nothing was queued. | yes | Send the call again; if it persists, correct the setting. |
| `FINANCIAL_KYC_AML_AGENT_MODEL_NOT_ALLOWED` | 409 | `POST /kyc/evaluate`, `POST /aml/evaluate` or `POST /sar/draft`: `default_inference_model` is not on `inference_models_allowlist`, or the list is empty. Nothing was sent to the model or queued. | no | An administrator puts the default model on the list. |
| `FINANCIAL_KYC_AML_AGENT_SCREENING_UNAVAILABLE` | 502 | `POST /kyc/evaluate`: the stored lists or the match or PEP settings could not be read, so the customer was not screened. Nothing was queued. | yes | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_LIST_WRITE_FAILED` | 502 | A screening list could not be stored or removed. A list loaded earlier stays in use. | yes | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_ERASE_FAILED` | 502 | A read or delete failed part-way. | Call again; it continues. |

**Example**: `snippets/illustrative/erase-customer-records.sh`

## 3. Tables

### Collections the routes write

These four collections hold the agent's records. Names are `_ext_financial_kyc_aml_agent.<name>`. Each run adds a record with a gateway-assigned `id`; the customer id is an attribute. Write: only through an approved proposal. Read: through the routes in section 2, approved records only; a read returns at most 500 records. Delete: through the erase route. No expiry. The extension defines no index.

**`kyc_cases`**

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `kyc_case_id` | string | no | Id the route returns as `kyc_case_id`. |
| `customer_id` | string | no | |
| `nationality` | string | no | Two letters, upper case. |
| `jurisdiction` | string | no | `US`, `EU`, `UK`, `SG`, `CA` or `AU`. |
| `identity_document_count` | integer | no | Number of file ids sent. |
| `stage` | string | no | `decision_proposed`, or `screening_held`. |
| `decision` | string | no | `approve`, `edd_required` or `held`. |
| `hold_reason` | string | yes | `screening not configured` on a held case. |
| `risk_score` | number | no | 0 to 100; 0 on a held case, which has no score. |
| `sanctions_screening` | string | no | `hit`, `clear` or `not_configured`. |
| `pep_screening` | string | no | `hit`, `clear` or `off`. |
| `sanctions_lists_checked`, `pep_lists_checked`, `matched_lists` | array of string | no | Ids of the lists compared with, and of the lists that matched. |
| `match_method` | string | no | `word_boundary` or `fuzzy`. Absent on a case stored before 1.7.0. |
| `match_min_similarity` | integer | yes | The `fuzzy` threshold; `null` for `word_boundary`. |
| `match_method_source` | string | no | `setting` or `request`. |
| `sanctions_hit`, `pep_hit`, `high_risk_jurisdiction` | boolean | no | `sanctions_hit` and `pep_hit` are `true` only on a hit. |
| `flags` | array of string | no | Screening flags raised. |
| `risk_factors` | array of string | no | From the model. |
| `narrative` | string | no | Model text. |
| `evaluated_at` | ISO 8601 timestamp | no | |

**`aml_findings`**

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `finding_id` | string | no | Id the route returns as `finding_id`. |
| `transaction_id`, `customer_id` | string | no | |
| `pattern` | string | yes | One of the five patterns. |
| `risk_score` | number | no | 0 to 100. |
| `action` | string | no | `file_sar`, `monitor` or `no_action`. |
| `sar_recommended` | boolean | no | |
| `narrative` | string | no | Model text. |
| `channel` | string | no | |
| `amount` | number | no | As sent. |
| `currency`, `counterparty_country` | string | no | Empty when not sent. |
| `occurred_at`, `evaluated_at` | ISO 8601 timestamp | no | |

**`sar_drafts`**

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `sar_id`, `case_id`, `customer_id` | string | no | |
| `status` | string | no | `drafted`, `filed` or `withdrawn`. |
| `reason` | string | no | |
| `narrative` | string | no | The draft. SAR-confidential free text. |
| `cited_transaction_ids` | array of string | no | |
| `drafted_at`, `recorded_at` | ISO 8601 timestamp | no | The latest `recorded_at` is the current version. |
| `filed_at`, `officer_signature`, `officer_narrative` | ISO 8601 timestamp, string, string | yes | Set on the filed version. |
| `retain_until` | ISO 8601 timestamp | yes | Five years after `drafted_at` when the draft is created; later versions carry it forward. Only lengthened. Absent on a draft stored before 1.5.0. |
| `withdrawn_at`, `withdrawal_reason` | ISO 8601 timestamp, string | yes | Set on the withdrawn version. |

**`compliance_cases`**

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `case_id`, `customer_id`, `initiating_event_id` | string | no | |
| `matched_lists` | array of string | yes | The ids of the lists a daily re-screen matched. Set only on a case the re-screen proposes; later versions of the case do not carry it. |
| `status` | string | no | `open`, `closed` or `escalated`. |
| `created_at`, `recorded_at` | ISO 8601 timestamp | no | The latest `recorded_at` is the current version. |
| `closed_at` | ISO 8601 timestamp | yes | Set when closed. |
| `outcome`, `officer_note` | string | yes | Set on a close or escalation. |

### SQL tables in the extension's own schema

The migrations leave these three tables. Migration `002_screening_lists` creates `screening_lists` and `screening_entries`, which the screening routes read and write. Migration `004_screening_customers` creates `screening_customers`, which `PUT /screening/customers` writes and the daily re-screen reads. Migration `001_initial` created four more tables that no route read or wrote, and migration `003_drop_unwritten_tables` drops them (its down migration recreates them empty). Indexes are on the columns named.

| Table | Columns | Indexes |
|---|---|---|
| `screening_lists` | `list_id` text primary key, matching `^[a-z0-9][a-z0-9-]{0,63}$`; `kind` text, `sanctions` or `pep`; `format` text, one of the five formats; `load_id` text, the load in use; `entry_count` integer, above 0; `skipped_count` integer, default 0; `loaded_at` timestamptz, default now | primary key |
| `screening_entries` | `id` bigserial primary key; `list_id` text; `load_id` text; `name` text, the lower-cased entry | `list_id`, `load_id` |
| `screening_customers` | `customer_id` text primary key, 1 to 128 characters; `full_name` text, 1 to 200 characters; `added_at` timestamptz, default now | primary key |

## 4. Schedules

One.

| Name | When | Calls | What it does |
|---|---|---|---|
| `screening-recheck` | `@daily`, UTC | `POST /schedules/screening-recheck` | Compares the stored customer names with the loaded lists and proposes a compliance case for each match. Does nothing while `scheduled_screening_recheck_enabled` is off or unreadable. Calls no model. |

## 5. Settings

Eight install settings, all protected (a change needs a fresh step-up). Each is read fresh on every request that uses it, and a value that cannot be read, or is not valid, stops that work: nothing falls back to a weaker value. The request body cannot change any of them.

| Key | Type | Default | Notes |
|---|---|---|---|
| `scheduled_screening_recheck_enabled` | boolean | `false` | Turns the daily re-screen on. Off, or unreadable, means the run does nothing. |
| `rescreen_max_proposals` | integer, 1 to 100 | 25 | The most cases one run proposes. Read only while the re-screen is on. A value outside the range, or not a whole number, stops the re-screen until it is corrected. |
| `screening_match_method` | enum: `word_boundary`, `fuzzy` | `word_boundary` | The match method of every screening. A value that cannot be read stops screening and the daily re-screen; nothing falls back to another method. A request can widen it for one call, never weaken it. |
| `fuzzy_min_similarity` | integer, 70 to 100 | 85 | The `fuzzy` threshold in percent. A value outside the range, or not a whole number, stops screening and the daily re-screen. A request can lower it for one call, never raise it. |
| `pep_database_enabled` | boolean | `true` | Whether names are compared with the PEP lists you load. `false` weakens the control: the PEP stage is `off` even with a PEP list loaded and `GET /screening/lists` reports `pep_screening: off`. A value that is not a boolean, or cannot be read, stops screening (`502` on `POST /kyc/evaluate`, `503` on `GET /screening/lists`) and the daily re-screen (`settings_unavailable`). |
| `inference_models_allowlist` | list of enum: `phi-3-mini`, `mistral-7b` (at most 2) | `["phi-3-mini"]` | The models the agent may call. The default model must be on the list; if not, or the list is empty, `POST /kyc/evaluate`, `POST /aml/evaluate` and `POST /sar/draft` answer 409 `FINANCIAL_KYC_AML_AGENT_MODEL_NOT_ALLOWED` and send nothing to the model. An invalid or unreadable value answers 503 `FINANCIAL_KYC_AML_AGENT_SETTINGS_UNAVAILABLE`. |
| `default_inference_model` | enum: `phi-3-mini`, `mistral-7b` | `phi-3-mini` | The model every call to those three routes uses. A `model` field in a body is ignored. The daily re-screen calls no model. |
| `audit_inference_execution_enabled` | boolean | `false` | When on, each model call tries to emit one audit event, `extensions.financial_kyc_aml_agent.inference_executed`, with the route, the model and the outcome (`ok` or `failed`) and no customer name, prompt or model text. The emit is best effort: a refused emit changes nothing, and the platform stores no extension audit event yet. |

## 6. Events the extension writes

With `audit_inference_execution_enabled` on, each model call tries to emit one event, `extensions.financial_kyc_aml_agent.inference_executed`, with the route, the model and the outcome and nothing else; it is best effort and the platform stores no extension audit event yet. The daily re-screen tries to emit one audit event per run, `extensions.financial_kyc_aml_agent.screening_recheck_run`, with the schedule name, `skipped`, `ran` or `failed`, and counts (`records_read`, `proposals_made`, `alerts_raised`, `hits`), and, once the match settings were read, `match_method`, `min_similarity` and `match_method_source` (`setting`). It carries no customer id, name or list entry. The emit is best effort: nothing relies on it, and no run is reported as audited. `POST /kyc/evaluate` tries to emit `extensions.financial_kyc_aml_agent.kyc_screening_run` once per call, best effort and relied on by nothing: `outcome` (`screened` or `refused`), the method name, the threshold, the source, the sanctions and PEP states and the number of matches; a refused call carries `reason: override_weakens`. It carries no name, no entry and no customer id. The extension writes no other event.

## 7. Errors

Every failure the function returns has the body `{ "ok": false, "error": string, "code": string }`; `COLLECTION_MISSING` also carries `"collection": string`. No error carries a `reason` field; where a code covers two conditions, the `error` text tells them apart, as listed.

| Code | Status | When | A retry can succeed | What to do |
|---|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A field is missing, mistyped or out of range, a `status` filter, `limit` or `cursor` is invalid, or a screening list's id, `kind`, `format` or content is invalid. The text names the field. | after the fix | Fix the named field. |
| `K9O_GATE_REQUIRED` | 403 | `POST /sar/<sar-id>/file` without a valid gate token. Answered by the gateway, never by the function. | with a gate token | Send the gate token for `sar_file`. |
| `FINANCIAL_KYC_AML_AGENT_RECORD_NOT_FOUND` | 404 | No approved record has the id, or the customer has none. The record may still be a pending proposal. | after approval | Have an admin approve the proposal in the approval queue, then retry. |
| `FINANCIAL_KYC_AML_AGENT_AGENT_PROVENANCE_VIOLATION` | 422 | SAR draft. Text `The case's customer has no approved AML finding to cite.`: the customer has no approved finding. Text `The draft did not cite any approved transaction.`: the model text named none. | yes | Approve findings first; for the second text, draft again. |
| `FINANCIAL_KYC_AML_AGENT_CASE_ALREADY_CLOSED` | 409 | Close of a case whose latest approved version is `closed`. | no | None. |
| `FINANCIAL_KYC_AML_AGENT_SAR_ALREADY_FILED` | 409 | Filing a SAR whose latest approved version is `filed`, or withdrawing a SAR with a version that is filed, signed or pending filing. | no | None. |
| `FINANCIAL_KYC_AML_AGENT_SAR_WITHDRAWN` | 409 | Filing, withdrawing or changing the retention of a SAR draft that is withdrawn. | no | None. |
| `FINANCIAL_KYC_AML_AGENT_RETENTION_CANNOT_BE_SHORTENED` | 409 | A retain-until time earlier than the one in force. | after the fix | Send a later time. |
| `FINANCIAL_KYC_AML_AGENT_ERASE_QUEUED` | 409 | An approval policy queued a delete during erasure; nothing was applied and the erasure is not complete. | after approval | Approve the queued change or lift the policy, then call again. |
| `FINANCIAL_KYC_AML_AGENT_INFERENCE_FAILED` | 502 | The model call failed, or a SAR draft came back empty. | yes | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_WRITE_FAILED` | 502 | A proposal failed, or its answer was not `pending`. Nothing was queued. | yes | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_READ_FAILED` | 502 | A read of approved records failed. | yes | Send the call again. |
| `FINANCIAL_KYC_AML_AGENT_ERASE_FAILED` | 502 | A read or delete failed during erasure. Records already removed stay removed. | yes | Call again; it continues. |
