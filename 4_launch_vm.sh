#!/usr/bin/env bash
# Step 4 of 4: size, configure and start the macOS 27 VM.
#
# usage: ./4_launch_vm.sh [NAME] [options]
#   NAME                    the VM (default: the one step 3 created, else macos27)
#   --percent P             share of host CPU threads and RAM to give the guest (default 60)
#   --cpus N                vCPUs (overrides --percent for CPUs)
#   --memory SIZE           guest RAM, e.g. 8G (overrides --percent for RAM)
#   --ssh-port PORT         host port on 127.0.0.1 forwarded to the guest's SSH (default 10090)
#   --gpu GPU               auto, or a number/name from `reims-ctl gpus` (default auto)
#   --resolution WxH        window size, e.g. 1920x1080
#   --audio                 ask for virtio sound (see "Audio" below)
#   --headless              start without a window (`reims-ctl view NAME` shows the screen)
#   --first-boot-timeout M  minutes to wait for the first boot (default 120)
#   --dry-run               change nothing: print the sizing and the exact QEMU command
#
# Sizing: P% of host threads (at least 2, at most threads-1 and 8) and P% of RAM
# (at least 4 GiB, leaving 4 GiB to the host). Below 8 GiB the guest works but slowly.
#
# First boot: right after step 3 the VM still has to make its Data volume. This
# script starts it headless, waits until macOS resets it and Ambrosia stops
# ("boot failed:" on the serial console, or QEMU idle for 3 minutes), powers it
# off, runs `reims-restore finish-eacs` (up to 3 tries) and then starts it normally.
#
# Network: QEMU user-mode NAT (the guest reaches the Internet; the host reaches
# the guest's SSH on 127.0.0.1:PORT once Remote Login is enabled in macOS).
# Graphics: reims-vgpu's reims-graphics-pci device rendered through Vulkan.
# Audio: reims-ctl adds virtio-sound to arm64 VMs only under KVM; under TCG (this
# project) upstream has not booted a guest with it yet, so --audio is recorded
# but the VM has no sound device until upstream enables it.
set -euo pipefail
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

NAME='' PERCENT=60 CPUS='' MEMORY='' SSH_PORT=10090 GPU=auto RESOLUTION='' AUDIO=0
HEADLESS=0 DRY_RUN=0 FIRST_BOOT_TIMEOUT=120
POLL_SECONDS=${POLL_SECONDS:-20} # how often the first boot is checked (tests shorten it)
[[ $POLL_SECONDS =~ ^[1-9][0-9]*$ ]] || die "POLL_SECONDS must be a positive number" 2
while (($#)); do
  case $1 in
    --percent) PERCENT=${2:?}; shift ;;
    --cpus) CPUS=${2:?}; shift ;;
    --memory) MEMORY=${2:?}; shift ;;
    --ssh-port) SSH_PORT=${2:?}; shift ;;
    --gpu) GPU=${2:?}; shift ;;
    --resolution) RESOLUTION=${2:?}; shift ;;
    --audio) AUDIO=1 ;;
    --headless) HEADLESS=1 ;;
    --first-boot-timeout) FIRST_BOOT_TIMEOUT=${2:?}; shift ;;
    --dry-run) DRY_RUN=1 ;;
    -h | --help)
      sed -n '2,/^set -euo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'
      exit 0
      ;;
    -*) die "unknown option: $1 (see --help)" 2 ;;
    *) [[ -z $NAME ]] || die "only one VM name, please" 2; NAME=$1 ;;
  esac
  shift
done
if ! [[ $PERCENT =~ ^[0-9]+$ ]] || ((PERCENT < 10 || PERCENT > 90)); then die "--percent must be 10-90" 2; fi
[[ -z $CPUS || $CPUS =~ ^[1-9][0-9]*$ ]] || die "--cpus must be a positive number" 2
[[ -z $MEMORY || $MEMORY =~ ^[1-9][0-9]*[GgMm]$ ]] || die "--memory looks like 8G or 8192M" 2
if ! [[ $SSH_PORT =~ ^[0-9]+$ ]] || ((SSH_PORT < 1 || SSH_PORT > 65535)); then die "--ssh-port must be 1-65535" 2; fi
[[ $FIRST_BOOT_TIMEOUT =~ ^[1-9][0-9]*$ ]] || die "--first-boot-timeout must be minutes" 2

