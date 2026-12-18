## MacOS 27 Golden Gate - QEMU Emulator Open-Source
Hey there! As you known, the brand new macOS 27 has been launched on WWDC 26. But, as all us developers know; it isn't avaible for intel 

<p align="center">
  <img width="200" alt="Finder Icon" src="https://github.com/user-attachments/assets/54caf08d-985c-4931-9fb6-38acfd9d301e" />
</p>

laptops. That is sad for us (developers); that just want to develop to Xcode and Apple ecosystem, but guess that finally I reached the goal to make it, somehow, kinda WORKS. This is what we do, right? We make things better. So enjoy and don't forget to read the documentation or your pc will be destroyed. Seriously.


<!-- LANGS:START -->
<p align="center">
  <a href="README.md"><img alt="English" src="https://img.shields.io/badge/English-2ea44f?style=for-the-badge"></a>
  <a href="docs/README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-555555?style=for-the-badge"></a>
  <a href="docs/README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-555555?style=for-the-badge"></a>
  <a href="docs/README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-555555?style=for-the-badge"></a>
  <a href="docs/README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-555555?style=for-the-badge"></a>
  <a href="docs/README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-555555?style=for-the-badge"></a>
  <a href="docs/README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-555555?style=for-the-badge"></a>
  <a href="docs/README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-555555?style=for-the-badge"></a>
  <a href="docs/README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-555555?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

So, basically, this repository is composed by 4 (four) scripts that take an x86-64 Linux PC from zero to a running **macOS 27 Golden Gate**
virtual machine. QEMU emulates the Apple silicon CPU in software (TCG) on the `vmapple`
machine. **Ambrosia** is the boot firmware, and **reims-vgpu** draws the screen with your
GPU through Vulkan.

