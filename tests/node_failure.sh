#!/usr/bin/env bash
# One node does not come back healthy after its reboot. The run has to stop,
# leave that node out and keep the others serving. Once the node is repaired,
# a second run has to start with it and finish the job.
set -euo pipefail
cd "$(dirname "$0")/.."

broken=n2

source tests/nodes.sh
servers() {
  echo "show stat" | limactl shell --workdir / lb sudo nc -N -U /run/haproxy/admin.sock \
    | awk -F, '/^(app|api),n/ {print $1 "/" $2 "=" $18}' | sort | paste -sd' ' -
}
expect() {
  if [ "$2" != "$3" ]; then
    printf 'FAILED: %s\n  expected: %s\n  found:    %s\n' "$1" "$2" "$3" >&2
    exit 1
  fi
  echo "ok: $1"
}

all_up="api/n1=UP api/n2=UP api/n3=UP app/n1=UP app/n2=UP app/n3=UP"
one_out="api/n1=UP api/n2=MAINT api/n3=UP app/n1=UP app/n2=MAINT app/n3=UP"
expect "every node is in service at the start" "$all_up" "$(servers)"

n1_boot=$(boot_id n1)
n2_boot=$(boot_id n2)
n3_boot=$(boot_id n3)
n1_upgrades=$(upgrades n1)
n3_upgrades=$(upgrades n3)

# It keeps running now, but does not start again after the reboot.
on "$broken" systemctl disable k3s

log=tests/results/failure.log
rm -f "$log"
if ANSIBLE_LOG_PATH=$log tests/measure.sh failure ansible-playbook playbooks/patch.yml --extra-vars patch_api_retries=36; then
  echo "FAILED: the run finished as if every node were healthy" >&2
  exit 1
fi

expect "n1 was patched" yes "$([ "$(upgrades n1)" -gt "$n1_upgrades" ] && [ "$(pending n1)" -eq 0 ] && echo yes)"
expect "n1 rebooted" changed "$([ "$(boot_id n1)" = "$n1_boot" ] || echo changed)"
expect "n2 rebooted" changed "$([ "$(boot_id n2)" = "$n2_boot" ] || echo changed)"
expect "the only failure was n2 not getting Kubernetes back" \
  "n2: Wait until Kubernetes answers on this node" \
  "$(awk '/TASK \[/ {sub(/.*TASK \[/, ""); sub(/\].*/, ""); task = $0}
    /(fatal|failed): \[/ {sub(/.*(fatal|failed): \[/, ""); sub(/[] ].*/, ""); print $0 ": " task}' "$log")"
expect "k3s is off on n2, as this test left it" "disabled inactive" \
  "$(on n2 systemctl is-enabled k3s || true) $(on n2 systemctl is-active k3s || true)"
expect "n3 did not reboot" "$n3_boot" "$(boot_id n3)"
expect "n3 was not patched" "$n3_upgrades" "$(upgrades n3)"
expect "only n2 is out of HAProxy" "$one_out" "$(servers)"
expect "n2 is cordoned" true "$(on n1 k3s kubectl get node lima-n2 -o 'jsonpath={.spec.unschedulable}')"
tests/check.sh failure

on lb systemctl reload haproxy
sleep 5
expect "n2 is still out after HAProxy reloads" "$one_out" "$(servers)"

on "$broken" systemctl enable --now k3s
tests/measure.sh recovery ansible-playbook playbooks/patch.yml
tests/check.sh recovery

n1_time=$(boot_time n1)
n2_time=$(boot_time n2)
n3_time=$(boot_time n3)
expect "the second run started with n2" yes "$([ "$n2_time" -lt "$n1_time" ] && [ "$n1_time" -lt "$n3_time" ] && echo yes)"
expect "every node is back in service" "$all_up" "$(servers)"
