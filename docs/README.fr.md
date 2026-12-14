<!-- LANGS:START -->
<p align="center">
  <a href="../README.md"><img alt="English" src="https://img.shields.io/badge/English-555555?style=for-the-badge"></a>
  <a href="README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-555555?style=for-the-badge"></a>
  <a href="README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-2ea44f?style=for-the-badge"></a>
  <a href="README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-555555?style=for-the-badge"></a>
  <a href="README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-555555?style=for-the-badge"></a>
  <a href="README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-555555?style=for-the-badge"></a>
  <a href="README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-555555?style=for-the-badge"></a>
  <a href="README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-555555?style=for-the-badge"></a>
  <a href="README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-555555?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

## MacOS 27 Golden Gate - QEMU Emulator Open-Source

> Traduction du [README en anglais](../README.md), qui fait référence.

Quatre scripts qui amènent un PC Linux x86-64 de zéro à une machine virtuelle
**macOS 27 Golden Gate** en fonctionnement. QEMU émule en logiciel (TCG) le processeur Apple
silicon sur la machine `vmapple`. **Ambrosia** est le firmware de démarrage, et
**reims-vgpu** dessine l'écran avec votre GPU via Vulkan.

> [!IMPORTANT]
> C'est de l'émulation de niveau recherche, pas un produit. Chaque instruction arm64 est
> traduite en logiciel : l'invité est lent. Lisez la section « Est-ce que ça marchera sur
> mon PC ? » avant de compiler quoi que ce soit. L'étape 1 vérifie tout et s'arrête en
> indiquant la correction exacte.

## Démarrage rapide

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## Est-ce que ça marchera sur mon PC ?

Ce sont des limites strictes de la pile d'émulation, pas de ces scripts. L'étape 1 vérifie
chaque ligne.

| Exigence | Raison |
|---|---|
| **Linux** x86-64 natif, pas WSL2 | WSL2 a un noyau plus ancien, aucun `/dev/udmabuf` utilisable et seulement la couche Vulkan D3D12 de Mesa |
| **Noyau Linux 7.2 ou plus récent** | Avant 7.2, le noyau construit un udmabuf défectueux sur les grandes pages, et reims-vgpu refuse de démarrer. Fedora et Arch/CachyOS fournissent 7.2+. Ubuntu et Debian ont besoin d'un noyau mainline |
| **GPU avec pilote Vulkan** (AMD RADV, Intel ANV, NVIDIA propriétaire) | Le périphérique graphique de l'invité effectue le rendu sur le GPU de l'hôte. reims-vgpu ne se rabat sur un rendu CPU (llvmpipe) qu'en l'absence de GPU ; votre CPU émule alors l'invité et dessine aussi son écran. L'étape 1 s'arrête donc là, sauf avec `--allow-cpu-vulkan` |
| `/dev/udmabuf` accessible en lecture et écriture pour vous | La mémoire de l'invité atteint le GPU par lui. L'étape 1 propose le module, la règle udev et le groupe |
| 12 Go de RAM minimum, 16 Go+ recommandés | Dans les tests du projet d'origine, l'invité reçoit 8 Gio et l'hôte est monté à 13,5 Gio |
| 4 threads CPU minimum, 8+ recommandés | TCG traduit chaque instruction de l'invité |
| 60 Gio libres minimum, 120 Gio recommandés | Compilation ~10 Gio, IPSW ~20 Gio, disque creux de la VM jusqu'à sa taille |
| Un IPSW de macOS 27 (`UniversalMac_27.x_<build>_Restore.ipsw`) | Téléchargé chez Apple par vous, ou par l'étape 3 avec `--ipsw latest` |

### Ce qui a réellement été vérifié