> [!IMPORTANT]
> This is research-grade emulation, not a product. Every arm64 instruction is translated
> in software, so the guest is slow. Read [Will it work on my PC?](#will-it-work-on-my-pc)
> before you build anything. Step 1 checks all of it for you and stops with the exact fix.

## Quick start

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## Will it work on my PC?

These are hard limits of the emulator stack, not of these scripts. Step 1 checks every row.

| Requirement | Why |
|---|---|
| x86-64 **Linux**, native, not WSL2 | WSL2 has an older kernel, no usable `/dev/udmabuf` and only Mesa's D3D12 Vulkan layer |
| **Linux kernel 7.2 or later** | Before 7.2 the kernel builds a broken udmabuf over huge pages, and reims-vgpu refuses to start. Fedora and Arch/CachyOS ship 7.2+. Ubuntu and Debian need a mainline kernel |
| A **GPU with a Vulkan driver** (AMD RADV, Intel ANV, NVIDIA proprietary) | The guest's display device renders on the host GPU. reims-vgpu falls back to a CPU renderer (llvmpipe) only when there is no GPU, and then your CPU both emulates the guest and draws its screen, so step 1 stops there unless you pass `--allow-cpu-vulkan` |
| `/dev/udmabuf` readable and writable by you | Guest memory reaches the GPU through it. Step 1 offers the module, udev rule and group |
| 12 GB RAM minimum, 16 GB+ recommended | The guest gets 8 GiB in upstream's tests. Their host peaked at 13.5 GiB |
| 4 CPU threads minimum, 8+ recommended | TCG translates every guest instruction |
| 60 GiB free minimum, 120 GiB recommended | Build ~10 GiB, IPSW ~20 GiB, sparse VM disk up to its size |
| A macOS 27 IPSW (`UniversalMac_27.x_<build>_Restore.ipsw`) | Downloaded from Apple by you, or by step 3 with `--ipsw latest` |

### What has actually been verified

| Claim | Source |
|---|---|
| macOS 27.0.1 (26A434) and 27.2.1 (26B131) booted to the desktop under TCG on x86-64 Linux (Ryzen 7 8745H, Radeon 780M, 4 vCPUs, 8 GiB) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86), 2026-11-11, using a disk installed on a Mac |
| Restoring from an IPSW and booting under TCG on x86-64 Linux: macOS 14, 15 and 26 | [reims-vgpu README](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1 restored from an IPSW and booted under TCG | One contributor's report, on Windows 11 (i7-12700H, RTX 3060) |
| These scripts | Unit and integration tests in CI, plus a full build on Ubuntu 24.04. **No boot was run by this project**: the build host has no GPU |

## How it works

```
 macOS 27 IPSW ──► reims-restore ──► disk.img + aux.img + ECID + config.cpio      (step 3)
                                              │
 qemu-system-aarch64 (fork with reims-vgpu) ◄─┘                                    (step 4)
   ├─ -M vmapple            Apple's virtual Mac machine model
   ├─ -accel tcg,thread=multi   arm64 emulated on your x86-64 CPU, one thread per vCPU
   ├─ -bios ambrosia.bin    replaces Apple's AVPBooter and iBoot, loads the restored kernel
   ├─ reims-graphics-pci    paravirtual GPU, rendered with Vulkan on your GPU via udmabuf
   └─ virtio-net (NAT)      Internet for the guest; SSH forwarded to 127.0.0.1:10090
```

All upstream code is cloned at **pinned commits** (see `lib/common.sh`). Nothing is patched.
Ambrosia is rebuilt from source and checked byte-for-byte against the release reims-ctl pins.
Everything stays in this folder: `build/` (safe to delete) and `data/` (your VMs).

## The four steps

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
Detects WSL2 and your distribution (apt, dnf or pacman). Installs the build packages,
rustup and a Vulkan driver. Checks the kernel, the GPU, Vulkan, `/dev/udmabuf`, RAM, CPU
and disk. Writes `build/host-report.txt` and exits non-zero while anything blocks the VM.

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
First it builds Ambrosia from source and checks that it is byte-identical to the release
reims-ctl pins. If that fails, it downloads the release and checks its SHA-256 instead.
Then it clones reims-vgpu and runs its own installer, `install-ctl.sh`, inside this
project. That builds the Vulkan graphics library, QEMU (`vmapple` + TCG +
`reims-graphics-pci`), `reims-ctl` and `reims-restore`. Last, it checks that QEMU has every
feature the VM needs. Logs are in `build/logs/`. If it stops, run it again: finished parts
are reused.

**3. `./3_prepare_macos.py [--ipsw PATH|latest] [--name macos27] [--disk-gib 80]`**
Checks that the IPSW is a complete ZIP64 archive, a UniversalMac image that lists
`VirtualMac2,1`, and macOS 27. `reims-restore inspect` then checks it too. Finally it runs
`reims-ctl create --ipsw`, which decrypts and writes the system to a new sparse disk.
No kernelcache or device tree is extracted by hand: Ambrosia boots the restored system.

**4. `./4_launch_vm.sh [NAME] [--percent 60] [--headless] [--dry-run]`**
Gives the guest 60% of your CPU threads (2 to 8) and 60% of your RAM, always leaving 4 GiB
to the host. It also configures the NAT network, the SSH port and the GPU. On the very first
start it runs macOS's first boot headless, detects the reset, and runs
`reims-restore finish-eacs` (up to 3 tries). Then it opens the macOS window, which starts
at Setup Assistant. `--dry-run` prints the exact QEMU command and changes nothing.

## Performance

TCG is a translator, not a hypervisor. On upstream's 8-core Ryzen host, SSH answered about
2 minutes after QEMU started, and a Metal demo ran at 24-57 fps. Expect a laptop with 4
cores to be clearly slower. It is good for testing, development and curiosity, not for
daily work. Audio is not available under TCG yet: reims-ctl only adds the virtio sound
device under KVM.

## Windows

WSL2 cannot run this (see the table above). On Windows, use reims-vgpu's native Windows
installer instead, which builds the same stack with MSYS2. Upstream documents it as this
PowerShell command:
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`.
Then create the VM with `reims-ctl create mac --ipsw <path to IPSW>`. Upstream calls Windows support newer than
Linux's, and the only report of macOS 27 there so far comes from one contributor.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Step 1: `kernel ... is older than 7.2` | Install a 7.2+ kernel (Fedora/Arch ship one; on Ubuntu use a mainline kernel), reboot |
| Step 1: `Vulkan lists only CPU renderers` | Install your GPU's Vulkan driver (`mesa-vulkan-drivers`, `vulkan-radeon`, `vulkan-intel`, NVIDIA driver) |
| Step 1: `cannot open /dev/udmabuf` | Accept the udev rule and group offered, then log out and back in |
| Step 2 fails | Read the last lines of `build/logs/reims-install-ctl.log`; rerun, as finished parts are reused |
| First boot times out | Use `./4_launch_vm.sh --first-boot-timeout 240` on slow CPUs, and check `build/install/bin/reims-ctl logs macos27 --serial` |
| `reims-ctl doctor` shows `FAIL /dev/kvm` | Expected before step 3: with no VM yet, doctor checks for an x86-64 VM, which needs KVM. The arm64 macOS VM runs on TCG and does not use `/dev/kvm` |
| Anything else | `build/install/bin/reims-ctl doctor` checks the host and the install |

## Legal

This project ships **no Apple software**. You download macOS from Apple yourself. Apple's
macOS license only allows macOS to be virtualized on Apple-branded hardware, so running it
on a PC is your own decision and your own responsibility. Not affiliated with Apple Inc.
Never commit or share IPSWs, disk images, `aux.img` or ECIDs: the `.gitignore` blocks them.

## Credits

[reims-vgpu](https://github.com/steelbrain/reims-vgpu),
[Ambrosia](https://github.com/steelbrain/ambrosia),
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu) and the
[reference experiment](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86)
by steelbrain and contributors, and [QEMU](https://www.qemu.org/).
