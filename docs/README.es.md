<!-- LANGS:START -->
<p align="center">
  <a href="../README.md"><img alt="English" src="https://img.shields.io/badge/English-555555?style=for-the-badge"></a>
  <a href="README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-2ea44f?style=for-the-badge"></a>
  <a href="README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-555555?style=for-the-badge"></a>
  <a href="README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-555555?style=for-the-badge"></a>
  <a href="README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-555555?style=for-the-badge"></a>
  <a href="README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-555555?style=for-the-badge"></a>
  <a href="README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-555555?style=for-the-badge"></a>
  <a href="README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-555555?style=for-the-badge"></a>
  <a href="README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-555555?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

## MacOS 27 Golden Gate - QEMU Emulator Open-Source

> Traducción del [README en inglés](../README.md), que es la versión de referencia.

Cuatro scripts que llevan un PC Linux x86-64 desde cero hasta una máquina virtual de
**macOS 27 Golden Gate** en ejecución. QEMU emula por software (TCG) la CPU Apple silicon
en la máquina `vmapple`. **Ambrosia** es el firmware de arranque y **reims-vgpu** dibuja la
pantalla con tu GPU mediante Vulkan.

> [!IMPORTANT]
> Es emulación de nivel de investigación, no un producto. Cada instrucción arm64 se traduce
> por software, así que el invitado es lento. Lee la sección "¿Funcionará en mi PC?" antes
> de compilar nada. El paso 1 lo comprueba todo y se detiene indicando la solución exacta.

## Inicio rápido

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## ¿Funcionará en mi PC?

Son límites estrictos de la pila de emulación, no de estos scripts. El paso 1 comprueba cada fila.

| Requisito | Motivo |
|---|---|
| **Linux** x86-64 nativo, no WSL2 | WSL2 tiene un kernel más antiguo, ningún `/dev/udmabuf` utilizable y solo la capa Vulkan D3D12 de Mesa |
| **Kernel Linux 7.2 o posterior** | Antes de 7.2 el kernel crea un udmabuf defectuoso sobre páginas grandes y reims-vgpu se niega a arrancar. Fedora y Arch/CachyOS ya traen 7.2+. Ubuntu y Debian necesitan un kernel mainline |
| **GPU con driver Vulkan** (AMD RADV, Intel ANV, NVIDIA propietario) | El dispositivo de vídeo del invitado renderiza en la GPU del anfitrión. reims-vgpu solo recurre a un renderizador por CPU (llvmpipe) si no hay GPU, y entonces tu CPU emula el invitado y además dibuja su pantalla; por eso el paso 1 se detiene ahí, salvo que uses `--allow-cpu-vulkan` |
| `/dev/udmabuf` con lectura y escritura para tu usuario | La memoria del invitado llega a la GPU a través de él. El paso 1 ofrece el módulo, la regla udev y el grupo |
| Mínimo 12 GB de RAM, recomendado 16 GB+ | En las pruebas del proyecto original el invitado recibe 8 GiB, y el anfitrión llegó a 13,5 GiB |
| Mínimo 4 hilos de CPU, recomendado 8+ | TCG traduce cada instrucción del invitado |
| Mínimo 60 GiB libres, recomendado 120 GiB | Compilación ~10 GiB, IPSW ~20 GiB, disco disperso de la VM hasta su tamaño |
| Un IPSW de macOS 27 (`UniversalMac_27.x_<build>_Restore.ipsw`) | Lo descargas tú de Apple, o el paso 3 con `--ipsw latest` |

### Lo que se ha verificado de verdad

