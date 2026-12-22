#!/usr/bin/env bash
# Usage: tests/measure.sh NAME COMMAND...
# Sends steady traffic while COMMAND runs and saves the result under NAME.
set -euo pipefail
cd "$(dirname "$0")/.."

name=$1
shift
mkdir -p tests/results
# An old result must never pass for a new one.
rm -f "tests/results/$name.json"

k6 run --quiet --no-usage-report --env NAME="$name" tests/load.js &
load=$!
sleep 10

status=0
"$@" || status=$?

sleep 10
kill -INT "$load"
wait "$load" || true
exit "$status"
