#!/usr/bin/env bash
# Step 2 of 4: clone and build the emulator stack at pinned commits.
#
# usage: ./2_build_emulator.sh [--yes] [--jobs N] [--skip-ambrosia-source]
#   --yes                   let reims-vgpu's installer install missing packages without asking
#   --jobs N                parallel compile jobs (default: nproc)
#   --skip-ambrosia-source  do not rebuild Ambrosia from source; download the official
#                           release instead (verified by SHA-256 either way)
#
# What it builds, all inside this project (nothing in ~/.local):
#   1. Clones reims-vgpu at REIMS_REV (build/src/reims-vgpu).
#   2. Ambrosia (the arm64 boot firmware that replaces AVPBooter/iBoot) at AMBROSIA_REV,
#      from source, checked byte-identical to the release reims-ctl pins, and put where
#      reims-ctl keeps it (data/reims-ctl/ambrosia). If the source build fails or differs,
#      the official release zip is downloaded with curl and checked by SHA-256 instead.
#   3. reims-vgpu's own installer, scripts/install-ctl.sh, which builds:
#        - the reims-vgpu graphics library on Vulkan (+ metal2vulkan, fetched by cargo)
#        - QEMU from steelbrain/qemu-reims-vgpu (vendor/qemu) with TCG, the vmapple
#          machine and the reims-graphics-pci device -> data/reims-ctl/qemu/current/bin
#        - reims-ctl and reims-restore -> build/install/bin
#   4. Verifies the products and writes build/build-info.txt.
#
# Run it again after a failure: finished parts are reused.
#
# Disk: ~10 GiB in build/ and data/, plus ~3 GiB of Rust toolchains in ~/.rustup.
# Time: 20-90 minutes depending on the CPU.
set -euo pipefail
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

ASSUME_YES=0 JOBS=$(host_threads) BUILD_AMBROSIA=1
while (($#)); do
  case $1 in
    --yes | -y) ASSUME_YES=1 ;;
    --jobs | -j)
      [[ ${2:-} =~ ^[1-9][0-9]*$ ]] || die "--jobs needs a positive number" 2
      JOBS=$2
      shift
      ;;
    --skip-ambrosia-source) BUILD_AMBROSIA=0 ;;
    -h | --help)
      sed -n '2,/^set -euo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'
      exit 0
      ;;
    *) die "unknown option: $1 (see --help)" 2 ;;
  esac
  shift
done

