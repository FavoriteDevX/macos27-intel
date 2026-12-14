# shellcheck shell=bash
# shellcheck disable=SC2034  # variables used by the scripts that source this file
# Shared settings and helpers for the numbered scripts. Sourced, never run directly.
#
# Layout (everything stays inside the project directory, nothing in ~/.local):
#   build/src/        upstream sources, cloned at pinned commits
#   build/cache/      compiler caches and QEMU build trees  (XDG_CACHE_HOME)
#   build/install/    reims-ctl and reims-restore binaries   (CARGO_INSTALL_ROOT)
#   build/logs/       one log file per build step
#   data/             QEMU install, Ambrosia image, IPSWs and VMs (XDG_DATA_HOME)
# Deleting build/ is always safe; data/ holds your virtual machines.

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$PROJECT_ROOT/build}"
DATA_DIR="${DATA_DIR:-$PROJECT_ROOT/data}"
SRC_DIR="$BUILD_DIR/src"
LOG_DIR="$BUILD_DIR/logs"
INSTALL_ROOT="$BUILD_DIR/install"
REPORT_FILE="$BUILD_DIR/host-report.txt"

# ---------------------------------------------------------------------------
# Pinned upstream sources. Override any of these in the environment to try a
# newer commit; the defaults are the combination this project was written for.
# ---------------------------------------------------------------------------
REIMS_REPO="${REIMS_REPO:-https://github.com/steelbrain/reims-vgpu.git}"
REIMS_REV="${REIMS_REV:-45ebe64739849cf129b7c42d480b487c6b232ac2}"     # master, 2026-12-14
AMBROSIA_REPO="${AMBROSIA_REPO:-https://github.com/steelbrain/ambrosia.git}"
AMBROSIA_REV="${AMBROSIA_REV:-1b924d95f077b6e84f300f40fe1dbd1788772f69}" # tag v0.1.3

# reims-vgpu refuses to put a VM on its GPU on an older kernel (udmabuf bug
# fixed in Linux 7.2; see crates/reims-ctl/src/runtime.rs, MIN_LINUX).
# (Overridable only so the test suite can run on CI kernels; reims-ctl and the
# QEMU device enforce the same floor themselves.)
MIN_LINUX_MAJOR="${MIN_LINUX_MAJOR:-7}"
MIN_LINUX_MINOR="${MIN_LINUX_MINOR:-2}"

# Minimum host resources. The reference runs gave the guest 8 GiB and the host
# peaked at 12.9-13.5 GiB with page cache; TCG needs real cores to be usable.
# RAM is compared in whole GiB of MemTotal, which reads ~15 on a "16 GB" laptop
# (firmware and the iGPU keep part of it), so the thresholds are 11 and 15.
MIN_RAM_GIB=11
RECOMMENDED_RAM_GIB=15
MIN_THREADS=4
RECOMMENDED_THREADS=8
MIN_FREE_DISK_GIB=60
RECOMMENDED_FREE_DISK_GIB=120

# ---------------------------------------------------------------------------
# Environment that makes reims-ctl, reims-restore and install-ctl.sh keep their
# files in this project instead of the user's home directory.
# ---------------------------------------------------------------------------
export XDG_DATA_HOME="$DATA_DIR"
export XDG_CACHE_HOME="$BUILD_DIR/cache"
export REIMS_CTL_CONFIG_DIR="$DATA_DIR/config"
export CARGO_INSTALL_ROOT="$INSTALL_ROOT"
export PATH="$INSTALL_ROOT/bin:$HOME/.cargo/bin:$PATH"
REIMS_CTL="$INSTALL_ROOT/bin/reims-ctl"
REIMS_RESTORE="$INSTALL_ROOT/bin/reims-restore"

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
  C_BOLD=$'\033[1m' C_RED=$'\033[31m' C_YEL=$'\033[33m' C_GRN=$'\033[32m' C_CYA=$'\033[36m' C_OFF=$'\033[0m'
else
  C_BOLD='' C_RED='' C_YEL='' C_GRN='' C_CYA='' C_OFF=''
fi

log() { printf '%s==>%s %s\n' "$C_CYA" "$C_OFF" "$*"; }
ok() { printf '%s[ok]%s %s\n' "$C_GRN" "$C_OFF" "$*"; }
warn() { printf '%s[warning]%s %s\n' "$C_YEL" "$C_OFF" "$*" >&2; }
fail() { printf '%s[fail]%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; }
die() {
  printf '%s[error]%s %s\n' "$C_RED" "$C_OFF" "$*" >&2
  exit "${2:-1}"
}
headline() { printf '\n%s%s%s\n' "$C_BOLD" "$*" "$C_OFF"; }

have() { command -v "$1" > /dev/null 2>&1; }

# confirm QUESTION: yes when ASSUME_YES=1, no when there is no terminal to ask on.
confirm() {
  [[ ${ASSUME_YES:-0} == 1 ]] && return 0
  [[ -t 0 ]] || return 1
  local answer
  read -r -p "$* [y/N] " answer
  [[ $answer =~ ^[YySs] ]]
}

# run_logged NAME CMD...: run a command with its output in build/logs/NAME.log,
# showing the last lines when it fails.
run_logged() {
  local name=$1
  shift
  mkdir -p "$LOG_DIR"
  local logfile="$LOG_DIR/$name.log"
  log "$name (log: ${logfile#"$PROJECT_ROOT"/})"
  if ! "$@" > "$logfile" 2>&1; then
    tail -n 40 "$logfile" >&2 || true
    die "$name failed; full log: $logfile"
  fi
}

# ---------------------------------------------------------------------------
# Host facts
# ---------------------------------------------------------------------------
is_wsl() {
  [[ -n ${WSL_DISTRO_NAME:-} || -e /proc/sys/fs/binfmt_misc/WSLInterop ]] && return 0
  grep -qi microsoft /proc/version 2> /dev/null
}

host_threads() { nproc 2> /dev/null || getconf _NPROCESSORS_ONLN; }

host_ram_kib() { awk '/^MemTotal:/ {print $2}' /proc/meminfo; }

# MemTotal rounded to the nearest GiB.
host_ram_gib() { echo $((($(host_ram_kib) + 524288) / 1048576)); }

# kernel_at_least MAJOR MINOR
kernel_at_least() {
  local rel major minor
  rel=$(cat /proc/sys/kernel/osrelease 2> /dev/null || uname -r)
  major=${rel%%.*}
  minor=${rel#*.}
  minor=${minor%%[!0-9]*}
  [[ $major =~ ^[0-9]+$ && $minor =~ ^[0-9]+$ ]] || return 1
  ((major > $1 || (major == $1 && minor >= $2)))
}

free_disk_gib() { df -Pk "${1:-$PROJECT_ROOT}" | awk 'NR == 2 {printf "%d", $4 / 1048576}'; }

require_no_spaces() {
  [[ $PROJECT_ROOT != *" "* ]] ||
    die "the project path '$PROJECT_ROOT' contains a space; QEMU's build refuses it. Move the project to a path without spaces."
}

require_reims_tools() {
  [[ -x $REIMS_CTL && -x $REIMS_RESTORE ]] ||
    die "reims-ctl/reims-restore are not built yet: run ./2_build_emulator.sh first"
}