| Afirmación | Fuente |
|---|---|
| macOS 27.0.1 (26A434) y 27.2.1 (26B131) llegaron al escritorio bajo TCG en Linux x86-64 (Ryzen 7 8745H, Radeon 780M, 4 vCPU, 8 GiB) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86), 11/11/2026, con un disco instalado en un Mac |
| Restauración desde IPSW y arranque bajo TCG en Linux x86-64: macOS 14, 15 y 26 | [README de reims-vgpu](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1 restaurado desde IPSW y arrancado bajo TCG | Informe de un único colaborador, en Windows 11 (i7-12700H, RTX 3060) |
| Estos scripts | Pruebas unitarias y de integración en CI, más una compilación completa en Ubuntu 24.04. **Este proyecto no ha ejecutado ningún arranque**: la máquina de compilación no tiene GPU |

## Cómo funciona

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

Todo el código de terceros se clona en **commits fijados** (ver `lib/common.sh`). No se
modifica nada. Ambrosia se recompila desde el código fuente y se compara byte a byte con la
versión que fija reims-ctl. Todo queda en esta carpeta: `build/` (se puede borrar) y `data/`
(tus VM).

## Los cuatro pasos

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
Detecta WSL2 y tu distribución (apt, dnf o pacman). Instala los paquetes de compilación,
rustup y un driver Vulkan. Comprueba kernel, GPU, Vulkan, `/dev/udmabuf`, RAM, CPU y disco.
Escribe `build/host-report.txt` y sale con error mientras algo impida la VM.

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
Primero compila Ambrosia desde el código fuente y comprueba que es idéntico, byte a byte, a
la versión que fija reims-ctl. Si eso falla, descarga esa versión y comprueba su SHA-256.
Después clona reims-vgpu y ejecuta su propio instalador, `install-ctl.sh`, dentro de este
proyecto. Así se compilan la biblioteca gráfica Vulkan, QEMU (`vmapple` + TCG +
`reims-graphics-pci`), `reims-ctl` y `reims-restore`. Al final comprueba que QEMU tiene
todo lo que necesita la VM. Los registros quedan en `build/logs/`. Si se detiene, ejecútalo
de nuevo: lo que ya está compilado se reutiliza.

**3. `./3_prepare_macos.py [--ipsw RUTA|latest] [--name macos27] [--disk-gib 80]`**
Comprueba que el IPSW es un ZIP64 completo, una imagen UniversalMac que incluye
`VirtualMac2,1`, y que es macOS 27. Luego `reims-restore inspect` también lo comprueba. Por
último ejecuta `reims-ctl create --ipsw`, que descifra y escribe el sistema en un disco
disperso nuevo. No se extrae a mano ningún kernelcache ni device tree: Ambrosia arranca el
sistema restaurado.

**4. `./4_launch_vm.sh [NOMBRE] [--percent 60] [--headless] [--dry-run]`**
Da al invitado el 60 % de los hilos de CPU (de 2 a 8) y el 60 % de la RAM, dejando siempre
4 GiB al anfitrión. También configura la red NAT, el puerto SSH y la GPU. En el primerísimo
inicio ejecuta sin ventana el primer arranque de macOS, detecta el reinicio y ejecuta
`reims-restore finish-eacs` (hasta 3 intentos). Después abre la ventana de macOS en el
Asistente de configuración. `--dry-run` muestra el comando exacto de QEMU sin cambiar nada.

## Rendimiento

TCG es un traductor, no un hipervisor. En el Ryzen de 8 núcleos del proyecto original, SSH
respondió unos 2 minutos después de iniciar QEMU, y una demo Metal corrió a 24-57 fps.
Espera bastante menos en un portátil de 4 núcleos. Sirve para pruebas, desarrollo y
curiosidad, no para el trabajo diario. Todavía no hay audio bajo TCG: reims-ctl solo añade
el dispositivo de sonido virtio bajo KVM.

## Windows

WSL2 no puede ejecutar esto (ver la tabla de arriba). En Windows, usa el instalador nativo
de reims-vgpu, que compila la misma pila con MSYS2. El proyecto original documenta este
comando de PowerShell:
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`.
Después crea la VM con `reims-ctl create mac --ipsw <ruta del IPSW>`. El proyecto original
dice que el soporte de Windows es más reciente que el de Linux, y el único informe de
macOS 27 ahí hasta ahora viene de un colaborador.

## Solución de problemas

| Síntoma | Solución |
|---|---|
| Paso 1: `kernel ... is older than 7.2` | Instala un kernel 7.2+ (Fedora/Arch ya lo traen; en Ubuntu usa un kernel mainline) y reinicia |
| Paso 1: `Vulkan lists only CPU renderers` | Instala el driver Vulkan de tu GPU (`mesa-vulkan-drivers`, `vulkan-radeon`, `vulkan-intel`, driver de NVIDIA) |
| Paso 1: `cannot open /dev/udmabuf` | Acepta la regla udev y el grupo propuestos, y vuelve a iniciar sesión |
| Falla el paso 2 | Lee el final de `build/logs/reims-install-ctl.log`; vuelve a ejecutarlo, se reutiliza lo ya compilado |
| El primer arranque agota el tiempo | Usa `./4_launch_vm.sh --first-boot-timeout 240` en CPU lentas y revisa `build/install/bin/reims-ctl logs macos27 --serial` |
| `reims-ctl doctor` muestra `FAIL /dev/kvm` | Es normal antes del paso 3: sin VM, doctor comprueba para una VM x86-64, que necesita KVM. La VM arm64 de macOS corre en TCG y no usa `/dev/kvm` |
| Cualquier otra cosa | `build/install/bin/reims-ctl doctor` comprueba el anfitrión y la instalación |

## Aspectos legales

Este proyecto **no distribuye software de Apple**. Tú mismo descargas macOS de Apple. La
licencia de macOS solo permite virtualizarlo en hardware de la marca Apple, así que
ejecutarlo en un PC es decisión y responsabilidad tuya. Sin relación con Apple Inc. Nunca
publiques IPSW, imágenes de disco, `aux.img` ni ECID: el `.gitignore` los bloquea.

## Créditos

[reims-vgpu](https://github.com/steelbrain/reims-vgpu),
[Ambrosia](https://github.com/steelbrain/ambrosia),
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu) y el
[experimento de referencia](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86),
de steelbrain y colaboradores, y [QEMU](https://www.qemu.org/).