require_reims_tools
if [[ -z $NAME ]]; then
  NAME=$(head -n1 "$DATA_DIR/default-vm" 2> /dev/null || true)
  NAME=${NAME:-macos27}
fi

# vm_field FIELD: FIELD of this VM in `reims-ctl list --json` (empty if absent).
vm_field() {
  "$REIMS_CTL" list --json | python3 -c '
import json, sys
name, field = sys.argv[1], sys.argv[2]
for vm in json.load(sys.stdin):
    if vm.get("name") == name:
        v = vm.get(field)
        print("" if v is None else v)
        break
' "$NAME" "$1"
}

VM_DIR=$(vm_field dir)
[[ -n $VM_DIR ]] || die "no VM named '$NAME'. Create it with ./3_prepare_macos.py (list: $REIMS_CTL list)"
[[ $(vm_field state) != broken ]] || die "VM '$NAME' is broken: $REIMS_CTL show $NAME"

# --- Sizing --------------------------------------------------------------------------
threads=$(host_threads)
ram_mib=$(($(host_ram_kib) / 1024))
if [[ -z $CPUS ]]; then
  CPUS=$((threads * PERCENT / 100))
  ((CPUS > threads - 1)) && CPUS=$((threads - 1))
  ((CPUS > 8)) && CPUS=8
  ((CPUS < 2)) && CPUS=2
fi
if [[ -z $MEMORY ]]; then
  mem_gib=$((ram_mib * PERCENT / 100 / 1024))
  max_gib=$(((ram_mib / 1024) - 4))
  ((mem_gib > max_gib)) && mem_gib=$max_gib
  ((mem_gib >= 4)) || die "this host has $((ram_mib / 1024)) GiB of RAM: too little for macOS 27 plus the host"
  MEMORY="${mem_gib}G"
fi
mem_check=${MEMORY%[GgMm]}
[[ $MEMORY == *[Mm] ]] && mem_check=$((mem_check / 1024))
((mem_check >= 8)) || warn "guest RAM $MEMORY is below the 8G upstream tested with; expect swapping inside macOS"
((CPUS >= 4)) || warn "$CPUS vCPUs: under TCG every guest instruction is translated; expect a slow guest"

headline "VM '$NAME'"
echo "  host:   $threads threads, $((ram_mib / 1024)) GiB RAM, kernel $(uname -r)"
echo "  guest:  $CPUS vCPUs, $MEMORY RAM (${PERCENT}% rule), TCG (arm64 emulated on x86-64)"
echo "  disk:   $VM_DIR"
echo "  net:    user-mode NAT, SSH -> 127.0.0.1:$SSH_PORT"
echo "  gpu:    reims-graphics-pci on Vulkan device '$GPU'"

if ! kernel_at_least "$MIN_LINUX_MAJOR" "$MIN_LINUX_MINOR"; then
  if ((DRY_RUN)); then
    warn "kernel $(uname -r) < $MIN_LINUX_MAJOR.$MIN_LINUX_MINOR: a real start would be refused"
  else
    die "kernel $(uname -r) < $MIN_LINUX_MAJOR.$MIN_LINUX_MINOR: reims-vgpu refuses to start the VM (run ./1_check_and_install_deps.sh)"
  fi
fi

set_args=(--cpus "$CPUS" --memory "$MEMORY" --ssh-port "$SSH_PORT" --network true --gpu "$GPU")
[[ -n $RESOLUTION ]] && set_args+=(--resolution "$RESOLUTION")
((AUDIO)) && set_args+=(--audio true)

if ((DRY_RUN)); then
  headline "Dry run: settings that would be applied"
  echo "  $REIMS_CTL set $NAME ${set_args[*]}"
  headline "Current QEMU command for this VM (reims-ctl command)"
  "$REIMS_CTL" command "$NAME"
  exit 0
fi

