#!/usr/bin/env bash
# One node does not come back healthy after its reboot. The run has to stop,
# leave that node out and keep the others serving. Once the node is repaired,
# a second run has to start with it and finish the job.
set -euo pipefail
cd "$(dirname "$0")/.."

broken=n2

on() { limactl shell --workdir / "$1" sudo "${@:2}" < /dev/null; }
boot_id() { on "$1" cat /proc/sys/kernel/random/boot_id; }
boot_time() { on "$1" awk '/^btime/ {print $2}' /proc/stat; }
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

# It keeps running now, but does not start again after the reboot.
on "$broken" systemctl disable k3s

if tests/measure.sh failure ansible-playbook playbooks/patch.yml --extra-vars patch_api_retries=36; then
  echo "FAILED: the run finished as if every node were healthy" >&2
  exit 1
fi

expect "n1 was patched before the failure" changed "$([ "$(boot_id n1)" = "$n1_boot" ] || echo changed)"
expect "n2 rebooted" changed "$([ "$(boot_id n2)" = "$n2_boot" ] || echo changed)"
expect "n3 was not touched" "$n3_boot" "$(boot_id n3)"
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
