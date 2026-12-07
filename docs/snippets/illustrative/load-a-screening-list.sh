#!/bin/sh
# Usage: ./load-a-screening-list.sh <list-id> <sanctions|pep> <format> <file>
# Fill <gateway-url> and <project-slug>; export K9O_OPERATOR_TOKEN with an operator token.
set -eu
BASE="<gateway-url>/@<project-slug>/extensions/financial-kyc-aml-agent/api"
LIST_ID="$1"; KIND="$2"; FORMAT="$3"; FILE="$4"
# jq builds the JSON body so the file's text is escaped correctly.
jq -n --arg kind "$KIND" --arg format "$FORMAT" --rawfile content "$FILE" '{kind: $kind, format: $format, content: $content}' |
  curl -sS -X PUT "$BASE/screening/lists/$LIST_ID" \
    -H "Authorization: Bearer $K9O_OPERATOR_TOKEN" \
    -H "Content-Type: application/json" \
    --data-binary @-
