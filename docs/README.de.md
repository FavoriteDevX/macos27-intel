<!-- LANGS:START -->
<p align="center">
  <a href="../README.md"><img alt="English" src="https://img.shields.io/badge/English-555555?style=for-the-badge"></a>
  <a href="README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-555555?style=for-the-badge"></a>
  <a href="README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-555555?style=for-the-badge"></a>
  <a href="README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-555555?style=for-the-badge"></a>
  <a href="README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-555555?style=for-the-badge"></a>
  <a href="README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-2ea44f?style=for-the-badge"></a>
  <a href="README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-555555?style=for-the-badge"></a>
  <a href="README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-555555?style=for-the-badge"></a>
  <a href="README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-555555?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

## MacOS 27 Golden Gate - QEMU Emulator Open-Source

> Übersetzung der [englischen README](../README.md), die maßgeblich ist.

Vier Skripte bringen einen x86-64-Linux-PC von null zu einer laufenden virtuellen Maschine
mit **macOS 27 Golden Gate**. QEMU emuliert die Apple-silicon-CPU in Software (TCG) auf der
Maschine `vmapple`. **Ambrosia** ist die Boot-Firmware, und **reims-vgpu** zeichnet den
Bildschirm über Vulkan mit deiner GPU.

> [!IMPORTANT]
> Das ist Emulation auf Forschungsniveau, kein Produkt. Jeder arm64-Befehl wird in
> Software übersetzt, deshalb ist der Gast langsam. Lies den Abschnitt „Läuft das auf
> meinem PC?“, bevor du etwas kompilierst. Schritt 1 prüft alles und stoppt mit der
> genauen Lösung.

## Schnellstart

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## Läuft das auf meinem PC?

Das sind harte Grenzen des Emulations-Stacks, nicht dieser Skripte. Schritt 1 prüft jede
Zeile.

| Voraussetzung | Grund |
|---|---|
| Natives x86-64-**Linux**, kein WSL2 | WSL2 hat einen älteren Kernel, kein nutzbares `/dev/udmabuf` und nur Mesas D3D12-Vulkan-Schicht |
| **Linux-Kernel 7.2 oder neuer** | Vor 7.2 baut der Kernel ein fehlerhaftes udmabuf über große Seiten, und reims-vgpu verweigert den Start. Fedora und Arch/CachyOS liefern 7.2+. Ubuntu und Debian brauchen einen Mainline-Kernel |
| **GPU mit Vulkan-Treiber** (AMD RADV, Intel ANV, NVIDIA proprietär) | Das Grafikgerät des Gastes rendert auf der Host-GPU. reims-vgpu weicht nur ohne GPU auf einen CPU-Renderer (llvmpipe) aus; dann emuliert deine CPU den Gast und zeichnet zugleich sein Bild. Deshalb stoppt Schritt 1 dort, außer du gibst `--allow-cpu-vulkan` an |
| `/dev/udmabuf` für dich les- und schreibbar | Darüber erreicht der Gastspeicher die GPU. Schritt 1 bietet Modul, udev-Regel und Gruppe an |
| Mindestens 12 GB RAM, empfohlen 16 GB+ | In den Tests des Originalprojekts bekommt der Gast 8 GiB, der Host erreichte 13,5 GiB |
| Mindestens 4 CPU-Threads, empfohlen 8+ | TCG übersetzt jeden Befehl des Gastes |
| Mindestens 60 GiB frei, empfohlen 120 GiB | Build ~10 GiB, IPSW ~20 GiB, dünn belegte VM-Platte bis zu ihrer Größe |
| Ein IPSW von macOS 27 (`UniversalMac_27.x_<build>_Restore.ipsw`) | Von dir bei Apple geladen, oder von Schritt 3 mit `--ipsw latest` |

### Was tatsächlich geprüft wurde

