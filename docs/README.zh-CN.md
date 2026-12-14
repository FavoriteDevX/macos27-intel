<!-- LANGS:START -->
<p align="center">
  <a href="../README.md"><img alt="English" src="https://img.shields.io/badge/English-555555?style=for-the-badge"></a>
  <a href="README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-555555?style=for-the-badge"></a>
  <a href="README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-555555?style=for-the-badge"></a>
  <a href="README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-555555?style=for-the-badge"></a>
  <a href="README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-555555?style=for-the-badge"></a>
  <a href="README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-555555?style=for-the-badge"></a>
  <a href="README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-555555?style=for-the-badge"></a>
  <a href="README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-555555?style=for-the-badge"></a>
  <a href="README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-2ea44f?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

## MacOS 27 Golden Gate - QEMU Emulator Open-Source

> 本文是[英文 README](../README.md) 的翻译，以英文版为准。

四个脚本，把一台 x86-64 Linux 电脑从零带到运行 **macOS 27 Golden Gate** 虚拟机的状态。
QEMU 在 `vmapple` 机型上用软件 (TCG) 模拟 Apple silicon CPU。**Ambrosia** 是启动固件，
**reims-vgpu** 通过 Vulkan 用你的显卡绘制画面。

> [!IMPORTANT]
> 这是研究级的模拟，不是成品。每条 arm64 指令都由软件翻译，所以客户机很慢。在编译任何东西
> 之前，请先阅读“我的电脑能运行吗？”一节。第 1 步会检查所有条件，并在出问题时给出准确的
> 解决办法后停止。

## 快速开始

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## 我的电脑能运行吗？

以下是模拟方案本身的硬性要求，不是这些脚本的限制。第 1 步会逐条检查。

| 要求 | 原因 |
|---|---|
| 原生 x86-64 **Linux**，不支持 WSL2 | WSL2 内核较旧，没有可用的 `/dev/udmabuf`，并且只有 Mesa 的 D3D12 Vulkan 层 |
| **Linux 内核 7.2 或更新** | 7.2 之前的内核会在大页上生成有缺陷的 udmabuf，reims-vgpu 会拒绝启动。Fedora 和 Arch/CachyOS 已提供 7.2 以上版本；Ubuntu 和 Debian 需要 mainline 内核 |
| **带 Vulkan 驱动的显卡** (AMD RADV、Intel ANV、NVIDIA 专有驱动) | 客户机的图形设备在主机显卡上渲染。只有在没有显卡时，reims-vgpu 才会退回到 CPU 渲染器 (llvmpipe)，此时 CPU 既要模拟客户机又要绘制画面，所以除非加上 `--allow-cpu-vulkan`，第 1 步会在这里停止 |
| 当前用户可读写的 `/dev/udmabuf` | 客户机内存通过它传给显卡。第 1 步会提供模块、udev 规则和用户组的设置 |
| 内存至少 12 GB，建议 16 GB 以上 | 在原项目的测试中，客户机分配 8 GiB，主机峰值达到 13.5 GiB |
| CPU 线程至少 4 个，建议 8 个以上 | TCG 会逐条翻译客户机指令 |
| 可用空间至少 60 GiB，建议 120 GiB | 编译约 10 GiB，IPSW 约 20 GiB，虚拟机稀疏磁盘会增长到设定大小 |
| macOS 27 的 IPSW (`UniversalMac_27.x_<build>_Restore.ipsw`) | 自己从 Apple 下载，或在第 3 步使用 `--ipsw latest` |

### 实际验证过的内容

