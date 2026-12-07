#!/bin/sh
# Proposes a later retain-until time for an approved SAR draft.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/financial-kyc-aml-agent/api/sar/<sar-id>/retention" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"retain_until": "2035-01-01T00:00:00Z"}'
