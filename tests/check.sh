#!/usr/bin/env bash
# Usage: tests/check.sh NAME
# Fails unless every request in the saved result was sent and answered.
set -euo pipefail
cd "$(dirname "$0")/.."

result=tests/results/$1.json
if [ ! -s "$result" ]; then
  echo "$1: no result was saved" >&2
  exit 1
fi
if ! jq -e '.requests > 0 and .failed == 0 and .not_sent == 0' "$result" > /dev/null; then
  echo "$1: requests were lost" >&2
  cat "$result" >&2
  exit 1
fi
echo "$1: every request was sent and answered"