| 说法 | 来源 |
|---|---|
| macOS 27.0.1 (26A434) 和 27.2.1 (26B131) 在 x86-64 Linux 的 TCG 下进入桌面 (Ryzen 7 8745H、Radeon 780M、4 个 vCPU、8 GiB) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86)，2026-11-11，使用在 Mac 上安装好的磁盘 |
| 在 x86-64 Linux 的 TCG 下从 IPSW 恢复并启动：macOS 14、15 和 26 | [reims-vgpu 的 README](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1 从 IPSW 恢复并在 TCG 下启动 | 仅一位贡献者的报告，Windows 11 (i7-12700H、RTX 3060) |
| 这些脚本 | CI 中的单元测试和集成测试，以及在 Ubuntu 24.04 上的完整编译。**本项目没有实际运行过启动**：编译用的机器没有显卡 |

## 工作原理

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

所有第三方代码都按**固定的提交**克隆 (见 `lib/common.sh`)，不做任何修改。Ambrosia 会从
源码重新编译，并与 reims-ctl 固定的发布版本逐字节比对。所有内容都留在本文件夹中：`build/`
(可删除) 和 `data/` (你的虚拟机)。

## 四个步骤

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
检测 WSL2 和你的发行版 (apt、dnf 或 pacman)。安装编译所需的软件包、rustup 和 Vulkan 驱动。
检查内核、显卡、Vulkan、`/dev/udmabuf`、内存、CPU 和磁盘。写出 `build/host-report.txt`，
只要还有问题阻碍虚拟机运行，就以错误退出。

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
先从源码编译 Ambrosia，并检查它与 reims-ctl 固定的发布版本逐字节一致；如果失败，就下载该
发布版本并校验其 SHA-256。然后克隆 reims-vgpu，并在本项目内运行它自带的安装脚本
`install-ctl.sh`。这会编译 Vulkan 图形库、QEMU (`vmapple` + TCG + `reims-graphics-pci`)、
`reims-ctl` 和 `reims-restore`。最后检查 QEMU 是否具备虚拟机所需的一切。日志在
`build/logs/`。如果中途停止，重新运行即可，已编译的部分会被复用。

**3. `./3_prepare_macos.py [--ipsw 路径|latest] [--name macos27] [--disk-gib 80]`**
检查 IPSW 是否为完整的 ZIP64 压缩包、是否为列出 `VirtualMac2,1` 的 UniversalMac 镜像，以及
是否为 macOS 27。随后再用 `reims-restore inspect` 检查一次。最后运行 `reims-ctl create --ipsw`，
它会解密系统并写入一块新的稀疏磁盘。不需要手动提取 kernelcache 或 device tree：恢复后的系统由
Ambrosia 启动。

**4. `./4_launch_vm.sh [名称] [--percent 60] [--headless] [--dry-run]`**
为客户机分配 60% 的 CPU 线程 (2 到 8 个) 和 60% 的内存，并始终为主机保留 4 GiB。同时设置
NAT 网络、SSH 端口和显卡。第一次运行时，它会在无窗口模式下完成 macOS 的首次启动，检测到重置后
运行 `reims-restore finish-eacs` (最多尝试 3 次)。之后打开 macOS 窗口，进入设置助理。
`--dry-run` 只显示准确的 QEMU 命令，不做任何更改。

## 性能

TCG 是翻译器，不是虚拟机监控程序。在原项目的 8 核 Ryzen 上，QEMU 启动约 2 分钟后 SSH 开始
响应，Metal 演示以 24-57 fps 运行。在 4 核笔记本上会慢得多。它适合测试、开发和尝鲜，不适合
日常工作。TCG 下目前没有声音：reims-ctl 只在 KVM 下添加 virtio 音频设备。

## Windows

WSL2 无法运行本方案 (见上表)。在 Windows 上请改用 reims-vgpu 的原生 Windows 安装程序，它用
MSYS2 编译同一套组件。原项目给出的 PowerShell 命令是：
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`。
然后用 `reims-ctl create mac --ipsw <IPSW 路径>` 创建虚拟机。据原项目说明，Windows 支持比
Linux 更新，目前在 Windows 上运行 macOS 27 的报告只来自一位贡献者。

## 故障排除

| 现象 | 解决办法 |
|---|---|
| 第 1 步：`kernel ... is older than 7.2` | 安装 7.2 以上的内核 (Fedora/Arch 自带；Ubuntu 用 mainline 内核) 并重启 |
| 第 1 步：`Vulkan lists only CPU renderers` | 安装显卡的 Vulkan 驱动 (`mesa-vulkan-drivers`、`vulkan-radeon`、`vulkan-intel`、NVIDIA 驱动) |
| 第 1 步：`cannot open /dev/udmabuf` | 接受建议的 udev 规则和用户组设置，然后注销并重新登录 |
| 第 2 步失败 | 查看 `build/logs/reims-install-ctl.log` 的末尾；重新运行即可，已编译的部分会被复用 |
| 首次启动超时 | 在较慢的 CPU 上使用 `./4_launch_vm.sh --first-boot-timeout 240`，并查看 `build/install/bin/reims-ctl logs macos27 --serial` |
| `reims-ctl doctor` 显示 `FAIL /dev/kvm` | 在第 3 步之前属于正常：还没有虚拟机时，doctor 按需要 KVM 的 x86-64 虚拟机来检查。arm64 的 macOS 虚拟机运行在 TCG 上，不使用 `/dev/kvm` |
| 其他问题 | `build/install/bin/reims-ctl doctor` 会检查主机和安装情况 |

## 法律声明

本项目**不分发任何 Apple 软件**。macOS 需要你自己从 Apple 下载。macOS 许可协议只允许在 Apple
品牌硬件上虚拟化；在 PC 上运行由你自己决定，并由你自己承担责任。本项目与 Apple Inc. 无关。
切勿公开 IPSW、磁盘镜像、`aux.img` 或 ECID：`.gitignore` 会阻止它们被提交。

## 致谢

[reims-vgpu](https://github.com/steelbrain/reims-vgpu)、
[Ambrosia](https://github.com/steelbrain/ambrosia)、
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu) 和
[参考实验](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86)，
作者 steelbrain 及各位贡献者，以及 [QEMU](https://www.qemu.org/)。