| Aussage | Quelle |
|---|---|
| macOS 27.0.1 (26A434) und 27.2.1 (26B131) erreichten unter TCG auf x86-64-Linux den Schreibtisch (Ryzen 7 8745H, Radeon 780M, 4 vCPUs, 8 GiB) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86), 11.11.2026, mit einer auf einem Mac installierten Platte |
| Wiederherstellung aus einem IPSW und Start unter TCG auf x86-64-Linux: macOS 14, 15 und 26 | [README von reims-vgpu](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1 aus einem IPSW wiederhergestellt und unter TCG gestartet | Bericht eines einzelnen Mitwirkenden, unter Windows 11 (i7-12700H, RTX 3060) |
| Diese Skripte | Unit- und Integrationstests in der CI sowie ein vollständiger Build auf Ubuntu 24.04. **Dieses Projekt hat keinen Start ausgeführt**: Der Build-Rechner hat keine GPU |

## So funktioniert es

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

Sämtlicher Fremdcode wird zu **festgelegten Commits** geklont (siehe `lib/common.sh`). Nichts
wird verändert. Ambrosia wird aus dem Quellcode neu gebaut und Byte für Byte mit dem Release
verglichen, das reims-ctl festlegt. Alles bleibt in diesem Ordner: `build/` (löschbar) und
`data/` (deine VMs).

## Die vier Schritte

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
Erkennt WSL2 und deine Distribution (apt, dnf oder pacman). Installiert die Build-Pakete,
rustup und einen Vulkan-Treiber. Prüft Kernel, GPU, Vulkan, `/dev/udmabuf`, RAM, CPU und
Platte. Schreibt `build/host-report.txt` und endet mit Fehler, solange etwas die VM
blockiert.

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
Zuerst baut es Ambrosia aus dem Quellcode und prüft, ob es Byte für Byte dem Release
entspricht, das reims-ctl festlegt. Klappt das nicht, lädt es dieses Release herunter und
prüft dessen SHA-256. Danach klont es reims-vgpu und startet dessen eigenen Installer,
`install-ctl.sh`, innerhalb dieses Projekts. Dabei entstehen die Vulkan-Grafikbibliothek,
QEMU (`vmapple` + TCG + `reims-graphics-pci`), `reims-ctl` und `reims-restore`. Zum Schluss
prüft es, ob QEMU alles hat, was die VM braucht. Die Logs liegen in `build/logs/`. Bricht es
ab, starte es erneut: Fertiges wird wiederverwendet.

**3. `./3_prepare_macos.py [--ipsw PFAD|latest] [--name macos27] [--disk-gib 80]`**
Prüft, ob das IPSW ein vollständiges ZIP64-Archiv ist, ein UniversalMac-Image, das
`VirtualMac2,1` auflistet, und ob es macOS 27 ist. Danach prüft es auch
`reims-restore inspect`. Zum Schluss läuft `reims-ctl create --ipsw`, das das System
entschlüsselt und auf eine neue dünn belegte Platte schreibt. Kein Kernelcache und kein
Device Tree wird von Hand extrahiert: Ambrosia startet das wiederhergestellte System.

**4. `./4_launch_vm.sh [NAME] [--percent 60] [--headless] [--dry-run]`**
Gibt dem Gast 60 % der CPU-Threads (2 bis 8) und 60 % des RAMs und lässt dem Host immer
4 GiB. Richtet außerdem NAT-Netzwerk, SSH-Port und GPU ein. Beim allerersten Start führt es
den ersten Boot von macOS ohne Fenster aus, erkennt den Reset und startet
`reims-restore finish-eacs` (bis zu 3 Versuche). Danach öffnet es das macOS-Fenster im
Systemassistenten. `--dry-run` zeigt den genauen QEMU-Befehl und ändert nichts.

## Leistung

TCG ist ein Übersetzer, kein Hypervisor. Auf dem 8-Kern-Ryzen des Originalprojekts
antwortete SSH etwa 2 Minuten nach dem Start von QEMU, und eine Metal-Demo lief mit
24-57 fps. Rechne auf einem 4-Kern-Laptop mit deutlich weniger. Es eignet sich für Tests,
Entwicklung und Neugier, nicht für die tägliche Arbeit. Unter TCG gibt es noch keinen Ton:
reims-ctl fügt das virtio-Audiogerät nur unter KVM hinzu.

## Windows

WSL2 kann das nicht ausführen (siehe Tabelle oben). Unter Windows nutze stattdessen den
nativen Windows-Installer von reims-vgpu, der denselben Stack mit MSYS2 baut. Das
Originalprojekt dokumentiert ihn mit diesem PowerShell-Befehl:
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`.
Erstelle danach die VM mit `reims-ctl create mac --ipsw <Pfad zum IPSW>`. Laut
Originalprojekt ist die Windows-Unterstützung neuer als die für Linux, und der bisher
einzige Bericht über macOS 27 dort stammt von einem Mitwirkenden.

## Fehlerbehebung

| Symptom | Lösung |
|---|---|
| Schritt 1: `kernel ... is older than 7.2` | Installiere einen Kernel 7.2+ (Fedora/Arch liefern ihn; unter Ubuntu einen Mainline-Kernel) und starte neu |
| Schritt 1: `Vulkan lists only CPU renderers` | Installiere den Vulkan-Treiber deiner GPU (`mesa-vulkan-drivers`, `vulkan-radeon`, `vulkan-intel`, NVIDIA-Treiber) |
| Schritt 1: `cannot open /dev/udmabuf` | Nimm die angebotene udev-Regel und Gruppe an, dann ab- und wieder anmelden |
| Schritt 2 schlägt fehl | Lies das Ende von `build/logs/reims-install-ctl.log`; starte erneut, Fertiges wird wiederverwendet |
| Der erste Start läuft in eine Zeitüberschreitung | Nutze `./4_launch_vm.sh --first-boot-timeout 240` auf langsamen CPUs und prüfe `build/install/bin/reims-ctl logs macos27 --serial` |
| `reims-ctl doctor` zeigt `FAIL /dev/kvm` | Vor Schritt 3 normal: Ohne VM prüft doctor für eine x86-64-VM, die KVM braucht. Die arm64-VM mit macOS läuft unter TCG und nutzt `/dev/kvm` nicht |
| Alles andere | `build/install/bin/reims-ctl doctor` prüft Host und Installation |

## Rechtliches

Dieses Projekt **liefert keine Apple-Software aus**. Du lädst macOS selbst bei Apple
herunter. Die macOS-Lizenz erlaubt die Virtualisierung nur auf Hardware der Marke Apple;
der Betrieb auf einem PC ist deine Entscheidung und deine Verantwortung. Keine Verbindung zu
Apple Inc. Veröffentliche niemals IPSWs, Plattenabbilder, `aux.img` oder ECIDs: Die
`.gitignore` blockiert sie.

## Danksagung

[reims-vgpu](https://github.com/steelbrain/reims-vgpu),
[Ambrosia](https://github.com/steelbrain/ambrosia),
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu) und das
[Referenzexperiment](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86)
von steelbrain und Mitwirkenden sowie [QEMU](https://www.qemu.org/).
