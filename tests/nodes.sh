# Read from the other scripts: asks the machines what really happened to them.
on() { limactl shell --workdir / "$1" sudo "${@:2}" < /dev/null; }
boot_id() { on "$1" cat /proc/sys/kernel/random/boot_id; }
boot_time() { on "$1" awk '/^btime/ {print $2}' /proc/stat; }
upgrades() { on "$1" awk '$3 == "upgrade" {n++} END {print n + 0}' /var/log/dpkg.log; }
pending() { on "$1" apt-get --simulate dist-upgrade | awk '$1 == "Inst" {n++} END {print n + 0}'; }
