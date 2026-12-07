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
