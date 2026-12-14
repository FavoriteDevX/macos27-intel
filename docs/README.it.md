<!-- LANGS:START -->
<p align="center">
  <a href="../README.md"><img alt="English" src="https://img.shields.io/badge/English-555555?style=for-the-badge"></a>
  <a href="README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-555555?style=for-the-badge"></a>
  <a href="README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-555555?style=for-the-badge"></a>
  <a href="README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-2ea44f?style=for-the-badge"></a>
  <a href="README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-555555?style=for-the-badge"></a>
  <a href="README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-555555?style=for-the-badge"></a>
  <a href="README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-555555?style=for-the-badge"></a>
  <a href="README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-555555?style=for-the-badge"></a>
  <a href="README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-555555?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

## MacOS 27 Golden Gate - QEMU Emulator Open-Source

> Traduzione del [README in inglese](../README.md), che è la versione di riferimento.

Quattro script che portano un PC Linux x86-64 da zero a una macchina virtuale
**macOS 27 Golden Gate** funzionante. QEMU emula via software (TCG) la CPU Apple silicon
sulla macchina `vmapple`. **Ambrosia** è il firmware di avvio e **reims-vgpu** disegna lo
schermo con la tua GPU tramite Vulkan.

> [!IMPORTANT]
> È emulazione di livello sperimentale, non un prodotto. Ogni istruzione arm64 viene
> tradotta via software, quindi il guest è lento. Leggi la sezione "Funzionerà sul mio PC?"
> prima di compilare qualsiasi cosa. Il passo 1 controlla tutto e si ferma indicando la
> correzione esatta.

## Avvio rapido

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## Funzionerà sul mio PC?

Sono limiti rigidi dello stack di emulazione, non di questi script. Il passo 1 controlla
ogni riga.

| Requisito | Perché |
|---|---|
| **Linux** x86-64 nativo, non WSL2 | WSL2 ha un kernel più vecchio, nessun `/dev/udmabuf` utilizzabile e solo il livello Vulkan D3D12 di Mesa |
| **Kernel Linux 7.2 o successivo** | Prima della 7.2 il kernel crea un udmabuf difettoso sulle pagine grandi e reims-vgpu si rifiuta di partire. Fedora e Arch/CachyOS includono la 7.2+. Ubuntu e Debian richiedono un kernel mainline |
| **GPU con driver Vulkan** (AMD RADV, Intel ANV, NVIDIA proprietario) | Il dispositivo grafico del guest esegue il rendering sulla GPU dell'host. reims-vgpu ripiega su un renderer su CPU (llvmpipe) solo se non c'è una GPU, e allora la CPU emula il guest e ne disegna anche lo schermo; per questo il passo 1 si ferma lì, a meno che tu non usi `--allow-cpu-vulkan` |
| `/dev/udmabuf` leggibile e scrivibile dal tuo utente | La memoria del guest raggiunge la GPU attraverso di esso. Il passo 1 propone il modulo, la regola udev e il gruppo |
| Minimo 12 GB di RAM, consigliati 16 GB+ | Nei test del progetto originale il guest riceve 8 GiB e l'host è arrivato a 13,5 GiB |
| Minimo 4 thread di CPU, consigliati 8+ | TCG traduce ogni istruzione del guest |
| Minimo 60 GiB liberi, consigliati 120 GiB | Compilazione ~10 GiB, IPSW ~20 GiB, disco sparse della VM fino alla sua dimensione |
| Un IPSW di macOS 27 (`UniversalMac_27.x_<build>_Restore.ipsw`) | Scaricato da Apple da te, oppure dal passo 3 con `--ipsw latest` |

### Cosa è stato davvero verificato

