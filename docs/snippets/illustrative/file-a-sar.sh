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
