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