| Affermazione | Fonte |
|---|---|
| macOS 27.0.1 (26A434) e 27.2.1 (26B131) hanno raggiunto la scrivania sotto TCG su Linux x86-64 (Ryzen 7 8745H, Radeon 780M, 4 vCPU, 8 GiB) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86), 11/11/2026, con un disco installato su un Mac |
| Ripristino da IPSW e avvio sotto TCG su Linux x86-64: macOS 14, 15 e 26 | [README di reims-vgpu](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1 ripristinato da IPSW e avviato sotto TCG | Segnalazione di un solo contributore, su Windows 11 (i7-12700H, RTX 3060) |
| Questi script | Test unitari e di integrazione in CI, più una compilazione completa su Ubuntu 24.04. **Questo progetto non ha eseguito alcun avvio**: la macchina di compilazione non ha GPU |

## Come funziona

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

Tutto il codice di terze parti viene clonato a **commit fissati** (vedi `lib/common.sh`).
Nulla viene modificato. Ambrosia viene ricompilato dai sorgenti e confrontato byte per byte
con la release fissata da reims-ctl. Tutto resta in questa cartella: `build/` (eliminabile)
e `data/` (le tue VM).

## I quattro passi

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
Rileva WSL2 e la tua distribuzione (apt, dnf o pacman). Installa i pacchetti di
compilazione, rustup e un driver Vulkan. Controlla kernel, GPU, Vulkan, `/dev/udmabuf`, RAM,
CPU e disco. Scrive `build/host-report.txt` ed esce con errore finché qualcosa blocca la VM.

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
Per prima cosa compila Ambrosia dai sorgenti e verifica che sia identico, byte per byte, alla
release fissata da reims-ctl. Se non ci riesce, scarica quella release e ne verifica lo
SHA-256. Poi clona reims-vgpu ed esegue il suo installer, `install-ctl.sh`, dentro questo
progetto. Così vengono compilati la libreria grafica Vulkan, QEMU (`vmapple` + TCG +
`reims-graphics-pci`), `reims-ctl` e `reims-restore`. Infine verifica che QEMU abbia tutto
ciò che serve alla VM. I log sono in `build/logs/`. Se si interrompe, rilancialo: ciò che è
già compilato viene riutilizzato.

**3. `./3_prepare_macos.py [--ipsw PERCORSO|latest] [--name macos27] [--disk-gib 80]`**
Controlla che l'IPSW sia un archivio ZIP64 completo, un'immagine UniversalMac che elenca
`VirtualMac2,1`, e che sia macOS 27. Poi anche `reims-restore inspect` lo controlla. Infine
esegue `reims-ctl create --ipsw`, che decifra e scrive il sistema su un nuovo disco sparse.
Nessun kernelcache o device tree viene estratto a mano: Ambrosia avvia il sistema
ripristinato.

**4. `./4_launch_vm.sh [NOME] [--percent 60] [--headless] [--dry-run]`**
Assegna al guest il 60% dei thread di CPU (da 2 a 8) e il 60% della RAM, lasciando sempre
4 GiB all'host. Configura anche la rete NAT, la porta SSH e la GPU. Al primissimo avvio
esegue senza finestra il primo boot di macOS, rileva il reset ed esegue
`reims-restore finish-eacs` (fino a 3 tentativi). Poi apre la finestra di macOS su
Impostazione Assistita. `--dry-run` mostra il comando QEMU esatto senza cambiare nulla.

## Prestazioni

TCG è un traduttore, non un hypervisor. Sul Ryzen a 8 core del progetto originale, SSH
rispondeva circa 2 minuti dopo l'avvio di QEMU, e una demo Metal girava a 24-57 fps.
Aspettati molto meno su un portatile a 4 core. Va bene per test, sviluppo e curiosità, non
per il lavoro quotidiano. Sotto TCG non c'è ancora audio: reims-ctl aggiunge il dispositivo
audio virtio solo sotto KVM.

## Windows

WSL2 non può eseguire tutto questo (vedi la tabella sopra). Su Windows usa l'installer
nativo di reims-vgpu, che compila lo stesso stack con MSYS2. Il progetto originale lo
documenta con questo comando PowerShell:
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`.
Poi crea la VM con `reims-ctl create mac --ipsw <percorso dell'IPSW>`. Il progetto originale
dice che il supporto a Windows è più recente di quello a Linux, e l'unica segnalazione di
macOS 27 lì finora viene da un contributore.

## Risoluzione dei problemi

| Sintomo | Soluzione |
|---|---|
| Passo 1: `kernel ... is older than 7.2` | Installa un kernel 7.2+ (Fedora/Arch lo includono; su Ubuntu usa un kernel mainline) e riavvia |
| Passo 1: `Vulkan lists only CPU renderers` | Installa il driver Vulkan della tua GPU (`mesa-vulkan-drivers`, `vulkan-radeon`, `vulkan-intel`, driver NVIDIA) |
| Passo 1: `cannot open /dev/udmabuf` | Accetta la regola udev e il gruppo proposti, poi esci e rientra nella sessione |
| Il passo 2 fallisce | Leggi la fine di `build/logs/reims-install-ctl.log`; rilancialo, ciò che è già compilato viene riutilizzato |
| Il primo avvio va in timeout | Usa `./4_launch_vm.sh --first-boot-timeout 240` su CPU lente e controlla `build/install/bin/reims-ctl logs macos27 --serial` |
| `reims-ctl doctor` mostra `FAIL /dev/kvm` | Normale prima del passo 3: senza VM, doctor controlla per una VM x86-64, che richiede KVM. La VM arm64 di macOS gira sotto TCG e non usa `/dev/kvm` |
| Qualsiasi altra cosa | `build/install/bin/reims-ctl doctor` controlla l'host e l'installazione |

## Note legali

Questo progetto **non distribuisce software Apple**. Scarichi tu stesso macOS da Apple. La
licenza di macOS consente di virtualizzarlo solo su hardware a marchio Apple, quindi
eseguirlo su un PC è una tua decisione e una tua responsabilità. Nessuna affiliazione con
Apple Inc. Non pubblicare mai IPSW, immagini disco, `aux.img` o ECID: il `.gitignore` li
blocca.

## Riconoscimenti

[reims-vgpu](https://github.com/steelbrain/reims-vgpu),
[Ambrosia](https://github.com/steelbrain/ambrosia),
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu) e
[l'esperimento di riferimento](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86),
di steelbrain e dei suoi contributori, e [QEMU](https://www.qemu.org/).