[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || die "run this on an x86-64 Linux host"
require_no_spaces
# shellcheck disable=SC1091
[[ -f $HOME/.cargo/env ]] && . "$HOME/.cargo/env"
for t in git make cmake ninja clang cargo rustup pkg-config python3 curl sha256sum; do
  have "$t" || die "missing $t: run ./1_check_and_install_deps.sh first"
done
if [[ ! -f $REPORT_FILE ]]; then
  warn "no host report: ./1_check_and_install_deps.sh was not run. Building anyway."
elif grep -q '^error:' "$REPORT_FILE"; then
  warn "the host report lists problems that will stop the VM from starting (see ${REPORT_FILE#"$PROJECT_ROOT"/}). Building anyway."
fi

mkdir -p "$SRC_DIR" "$LOG_DIR" "$INSTALL_ROOT/bin" "$DATA_DIR"
export MAKEFLAGS="-j$JOBS" CARGO_BUILD_JOBS="$JOBS" CMAKE_BUILD_PARALLEL_LEVEL="$JOBS"
export CARGO_TARGET_DIR="$BUILD_DIR/target"

# clone_at URL DIR REV: DIR holds URL at commit REV; a checkout with local changes is refused.
clone_at() {
  local url=$1 dir=$2 rev=$3
  if [[ ! -d $dir/.git ]]; then
    log "cloning $url"
    git clone -q --filter=blob:none "$url" "$dir"
  fi
  git -C "$dir" cat-file -e "$rev^{commit}" 2> /dev/null || git -C "$dir" fetch -q origin "$rev" ||
    git -C "$dir" fetch -q origin
  # cargo rewrites Cargo.lock during a build; put it back before checking for local edits.
  git -C "$dir" checkout -q -- Cargo.lock 2> /dev/null || true
  [[ -z $(git -C "$dir" status --porcelain --untracked-files=no) ]] ||
    die "$dir has local changes; commit or discard them (or delete the directory) and run again"
  git -C "$dir" checkout -q --detach "$rev"
  [[ $(git -C "$dir" rev-parse HEAD) == "$rev" ]] || die "$dir is not at $rev"
  ok "$(basename "$dir") at ${rev:0:12}"
}

START=$(date +%s)
REIMS_SRC="$SRC_DIR/reims-vgpu"
AMBROSIA_SRC="$SRC_DIR/ambrosia"

# --- 1. Sources ---------------------------------------------------------------------------
headline "1/4 Sources at pinned commits"
clone_at "$REIMS_REPO" "$REIMS_SRC" "$REIMS_REV"
AMBROSIA_RS="$REIMS_SRC/crates/reims-ctl/src/ambrosia.rs"
AMB_VERSION=$(sed -n 's/^pub const VERSION: &str = "\(.*\)";/\1/p' "$AMBROSIA_RS")
AMB_SHA=$(sed -n 's/^pub const IMAGE_SHA256: &str = "\([0-9a-f]*\)";/\1/p' "$AMBROSIA_RS")
AMB_ZIP_SHA=$(sed -n 's/^pub const ZIP_SHA256: &str = "\([0-9a-f]*\)";/\1/p' "$AMBROSIA_RS")
[[ -n $AMB_VERSION && -n $AMB_SHA && -n $AMB_ZIP_SHA ]] ||
  die "could not read Ambrosia's pinned release from $AMBROSIA_RS"
AMB_DEST="$DATA_DIR/reims-ctl/ambrosia/ambrosia-$AMB_VERSION.bin"

# --- 2. Ambrosia, put in place before the installer --------------------------------------
# reims-ctl's install downloads Ambrosia with its own TLS roots, which fails behind proxies
# that re-sign HTTPS (corporate networks, sandboxes). It skips the download when the image
# with the pinned SHA-256 is already in place, so it is put there first.
headline "2/4 Ambrosia boot firmware"
amb_in_place() {
  [[ -f $AMB_DEST && $(sha256sum < "$AMB_DEST" | cut -d' ' -f1) == "$AMB_SHA" ]]
}
amb_install() { # amb_install FILE: FILE has the pinned SHA-256; put it in place atomically
  mkdir -p "$(dirname "$AMB_DEST")"
  cp "$1" "$AMB_DEST.tmp"
  mv -f "$AMB_DEST.tmp" "$AMB_DEST"
}
AMB_STATUS=
if amb_in_place; then
  AMB_STATUS="release $AMB_VERSION already in place ($AMB_SHA)"
  ok "Ambrosia $AMB_VERSION is already in place"
fi
if [[ -z $AMB_STATUS ]] && ((BUILD_AMBROSIA)); then
  clone_at "$AMBROSIA_REPO" "$AMBROSIA_SRC" "$AMBROSIA_REV"
  built="$AMBROSIA_SRC/target/ambrosia.bin"
  # Its Makefile reads the ELF from its own target/, so the shared CARGO_TARGET_DIR is not used.
  if (export CARGO_TARGET_DIR="$AMBROSIA_SRC/target" && run_logged ambrosia-image make -C "$AMBROSIA_SRC" image) &&
    [[ -f $built ]]; then
    got=$(sha256sum < "$built" | cut -d' ' -f1)
    if [[ $got == "$AMB_SHA" ]]; then
      amb_install "$built"
      AMB_STATUS="built from source, byte-identical to release $AMB_VERSION ($got)"
      ok "Ambrosia $AMB_VERSION rebuilt from source is byte-identical to the pinned release"
    else
      warn "Ambrosia built from source differs from release $AMB_VERSION ($got, not $AMB_SHA); using the release"
    fi
  else
    warn "Ambrosia's source build failed (see $LOG_DIR/ambrosia-image.log); using the release"
  fi
fi
if [[ -z $AMB_STATUS ]]; then
  url="https://github.com/steelbrain/ambrosia/releases/download/v$AMB_VERSION/ambrosia-$AMB_VERSION.zip"
  zip="$BUILD_DIR/cache/ambrosia-$AMB_VERSION.zip"
  mkdir -p "$BUILD_DIR/cache"
  log "downloading $url"
  if curl -fsSL --retry 3 -o "$zip.part" "$url" &&
    [[ $(sha256sum < "$zip.part" | cut -d' ' -f1) == "$AMB_ZIP_SHA" ]]; then
    mv -f "$zip.part" "$zip"
    if python3 -I - "$zip" "ambrosia-$AMB_VERSION/ambrosia.bin" "$zip.bin" << 'PY' &&
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z, open(sys.argv[3], "wb") as out:
    out.write(z.read(sys.argv[2]))
PY
      [[ $(sha256sum < "$zip.bin" | cut -d' ' -f1) == "$AMB_SHA" ]]; then
      amb_install "$zip.bin"
      AMB_STATUS="official release $AMB_VERSION, SHA-256 checked ($AMB_SHA)"
      ok "Ambrosia $AMB_VERSION downloaded and checked"
    fi
    rm -f "$zip.bin"
  else
    rm -f "$zip.part"
  fi
fi
if [[ -z $AMB_STATUS ]]; then
  warn "Ambrosia is not in place yet; reims-ctl's installer will try to download it itself"
fi

# --- 3. reims-vgpu: library, QEMU (vmapple + TCG + reims-graphics-pci), reims-ctl, reims-restore
headline "3/4 reims-vgpu, QEMU, reims-ctl and reims-restore"
install_args=()
((ASSUME_YES)) && install_args+=(--yes)
LOGFILE="$LOG_DIR/reims-install-ctl.log"
log "running reims-vgpu's scripts/install-ctl.sh with $JOBS jobs (log: ${LOGFILE#"$PROJECT_ROOT"/})"
# Host checks (udmabuf, kernel, groups) were step 1's job; the installer's own copies would
# ask for sudo changes a second time.
if ! REIMS_INSTALL_SKIP_HOST_CHECKS=1 "$REIMS_SRC/scripts/install-ctl.sh" "${install_args[@]}" 2>&1 |
  tee "$LOGFILE"; then
  die "reims-vgpu's installer failed; see $LOGFILE"
fi
git -C "$REIMS_SRC" checkout -q -- Cargo.lock 2> /dev/null || true

QEMU_BIN="$DATA_DIR/reims-ctl/qemu/current/bin/qemu-system-aarch64"
[[ -x $QEMU_BIN ]] || die "the installer left no $QEMU_BIN"
[[ -x $REIMS_CTL ]] || die "the installer left no $REIMS_CTL"
[[ -x $REIMS_RESTORE ]] || die "the installer left no $REIMS_RESTORE"
amb_in_place || die "Ambrosia $AMB_VERSION is not at $AMB_DEST; the VM cannot boot without it"
[[ -n $AMB_STATUS ]] || AMB_STATUS="downloaded by reims-ctl's installer ($AMB_SHA)"

# --- 4. Verify the products ------------------------------------------------------------
headline "4/4 Verification"
# Captured first: `qemu | grep -q` under pipefail fails when grep exits early.
machines=$("$QEMU_BIN" -machine help)
accels=$("$QEMU_BIN" -accel help)
devices=$("$QEMU_BIN" -device help)
grep -q '^vmapple ' <<< "$machines" || die "$QEMU_BIN has no vmapple machine"
grep -qx tcg <<< "$accels" || die "$QEMU_BIN was built without TCG"
grep -q '"reims-graphics-pci"' <<< "$devices" || die "$QEMU_BIN has no reims-graphics-pci device"
ok "$("$QEMU_BIN" --version | head -1): vmapple, TCG and reims-graphics-pci present"
ok "$("$REIMS_CTL" --version 2> /dev/null | head -1)"
ok "$("$REIMS_RESTORE" --version 2> /dev/null | head -1)"

{
  echo "build finished $(date -u +%FT%TZ) in $(($(date +%s) - START)) s with $JOBS jobs"
  echo "reims-vgpu: $REIMS_REPO @ $REIMS_REV"
  echo "vendor/qemu: $(git -C "$REIMS_SRC/vendor/qemu" rev-parse HEAD 2> /dev/null || echo unknown)"
  echo "ambrosia: $AMB_STATUS"
  echo "qemu-system-aarch64: $QEMU_BIN $(sha256sum < "$QEMU_BIN" | cut -c1-16)"
  echo "reims-ctl: $REIMS_CTL $(sha256sum < "$REIMS_CTL" | cut -c1-16)"
  echo "reims-restore: $REIMS_RESTORE $(sha256sum < "$REIMS_RESTORE" | cut -c1-16)"
} > "$BUILD_DIR/build-info.txt"
cat "$BUILD_DIR/build-info.txt"

log "reims-ctl doctor (host check; problems here stop the VM, not the build):"
"$REIMS_CTL" doctor 2>&1 | tee "$LOG_DIR/reims-ctl-doctor.log" || true
ok "build complete. Next: ./3_prepare_macos.py"
