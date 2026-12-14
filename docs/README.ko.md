<!-- LANGS:START -->
<p align="center">
  <a href="../README.md"><img alt="English" src="https://img.shields.io/badge/English-555555?style=for-the-badge"></a>
  <a href="README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-555555?style=for-the-badge"></a>
  <a href="README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-555555?style=for-the-badge"></a>
  <a href="README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-555555?style=for-the-badge"></a>
  <a href="README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-555555?style=for-the-badge"></a>
  <a href="README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-555555?style=for-the-badge"></a>
  <a href="README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-2ea44f?style=for-the-badge"></a>
  <a href="README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-555555?style=for-the-badge"></a>
  <a href="README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-555555?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

## MacOS 27 Golden Gate - QEMU Emulator Open-Source

> 이 문서는 [영어 README](../README.md)의 번역본이며, 기준 문서는 영어판입니다.

스크립트 네 개로 x86-64 Linux PC를 처음 상태에서 **macOS 27 Golden Gate** 가상 머신이
실행되는 상태까지 만듭니다. QEMU가 `vmapple` 머신에서 Apple silicon CPU를 소프트웨어(TCG)로
에뮬레이션합니다. **Ambrosia**가 부트 펌웨어 역할을 하고, **reims-vgpu**가 Vulkan을 통해
호스트 GPU로 화면을 그립니다.

> [!IMPORTANT]
> 연구 단계의 에뮬레이션이며 완성된 제품이 아닙니다. 모든 arm64 명령어를 소프트웨어로
> 번역하므로 게스트는 느립니다. 무엇이든 빌드하기 전에 "내 PC에서 작동할까요?" 섹션을
> 읽으세요. 1단계가 모든 항목을 검사하고, 문제가 있으면 정확한 해결 방법을 알려 주며 멈춥니다.

## 빠른 시작

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## 내 PC에서 작동할까요?

아래 항목은 이 스크립트가 아니라 에뮬레이션 스택 자체의 필수 조건입니다. 1단계가 모든 줄을
검사합니다.

| 요구 사항 | 이유 |
|---|---|
| 네이티브 x86-64 **Linux** (WSL2 불가) | WSL2는 커널이 더 오래되었고, 쓸 수 있는 `/dev/udmabuf`가 없으며, Mesa의 D3D12 Vulkan 계층만 제공합니다 |
| **Linux 커널 7.2 이상** | 7.2 이전 커널은 큰 페이지 위에 잘못된 udmabuf를 만들기 때문에 reims-vgpu가 시작을 거부합니다. Fedora와 Arch/CachyOS는 7.2 이상을 제공하고, Ubuntu와 Debian은 mainline 커널이 필요합니다 |
| **Vulkan 드라이버가 있는 GPU** (AMD RADV, Intel ANV, NVIDIA 독점 드라이버) | 게스트의 그래픽 장치가 호스트 GPU에서 렌더링합니다. reims-vgpu는 GPU가 없을 때만 CPU 렌더러(llvmpipe)를 사용하며, 그러면 CPU가 게스트 에뮬레이션과 화면 그리기를 모두 맡습니다. 그래서 `--allow-cpu-vulkan`을 주지 않으면 1단계가 여기서 멈춥니다 |
| 사용자 계정으로 읽고 쓸 수 있는 `/dev/udmabuf` | 게스트 메모리가 이 장치를 통해 GPU에 전달됩니다. 1단계에서 모듈, udev 규칙, 그룹 설정을 제안합니다 |
| RAM 최소 12 GB, 권장 16 GB 이상 | 원본 프로젝트 테스트에서 게스트에 8 GiB를 주었고 호스트 사용량은 최대 13.5 GiB였습니다 |
| CPU 스레드 최소 4개, 권장 8개 이상 | TCG가 게스트 명령어를 하나하나 번역합니다 |
| 여유 공간 최소 60 GiB, 권장 120 GiB | 빌드 약 10 GiB, IPSW 약 20 GiB, VM 스파스 디스크는 설정한 크기까지 늘어납니다 |
| macOS 27 IPSW (`UniversalMac_27.x_<build>_Restore.ipsw`) | 직접 Apple에서 내려받거나, 3단계에서 `--ipsw latest`로 내려받습니다 |

