#!/usr/bin/env bash
# Step 1 of 4: check that this host can run arm64 macOS 27 under QEMU TCG with
# reims-vgpu, and install the build dependencies.
#
# usage: ./1_check_and_install_deps.sh [--yes] [--check-only] [--allow-cpu-vulkan] [--allow-wsl]
#   --yes               install missing packages and rustup without asking
#   --check-only        install nothing; only report what is missing
#   --allow-cpu-vulkan  continue when Vulkan lists only a CPU renderer (llvmpipe):
#                       the guest will be far slower and this path is untested upstream
#   --allow-wsl         continue on WSL2 anyway (see the README: expected to fail)
#
# Hard requirements, enforced here so a build of several GiB is not wasted:
#   - Linux on x86-64, not WSL2
#   - Linux kernel 7.2 or later (reims-vgpu's QEMU device refuses older kernels)
#   - a Vulkan driver on a real GPU
#   - /dev/udmabuf readable and writable by this user
#   - a 12 GB machine or larger, >= 4 CPU threads, >= 60 GiB free disk
# The report is written to build/host-report.txt.
set -euo pipefail
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

ASSUME_YES=0 CHECK_ONLY=0 ALLOW_CPU_VULKAN=0 ALLOW_WSL=0
for arg in "$@"; do
  case $arg in
    --yes | -y) ASSUME_YES=1 ;;
    --check-only) CHECK_ONLY=1 ;;
    --allow-cpu-vulkan) ALLOW_CPU_VULKAN=1 ;;
    --allow-wsl) ALLOW_WSL=1 ;;
    -h | --help)
      sed -n '2,/^set -euo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'
      exit 0
      ;;
    *) die "unknown option: $arg (see --help)" 2 ;;
  esac
done

ERRORS=()
WARNINGS=()
REPORT=()
add_error() { ERRORS+=("$1"); fail "$1"; }
add_warning() { WARNINGS+=("$1"); warn "$1"; }
note() { REPORT+=("$1"); ok "$1"; }

# --- 1. Operating system and architecture -----------------------------------------
headline "1/8 Operating system"
OS=$(uname -s)
ARCH=$(uname -m)
if [[ $OS == Darwin ]]; then
  die "this is macOS. On an Apple silicon Mac, run macOS 27 natively in a VM (UTM, tart or reims-ctl on HVF); this project is for x86-64 Linux PCs."
fi
[[ $OS == Linux ]] || die "this needs Linux on x86-64; found $OS"
[[ $ARCH == x86_64 ]] || die "this needs an x86-64 CPU; found $ARCH (an arm64 Linux host should use reims-ctl with KVM instead)"
note "Linux on x86-64 ($(uname -r))"

if is_wsl; then
  msg="WSL2 detected. WSL2's kernel is older than 7.2, has no usable /dev/udmabuf, and exposes Vulkan only through Mesa's D3D12 layer, which reims-vgpu does not support. On Windows use reims-vgpu's native Windows installer instead (see README, section 'Windows')."
  if ((ALLOW_WSL)); then add_warning "$msg"; else die "$msg" 3; fi
fi
require_no_spaces

# --- 2. Distribution and packages -------------------------------------------------
headline "2/8 Build dependencies"
PM=''
if have apt-get; then PM=apt; elif have dnf; then PM=dnf; elif have pacman; then PM=pacman; fi

