#!/bin/sh
# Proposes withdrawing an approved SAR draft that is not filed.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/financial-kyc-aml-agent/api/sar/<sar-id>/withdraw" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"reason": "Opened in error."}'
