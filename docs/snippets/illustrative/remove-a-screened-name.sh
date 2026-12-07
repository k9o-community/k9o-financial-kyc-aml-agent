#!/bin/sh
# Removes one stored name from screening.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/financial-kyc-aml-agent/api/screening/customers/<customer-id>/remove" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