| Affirmation | Source |
|---|---|
| macOS 27.0.1 (26A434) et 27.2.1 (26B131) ont atteint le bureau sous TCG sur Linux x86-64 (Ryzen 7 8745H, Radeon 780M, 4 vCPU, 8 Gio) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86), 11/11/2026, avec un disque installé sur un Mac |
| Restauration depuis un IPSW et démarrage sous TCG sur Linux x86-64 : macOS 14, 15 et 26 | [README de reims-vgpu](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1 restauré depuis un IPSW et démarré sous TCG | Rapport d'un seul contributeur, sous Windows 11 (i7-12700H, RTX 3060) |
| Ces scripts | Tests unitaires et d'intégration en CI, plus une compilation complète sur Ubuntu 24.04. **Ce projet n'a lancé aucun démarrage** : la machine de compilation n'a pas de GPU |

## Fonctionnement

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

Tout le code tiers est cloné à des **commits figés** (voir `lib/common.sh`). Rien n'est
modifié. Ambrosia est recompilé depuis les sources et comparé octet par octet à la version
que fige reims-ctl. Tout reste dans ce dossier : `build/` (supprimable) et `data/` (vos VM).

## Les quatre étapes

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
Détecte WSL2 et votre distribution (apt, dnf ou pacman). Installe les paquets de
compilation, rustup et un pilote Vulkan. Vérifie le noyau, le GPU, Vulkan, `/dev/udmabuf`,
la RAM, le CPU et le disque. Écrit `build/host-report.txt` et sort en erreur tant que
quelque chose bloque la VM.

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
D'abord il compile Ambrosia depuis les sources et vérifie qu'il est identique, octet par
octet, à la version que fige reims-ctl. En cas d'échec, il télécharge cette version et
vérifie son SHA-256. Ensuite il clone reims-vgpu et lance son propre installateur,
`install-ctl.sh`, dans ce projet. Cela compile la bibliothèque graphique Vulkan, QEMU
(`vmapple` + TCG + `reims-graphics-pci`), `reims-ctl` et `reims-restore`. Enfin il vérifie
que QEMU a tout ce dont la VM a besoin. Les journaux sont dans `build/logs/`. S'il
s'arrête, relancez-le : ce qui est déjà compilé est réutilisé.

**3. `./3_prepare_macos.py [--ipsw CHEMIN|latest] [--name macos27] [--disk-gib 80]`**
Vérifie que l'IPSW est une archive ZIP64 complète, une image UniversalMac qui liste
`VirtualMac2,1`, et qu'il s'agit de macOS 27. `reims-restore inspect` le vérifie aussi.
Enfin il lance `reims-ctl create --ipsw`, qui déchiffre et écrit le système sur un nouveau
disque creux. Aucun kernelcache ni device tree n'est extrait à la main : Ambrosia démarre
le système restauré.

**4. `./4_launch_vm.sh [NOM] [--percent 60] [--headless] [--dry-run]`**
Donne à l'invité 60 % des threads CPU (de 2 à 8) et 60 % de la RAM, en laissant toujours
4 Gio à l'hôte. Configure aussi le réseau NAT, le port SSH et le GPU. Au tout premier
lancement, il exécute sans fenêtre le premier démarrage de macOS, détecte la
réinitialisation et lance `reims-restore finish-eacs` (jusqu'à 3 essais). Ensuite il ouvre
la fenêtre de macOS sur l'Assistant réglages. `--dry-run` affiche la commande QEMU exacte
sans rien changer.

## Performances

TCG est un traducteur, pas un hyperviseur. Sur le Ryzen 8 cœurs du projet d'origine, SSH
répondait environ 2 minutes après le lancement de QEMU, et une démo Metal tournait à
24-57 i/s. Attendez-vous à nettement moins sur un portable 4 cœurs. C'est utile pour les
tests, le développement et la curiosité, pas pour le travail quotidien. Pas encore de son
sous TCG : reims-ctl n'ajoute le périphérique audio virtio que sous KVM.

## Windows

WSL2 ne peut pas exécuter ceci (voir le tableau ci-dessus). Sous Windows, utilisez
l'installateur Windows natif de reims-vgpu, qui compile la même pile avec MSYS2. Le projet
d'origine le documente avec cette commande PowerShell :
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`.
Créez ensuite la VM avec `reims-ctl create mac --ipsw <chemin de l'IPSW>`. Le projet
d'origine indique que la prise en charge de Windows est plus récente que celle de Linux, et
le seul rapport de macOS 27 sous Windows vient pour l'instant d'un contributeur.

## Dépannage

| Symptôme | Solution |
|---|---|
| Étape 1 : `kernel ... is older than 7.2` | Installez un noyau 7.2+ (Fedora/Arch en fournissent un ; sous Ubuntu, un noyau mainline) puis redémarrez |
| Étape 1 : `Vulkan lists only CPU renderers` | Installez le pilote Vulkan de votre GPU (`mesa-vulkan-drivers`, `vulkan-radeon`, `vulkan-intel`, pilote NVIDIA) |
| Étape 1 : `cannot open /dev/udmabuf` | Acceptez la règle udev et le groupe proposés, puis reconnectez-vous |
| L'étape 2 échoue | Lisez la fin de `build/logs/reims-install-ctl.log` ; relancez, ce qui est déjà compilé est réutilisé |
| Le premier démarrage expire | Utilisez `./4_launch_vm.sh --first-boot-timeout 240` sur un CPU lent et consultez `build/install/bin/reims-ctl logs macos27 --serial` |
| `reims-ctl doctor` affiche `FAIL /dev/kvm` | Normal avant l'étape 3 : sans VM, doctor vérifie pour une VM x86-64, qui a besoin de KVM. La VM arm64 de macOS tourne sous TCG et n'utilise pas `/dev/kvm` |
| Autre chose | `build/install/bin/reims-ctl doctor` vérifie l'hôte et l'installation |

## Mentions légales

Ce projet **ne distribue aucun logiciel Apple**. Vous téléchargez macOS vous-même chez
Apple. La licence de macOS ne permet de le virtualiser que sur du matériel de marque Apple :
l'exécuter sur un PC est votre décision et votre responsabilité. Aucune affiliation avec
Apple Inc. Ne publiez jamais d'IPSW, d'images disque, de `aux.img` ni d'ECID : le
`.gitignore` les bloque.

## Remerciements

[reims-vgpu](https://github.com/steelbrain/reims-vgpu),
[Ambrosia](https://github.com/steelbrain/ambrosia),
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu) et
[l'expérience de référence](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86),
par steelbrain et ses contributeurs, ainsi que [QEMU](https://www.qemu.org/).