gpu_vendors() {
  local d cls
  for d in /sys/bus/pci/devices/*; do
    [[ -r $d/class ]] || continue
    cls=$(< "$d/class")
    [[ $cls == 0x03* ]] && cat "$d/vendor"
  done 2> /dev/null | sort -u
}
GPU_VENDORS=$(gpu_vendors || true)

# The lists mirror reims-vgpu's scripts/install-ctl.sh at the pinned commit, plus
# vulkan-tools, a Vulkan driver, lld, cpio, pciutils and kmod. install-ctl.sh
# (run by step 2) installs anything a newer upstream adds.
apt_pkgs=(build-essential git curl ca-certificates pkg-config python3 python3-venv ninja-build
  flex bison bzip2 cmake binutils clang lld cpio pciutils kmod libglib2.0-dev libpixman-1-dev
  libslirp-dev zlib1g-dev libfdt-dev libpipewire-0.3-dev libpulse-dev libasound2-dev
  libusb-1.0-0-dev libspice-server-dev libgnutls28-dev libvulkan1 libvulkan-dev vulkan-tools
  mesa-vulkan-drivers libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev
  libxfixes-dev libxss-dev libxtst-dev libxkbcommon-dev libwayland-dev libwayland-bin
  libdecor-0-dev libegl-dev libgl-dev libdrm-dev libgbm-dev libdbus-1-dev libudev-dev libgtk-3-dev)
dnf_pkgs=(gcc gcc-c++ make git curl ca-certificates pkgconf-pkg-config python3 ninja-build
  flex bison bzip2 cmake binutils clang lld cpio pciutils kmod glib2-devel pixman-devel
  libslirp-devel zlib-devel libfdt-devel pipewire-devel pulseaudio-libs-devel alsa-lib-devel
  libusb1-devel spice-server-devel gnutls-devel vulkan-loader vulkan-loader-devel vulkan-tools
  mesa-vulkan-drivers libX11-devel libXext-devel libXrandr-devel libXcursor-devel libXi-devel
  libXfixes-devel libXScrnSaver-devel libXtst-devel libxkbcommon-devel wayland-devel
  libdecor-devel libglvnd-devel libdrm-devel mesa-libgbm-devel dbus-devel systemd-devel gtk3-devel)
pacman_pkgs=(base-devel git curl python ninja pkgconf flex bison bzip2 cmake clang lld cpio
  pciutils kmod glib2 pixman libslirp zlib dtc pipewire libpulse alsa-lib libusb spice gnutls
  vulkan-icd-loader vulkan-headers vulkan-tools libx11 libxext libxrandr libxcursor libxi
  libxfixes libxss libxtst libxkbcommon wayland libdecor mesa libdrm dbus systemd-libs gtk3)
grep -q 0x1002 <<< "$GPU_VENDORS" && pacman_pkgs+=(vulkan-radeon)
grep -q 0x8086 <<< "$GPU_VENDORS" && pacman_pkgs+=(vulkan-intel)

missing=()
case $PM in
  apt)
    for p in "${apt_pkgs[@]}"; do
      dpkg-query -W -f='${Status}' "$p" 2> /dev/null | grep -q 'install ok installed' || missing+=("$p")
    done
    install_cmd=(sudo apt-get install -y)
    ;;
  dnf)
    for p in "${dnf_pkgs[@]}"; do rpm -q --whatprovides "$p" > /dev/null 2>&1 || missing+=("$p"); done
    install_cmd=(sudo dnf install -y)
    ;;
  pacman)
    for p in "${pacman_pkgs[@]}"; do pacman -Qq "$p" > /dev/null 2>&1 || missing+=("$p"); done
    install_cmd=(sudo pacman -S --needed --noconfirm)
    ;;
  *)
    add_error "no apt-get, dnf or pacman found. Install the equivalents of: ${apt_pkgs[*]}"
    ;;
esac

if [[ -n $PM ]]; then
  if ((${#missing[@]} == 0)); then
    note "all ${PM} packages present"
  elif ((CHECK_ONLY)); then
    add_error "missing packages: ${missing[*]}"
  elif confirm "Install ${#missing[@]} missing packages with $PM (${missing[*]})?"; then
    [[ $PM == apt ]] && sudo apt-get update
    "${install_cmd[@]}" "${missing[@]}" || add_error "package installation failed"
    note "installed: ${missing[*]}"
  else
    add_error "missing packages (not installed): ${missing[*]}"
  fi
fi

# --- 3. Rust (rustup) --------------------------------------------------------------
headline "3/8 Rust toolchain manager"
# shellcheck disable=SC1091
[[ -f $HOME/.cargo/env ]] && . "$HOME/.cargo/env"
if have rustup; then
  note "rustup $(rustup --version 2> /dev/null | awk '{print $2}') (the exact toolchains come from each project's rust-toolchain.toml)"
elif ((CHECK_ONLY)); then
  add_error "rustup is missing (https://rustup.rs)"
elif confirm "Install rustup from https://rustup.rs (no default toolchain)?"; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs |
    sh -s -- -y --default-toolchain none --profile minimal
  # shellcheck disable=SC1091
  . "$HOME/.cargo/env"
  note "rustup installed"
else
  add_error "rustup is missing (https://rustup.rs)"
fi

# --- 4. Kernel ------------------------------------------------------------------------
headline "4/8 Linux kernel"
if kernel_at_least "$MIN_LINUX_MAJOR" "$MIN_LINUX_MINOR"; then
  note "kernel $(uname -r) >= $MIN_LINUX_MAJOR.$MIN_LINUX_MINOR"
else
  add_error "kernel $(uname -r) is older than $MIN_LINUX_MAJOR.$MIN_LINUX_MINOR. reims-vgpu refuses to start a VM on its GPU below $MIN_LINUX_MAJOR.$MIN_LINUX_MINOR (malformed udmabuf over huge pages; AMD GPUs get the wrong guest pages). Install a newer kernel (Fedora, Arch/CachyOS, or a mainline kernel on Ubuntu/Debian) and reboot."
fi

# --- 5. GPU and Vulkan ----------------------------------------------------------------
headline "5/8 GPU and Vulkan"
if [[ -z $GPU_VENDORS ]]; then
  add_error "no PCI display controller found"
else
  names=()
  for v in $GPU_VENDORS; do
    case $v in
      0x1002) names+=("AMD") ;; 0x8086) names+=("Intel") ;; 0x10de) names+=("NVIDIA") ;; *) names+=("$v") ;;
    esac
  done
  note "GPU vendors: ${names[*]}"
  if grep -q 0x10de <<< "$GPU_VENDORS"; then
    add_warning "NVIDIA: use the proprietary driver (its Vulkan ICD). reims-ctl doctor will suggest a vm.max_map_count value that avoids extra copies."
  fi
fi

VK_SUMMARY=''
if have vulkaninfo; then
  VK_SUMMARY=$(vulkaninfo --summary 2> /dev/null || true)
fi
if [[ -z $VK_SUMMARY ]]; then
  add_error "vulkaninfo lists nothing: install your GPU's Vulkan driver (mesa-vulkan-drivers, vulkan-radeon, vulkan-intel or NVIDIA's driver)"
else
  mapfile -t vk_names < <(sed -n 's/^[[:space:]]*deviceName[[:space:]]*=[[:space:]]*//p' <<< "$VK_SUMMARY")
  mapfile -t vk_types < <(sed -n 's/^[[:space:]]*deviceType[[:space:]]*=[[:space:]]*//p' <<< "$VK_SUMMARY")
  hw=0
  for i in "${!vk_names[@]}"; do
    t=${vk_types[$i]:-unknown}
    printf '    Vulkan device %d: %s (%s)\n' "$i" "${vk_names[$i]}" "${t#PHYSICAL_DEVICE_TYPE_}"
    if [[ $t != *CPU* ]] && ! grep -qiE 'llvmpipe|lavapipe|swiftshader' <<< "${vk_names[$i]}"; then
      hw=1
    fi
  done
  if ((hw)); then
    note "Vulkan has a hardware GPU device"
  elif ((ALLOW_CPU_VULKAN)); then
    add_warning "Vulkan lists only CPU renderers; continuing because of --allow-cpu-vulkan (expect a nearly unusable desktop)"
  else
    add_error "Vulkan lists only CPU renderers (llvmpipe/lavapipe). reims-vgpu needs a real GPU driver. Override with --allow-cpu-vulkan at your own risk."
  fi
fi

# --- 6. /dev/udmabuf ------------------------------------------------------------------
headline "6/8 /dev/udmabuf"
if [[ ! -e /dev/udmabuf ]]; then
  if ((!CHECK_ONLY)) && confirm "Load the udmabuf kernel module now and at every boot?"; then
    if sudo modprobe udmabuf; then
      echo udmabuf | sudo tee /etc/modules-load.d/udmabuf.conf > /dev/null || true
    fi
  fi
fi
if [[ ! -e /dev/udmabuf ]]; then
  add_error "/dev/udmabuf does not exist (sudo modprobe udmabuf; your kernel needs CONFIG_UDMABUF)"
elif [[ -r /dev/udmabuf && -w /dev/udmabuf ]]; then
  note "/dev/udmabuf is usable by $(id -un)"
else
  group=$(stat -c %G /dev/udmabuf)
  if [[ $group == root ]] && ((!CHECK_ONLY)) &&
    confirm "Give /dev/udmabuf to the kvm group with a udev rule and add $(id -un) to kvm?"; then
    getent group kvm > /dev/null || sudo groupadd --system kvm
    printf 'KERNEL=="udmabuf", GROUP="kvm", MODE="0660"\n' | sudo tee /etc/udev/rules.d/70-udmabuf.rules > /dev/null
    if sudo udevadm control --reload-rules; then
      sudo udevadm trigger --name-match=udmabuf || true
    fi
    group=kvm
  fi
  if ((!CHECK_ONLY)) && [[ $group != root ]] && confirm "Add $(id -un) to the '$group' group?"; then
    sudo usermod -aG "$group" "$(id -un)"
    add_error "added $(id -un) to '$group': log out and back in, then run this script again"
  else
    add_error "$(id -un) cannot open /dev/udmabuf (owned by group '$group'): sudo usermod -aG $group $(id -un), then log in again"
  fi
fi

# --- 7. CPU, RAM, disk ----------------------------------------------------------------
headline "7/8 CPU, memory and disk"
threads=$(host_threads)
ram_gib=$(host_ram_gib)
disk_gib=$(free_disk_gib "$PROJECT_ROOT")
cpu_model=$(awk -F': ' '/^model name/ {print $2; exit}' /proc/cpuinfo)
note "CPU: ${cpu_model:-unknown}, $threads threads"
((threads >= MIN_THREADS)) || add_error "$threads CPU threads; at least $MIN_THREADS are needed (TCG emulates every guest instruction)"
((threads >= RECOMMENDED_THREADS)) || add_warning "fewer than $RECOMMENDED_THREADS threads: the guest will be very slow"
note "RAM: $ram_gib GiB"
((ram_gib >= MIN_RAM_GIB)) || add_error "$ram_gib GiB of RAM; at least $MIN_RAM_GIB GiB are needed (guest 8 GiB + host)"
((ram_gib >= RECOMMENDED_RAM_GIB)) || add_warning "less than $RECOMMENDED_RAM_GIB GiB of RAM: close other programs while the VM runs"
note "free disk in $PROJECT_ROOT: $disk_gib GiB"
((disk_gib >= MIN_FREE_DISK_GIB)) || add_error "$disk_gib GiB free; at least $MIN_FREE_DISK_GIB GiB are needed (build ~10 GiB, IPSW ~20 GiB, VM disk)"
((disk_gib >= RECOMMENDED_FREE_DISK_GIB)) || add_warning "less than $RECOMMENDED_FREE_DISK_GIB GiB free: an 80 GiB VM disk can fill it as the guest grows"

# --- 8. Tools the later steps call ---------------------------------------------------
headline "8/8 Tools"
for t in git make cmake ninja clang pkg-config python3 curl cpio; do
  have "$t" || add_error "missing command: $t"
done
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' ||
  add_error "Python 3.8 or later is needed"
if ((${#ERRORS[@]} == 0)); then note "build tools present"; fi

# --- Report ------------------------------------------------------------------------
mkdir -p "$BUILD_DIR"
{
  echo "host report, $(date -u +%FT%TZ)"
  echo "kernel: $(uname -r)  arch: $ARCH  wsl: $(is_wsl && echo yes || echo no)"
  echo "cpu: ${cpu_model:-unknown} ($threads threads)  ram: ${ram_gib} GiB  free disk: ${disk_gib} GiB"
  echo "gpu vendors: ${GPU_VENDORS//$'\n'/ }"
  if ((${#REPORT[@]})); then printf 'ok: %s\n' "${REPORT[@]}"; fi
  if ((${#WARNINGS[@]})); then printf 'warning: %s\n' "${WARNINGS[@]}"; fi
  if ((${#ERRORS[@]})); then printf 'error: %s\n' "${ERRORS[@]}"; fi
} > "$REPORT_FILE"

headline "Summary"
if ((${#ERRORS[@]})); then
  fail "${#ERRORS[@]} problem(s) must be fixed before step 2 (report: ${REPORT_FILE#"$PROJECT_ROOT"/}):"
  printf '  - %s\n' "${ERRORS[@]}" >&2
  exit 1
fi
if ((${#WARNINGS[@]})); then warn "${#WARNINGS[@]} warning(s); see ${REPORT_FILE#"$PROJECT_ROOT"/}"; fi
ok "this host meets the requirements. Next: ./2_build_emulator.sh"
