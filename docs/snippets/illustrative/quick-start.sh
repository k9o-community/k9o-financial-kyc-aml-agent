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
