#!/bin/sh
# Lists approved cases.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X GET "$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/financial-kyc-aml-agent/api/cases?limit=20" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
