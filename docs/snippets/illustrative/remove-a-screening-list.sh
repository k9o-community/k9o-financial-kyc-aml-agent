#!/bin/sh
# Removes one loaded screening list.
# Needs K9O_GATEWAY_URL, K9O_PROJECT_SLUG, K9O_OPERATOR_TOKEN.
set -eu

curl -sS -X POST "$K9O_GATEWAY_URL/@$K9O_PROJECT_SLUG/extensions/financial-kyc-aml-agent/api/screening/lists/<list-id>/remove" \
  -H "Authorization: Bearer $K9O_OPERATOR_TOKEN"
