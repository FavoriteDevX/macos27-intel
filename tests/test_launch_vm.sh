#!/usr/bin/env bash
# Integration test for 4_launch_vm.sh against fake reims-ctl and reims-restore binaries:
#   1. --dry-run prints the 60% sizing and the VM's QEMU command, changing nothing
#   2. a VM still in its first boot: started headless, the reset is detected on the serial
#      console, the VM is powered off, finish-eacs runs, then the VM starts normally
#   3. a missing VM is refused
# Run: tests/test_launch_vm.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export BUILD_DIR="$TMP/build" DATA_DIR="$TMP/data" POLL_SECONDS=1 NO_COLOR=1
# CI kernels are older than reims-vgpu's floor; the fake reims-ctl does not care.
export MIN_LINUX_MAJOR=1 MIN_LINUX_MINOR=0
BIN="$BUILD_DIR/install/bin"
STATE="$TMP/state"
VM_DIR="$DATA_DIR/reims-ctl/vms/macos27"
mkdir -p "$BIN" "$STATE" "$VM_DIR"
echo stopped > "$STATE/state"
: > "$STATE/calls"

cat > "$BIN/reims-ctl" << EOF
#!/usr/bin/env bash
# Fake reims-ctl: records its calls and keeps the VM's state in files.
echo "reims-ctl \$*" >> "$STATE/calls"
case \$1 in
  list) printf '[{"name": "macos27", "dir": "%s", "state": "%s", "pid": %s}]\n' \
          "$VM_DIR" "\$(cat "$STATE/state")" "\$( [[ \$(cat "$STATE/state") == running ]] && echo \$\$ || echo null)" ;;
  set) ;;
  command) echo "qemu-system-aarch64 -accel tcg,thread=multi -M vmapple,uuid=0x1 ..." ;;
  start) echo running > "$STATE/state"; echo 0 > "$STATE/polls" ;;
  stop) echo stopped > "$STATE/state" ;;
  logs)
    n=\$((\$(cat "$STATE/polls") + 1)); echo \$n > "$STATE/polls"
    # The reset shows up on the third poll of the first boot.
    if [[ -f "$VM_DIR/isc.pre-eacs" ]] && ((n >= 3)); then echo "boot failed: no LocalPolicy"; else echo "booting"; fi ;;
  --version) echo "reims-ctl fake" ;;
  *) echo "unexpected: \$*" >&2; exit 9 ;;
esac
EOF
cat > "$BIN/reims-restore" << EOF
#!/usr/bin/env bash
echo "reims-restore \$*" >> "$STATE/calls"
[[ \$1 == finish-eacs && \$2 == "$VM_DIR" ]] || exit 9
rm -f "$VM_DIR/isc.pre-eacs" "$VM_DIR/aux.pre-eacs"
echo "\$2 is ready for its next boot, to Setup Assistant"
EOF
chmod +x "$BIN/reims-ctl" "$BIN/reims-restore"

pass=0
check() {
  if grep -q -- "$2" "$3"; then
    pass=$((pass + 1))
    echo "ok - $1"
  else
    echo "FAIL - $1: '$2' not in $3"
    cat "$3"
    exit 1
  fi
}

# 1. Dry run
"$ROOT/4_launch_vm.sh" --dry-run > "$TMP/dry.out" 2>&1
check "dry run prints the QEMU command" "vmapple,uuid" "$TMP/dry.out"
check "dry run shows 60% sizing" "(60% rule)" "$TMP/dry.out"
if grep -q '^reims-ctl set' "$STATE/calls"; then echo "FAIL - dry run changed settings"; exit 1; fi
pass=$((pass + 1)) && echo "ok - dry run changes nothing"

# 2. First boot then normal start
: > "$VM_DIR/isc.pre-eacs"
: > "$VM_DIR/aux.pre-eacs"
: > "$STATE/calls"
"$ROOT/4_launch_vm.sh" --cpus 4 --memory 8G > "$TMP/boot.out" 2>&1 || { cat "$TMP/boot.out"; exit 1; }
check "settings applied" "reims-ctl set macos27 --cpus 4 --memory 8G --ssh-port 10090" "$STATE/calls"
check "first boot is headless" "reims-ctl start macos27 --headless" "$STATE/calls"
check "reset detected on the serial console" "boot failed" "$TMP/boot.out"
check "VM powered off after the reset" "reims-ctl stop macos27 --force" "$STATE/calls"
check "finish-eacs ran on the VM directory" "reims-restore finish-eacs $VM_DIR" "$STATE/calls"
check "first boot reported complete" "first boot complete" "$TMP/boot.out"
if [[ -f $VM_DIR/isc.pre-eacs ]]; then echo "FAIL - EACS markers left"; exit 1; fi
pass=$((pass + 1)) && echo "ok - EACS markers gone"
last_start=$(grep 'reims-ctl start' "$STATE/calls" | tail -1)
if [[ $last_start != "reims-ctl start macos27" ]]; then echo "FAIL - final start was '$last_start'"; exit 1; fi
pass=$((pass + 1)) && echo "ok - final start opens the window"

# 3. Missing VM
if "$ROOT/4_launch_vm.sh" nosuchvm > "$TMP/missing.out" 2>&1; then echo "FAIL - missing VM accepted"; exit 1; fi
check "missing VM refused" "no VM named 'nosuchvm'" "$TMP/missing.out"

echo "all $pass checks passed"
