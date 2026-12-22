#!/usr/bin/env bash
# Patch every node under load. Passes only if no request is lost and this run
# patched and rebooted all three nodes.
set -euo pipefail
cd "$(dirname "$0")/.."
source tests/nodes.sh

nodes=(n1 n2 n3)
declare -A boot count
for node in "${nodes[@]}"; do
  boot[$node]=$(boot_id "$node")
  count[$node]=$(upgrades "$node")
done

status=0
tests/measure.sh after ansible-playbook playbooks/patch.yml || status=$?

patched=0
for node in "${nodes[@]}"; do
  installed=$(($(upgrades "$node") - count[$node]))
  left=$(pending "$node")
  rebooted=no
  [ "$(boot_id "$node")" = "${boot[$node]}" ] || rebooted=yes
  echo "$node: $installed packages upgraded, $left pending, rebooted: $rebooted"
  if [ "$installed" -gt 0 ] && [ "$left" -eq 0 ] && [ "$rebooted" = yes ]; then
    patched=$((patched + 1))
  fi
done

result=tests/results/after.json
if [ -s "$result" ]; then
  jq --argjson patched "$patched" '. + {nodes_patched: $patched}' "$result" > "$result.new"
  mv "$result.new" "$result"
fi

if [ "$status" -ne 0 ]; then
  echo "after: the patch run failed" >&2
  exit "$status"
fi
if [ "$patched" -ne "${#nodes[@]}" ]; then
  echo "after: only $patched of ${#nodes[@]} nodes were patched and rebooted" >&2
  exit 1
fi
tests/check.sh after