### 실제로 검증된 내용

| 주장 | 출처 |
|---|---|
| macOS 27.0.1 (26A434)과 27.2.1 (26B131)이 x86-64 Linux의 TCG에서 데스크톱까지 부팅됨 (Ryzen 7 8745H, Radeon 780M, vCPU 4개, 8 GiB) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86), 2026-11-11, Mac에서 설치한 디스크 사용 |
| x86-64 Linux의 TCG에서 IPSW 복원 후 부팅: macOS 14, 15, 26 | [reims-vgpu README](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1을 IPSW에서 복원해 TCG로 부팅 | 기여자 한 명의 보고, Windows 11 (i7-12700H, RTX 3060) |
| 이 스크립트들 | CI의 단위 테스트와 통합 테스트, Ubuntu 24.04에서의 전체 빌드. **이 프로젝트는 부팅을 직접 실행하지 않았습니다**: 빌드 머신에 GPU가 없습니다 |

## 작동 방식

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

모든 외부 코드는 **고정된 커밋**으로 클론합니다 (`lib/common.sh` 참고). 아무것도 수정하지
않습니다. Ambrosia는 소스에서 다시 빌드한 뒤 reims-ctl이 고정한 릴리스와 바이트 단위로
비교합니다. 모든 파일은 이 폴더 안에 남습니다: `build/` (삭제 가능)와 `data/` (VM 저장 위치).

## 네 단계

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
WSL2와 배포판(apt, dnf, pacman)을 감지합니다. 빌드 패키지, rustup, Vulkan 드라이버를
설치합니다. 커널, GPU, Vulkan, `/dev/udmabuf`, RAM, CPU, 디스크를 검사합니다.
`build/host-report.txt`를 작성하고, VM을 막는 문제가 남아 있으면 오류로 종료합니다.

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
먼저 Ambrosia를 소스에서 빌드하고, reims-ctl이 고정한 릴리스와 바이트 단위로 같은지
확인합니다. 실패하면 그 릴리스를 내려받아 SHA-256을 확인합니다. 그다음 reims-vgpu를
클론하고, 그 프로젝트의 설치 스크립트 `install-ctl.sh`를 이 프로젝트 안에서 실행합니다.
이 과정에서 Vulkan 그래픽 라이브러리, QEMU (`vmapple` + TCG + `reims-graphics-pci`),
`reims-ctl`, `reims-restore`가 빌드됩니다. 마지막으로 VM에 필요한 기능이 QEMU에 모두
있는지 확인합니다. 로그는 `build/logs/`에 있습니다. 중간에 멈추면 다시 실행하세요. 이미
빌드된 부분은 재사용됩니다.

**3. `./3_prepare_macos.py [--ipsw 경로|latest] [--name macos27] [--disk-gib 80]`**
IPSW가 완전한 ZIP64 압축 파일인지, `VirtualMac2,1`을 포함한 UniversalMac 이미지인지,
macOS 27인지 확인합니다. 이어서 `reims-restore inspect`로도 검사합니다. 마지막으로
`reims-ctl create --ipsw`를 실행해 시스템을 복호화하고 새 스파스 디스크에 씁니다.
kernelcache나 device tree를 수동으로 추출하지 않습니다. 복원된 시스템은 Ambrosia가 부팅합니다.

**4. `./4_launch_vm.sh [이름] [--percent 60] [--headless] [--dry-run]`**
게스트에 CPU 스레드의 60% (2~8개)와 RAM의 60%를 할당하고, 호스트에는 항상 4 GiB를 남깁니다.
NAT 네트워크, SSH 포트, GPU도 설정합니다. 처음 실행할 때는 macOS의 첫 부팅을 창 없이 실행하고,
리셋을 감지한 뒤 `reims-restore finish-eacs`를 실행합니다 (최대 3회 시도). 그다음 macOS 창을
열어 설정 지원을 보여 줍니다. `--dry-run`은 아무것도 바꾸지 않고 정확한 QEMU 명령만 출력합니다.

## 성능

TCG는 하이퍼바이저가 아니라 번역기입니다. 원본 프로젝트의 8코어 Ryzen에서는 QEMU 시작 후 약
2분 만에 SSH가 응답했고, Metal 데모는 24-57 fps로 실행되었습니다. 4코어 노트북에서는 훨씬
느리다고 생각하세요. 테스트, 개발, 호기심 용도로는 쓸 만하지만 일상 업무용은 아닙니다. TCG에서는
아직 소리가 나지 않습니다. reims-ctl은 KVM에서만 virtio 오디오 장치를 추가합니다.

## Windows

WSL2에서는 실행할 수 없습니다 (위 표 참고). Windows에서는 reims-vgpu의 네이티브 Windows 설치
프로그램을 사용하세요. MSYS2로 같은 스택을 빌드합니다. 원본 프로젝트는 다음 PowerShell 명령으로
안내합니다:
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`.
그다음 `reims-ctl create mac --ipsw <IPSW 경로>`로 VM을 만드세요. 원본 프로젝트에 따르면
Windows 지원은 Linux보다 최근에 추가되었고, Windows에서 macOS 27이 실행된 보고는 아직 기여자
한 명의 것뿐입니다.

## 문제 해결

| 증상 | 해결 방법 |
|---|---|
| 1단계: `kernel ... is older than 7.2` | 7.2 이상 커널을 설치하고 (Fedora/Arch는 기본 제공, Ubuntu는 mainline 커널) 재부팅하세요 |
| 1단계: `Vulkan lists only CPU renderers` | GPU의 Vulkan 드라이버를 설치하세요 (`mesa-vulkan-drivers`, `vulkan-radeon`, `vulkan-intel`, NVIDIA 드라이버) |
| 1단계: `cannot open /dev/udmabuf` | 제안된 udev 규칙과 그룹 설정을 수락한 뒤 로그아웃했다가 다시 로그인하세요 |
| 2단계 실패 | `build/logs/reims-install-ctl.log`의 끝부분을 읽어 보세요. 다시 실행하면 이미 빌드된 부분은 재사용됩니다 |
| 첫 부팅 시간 초과 | 느린 CPU에서는 `./4_launch_vm.sh --first-boot-timeout 240`을 사용하고, `build/install/bin/reims-ctl logs macos27 --serial`을 확인하세요 |
| `reims-ctl doctor`에 `FAIL /dev/kvm`이 표시됨 | 3단계 전에는 정상입니다. VM이 아직 없으면 doctor는 KVM이 필요한 x86-64 VM을 기준으로 검사합니다. arm64 macOS VM은 TCG로 실행되며 `/dev/kvm`을 쓰지 않습니다 |
| 그 밖의 문제 | `build/install/bin/reims-ctl doctor`가 호스트와 설치 상태를 검사합니다 |

## 법적 고지

이 프로젝트는 **Apple 소프트웨어를 배포하지 않습니다**. macOS는 직접 Apple에서 내려받습니다.
macOS 라이선스는 Apple 브랜드 하드웨어에서만 가상화를 허용합니다. PC에서 실행하는 것은 본인의
판단이며 책임도 본인에게 있습니다. Apple Inc.와 관련이 없습니다. IPSW, 디스크 이미지,
`aux.img`, ECID는 절대 공개하지 마세요. `.gitignore`가 이를 막습니다.

## 감사의 말

[reims-vgpu](https://github.com/steelbrain/reims-vgpu),
[Ambrosia](https://github.com/steelbrain/ambrosia),
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu),
[참고 실험](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86)을 만든
steelbrain과 기여자들, 그리고 [QEMU](https://www.qemu.org/).