"$REIMS_CTL" set "$NAME" "${set_args[@]}"
((AUDIO)) && warn "audio recorded, but reims-ctl gives arm64 VMs no sound device under TCG yet"

# --- First boot (Data volume by EACS) ---------------------------------------------
first_boot_left() { [[ -f $VM_DIR/isc.pre-eacs && -f $VM_DIR/aux.pre-eacs ]]; }
is_running() { [[ $(vm_field state) == running ]]; }

# cpu_ticks PID: user+system clock ticks QEMU has used so far.
cpu_ticks() { awk '{print $14 + $15}' "/proc/$1/stat" 2> /dev/null || echo 0; }

# wait_for_reset: return once the first boot has reset into Ambrosia and stopped.
wait_for_reset() {
  local deadline=$(($(date +%s) + FIRST_BOOT_TIMEOUT * 60)) start=$SECONDS
  local pid last_ticks=0 ticks idle=0 hz serial
  hz=$(getconf CLK_TCK)
  pid=$(vm_field pid)
  while (($(date +%s) < deadline)); do
    sleep "$POLL_SECONDS"
    if ! is_running; then
      log "QEMU has exited"
      return 0
    fi
    # Captured first: `reims-ctl logs | grep -q` under pipefail fails when grep exits early.
    serial=$("$REIMS_CTL" logs "$NAME" --serial -n 400 2> /dev/null || true)
    if grep -q 'boot failed:' <<< "$serial"; then
      log "Ambrosia reports the reset (serial console: boot failed)"
      return 0
    fi
    ticks=$(cpu_ticks "$pid")
    # Idle: under 5% of one CPU per poll, counted after the first 5 minutes.
    if [[ -n $pid ]] && ((SECONDS - start > 300 && ticks - last_ticks < hz * POLL_SECONDS / 20)); then
      idle=$((idle + POLL_SECONDS))
      if ((idle >= 180)); then
        log "QEMU has been idle for 3 minutes: the guest has stopped"
        return 0
      fi
    else
      idle=0
    fi
    last_ticks=$ticks
    printf '  first boot running: %d min\r' $(((SECONDS - start) / 60))
  done
  return 1
}

if first_boot_left; then
  headline "First boot: macOS creates its Data volume (under TCG this takes a while)"
  "$REIMS_CTL" set "$NAME" --logs true
  for try in 1 2 3; do
    log "first boot, try $try of 3"
    "$REIMS_CTL" start "$NAME" --headless
    if ! wait_for_reset; then
      "$REIMS_CTL" stop "$NAME" --force || true
      die "the first boot did not finish in $FIRST_BOOT_TIMEOUT minutes. Logs: $REIMS_CTL logs $NAME --serial -n 200 (raise --first-boot-timeout on a slow CPU)"
    fi
    echo
    if is_running; then "$REIMS_CTL" stop "$NAME" --force || true; fi
    log "reims-restore finish-eacs"
    "$REIMS_RESTORE" finish-eacs "$VM_DIR"
    if ! first_boot_left; then
      ok "first boot complete: the next start goes to Setup Assistant"
      break
    fi
    warn "reims-restore asks for one more first boot"
  done
  if first_boot_left; then
    die "the first boot still needs attention after 3 tries. Logs: $REIMS_CTL logs $NAME --serial -n 200"
  fi
fi

# --- Normal start -----------------------------------------------------------------
if is_running; then
  ok "VM '$NAME' is already running"
else
  start_args=()
  ((HEADLESS)) && start_args+=(--headless)
  log "starting '$NAME' (macOS takes several minutes to reach the desktop under TCG)"
  "$REIMS_CTL" start "$NAME" "${start_args[@]}"
fi
headline "Running"
echo "  screen:   $( ((HEADLESS)) && echo "$REIMS_CTL view $NAME" || echo "the reims-vgpu window")"
echo "  ssh:      ssh -p $SSH_PORT <user>@127.0.0.1   (enable Remote Login in macOS first)"
echo "  stop:     $REIMS_CTL stop $NAME"
echo "  logs:     $REIMS_CTL logs $NAME   |   $REIMS_CTL logs $NAME --serial"
