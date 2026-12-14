<!-- LANGS:START -->
<p align="center">
  <a href="../README.md"><img alt="English" src="https://img.shields.io/badge/English-555555?style=for-the-badge"></a>
  <a href="README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-555555?style=for-the-badge"></a>
  <a href="README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-555555?style=for-the-badge"></a>
  <a href="README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-555555?style=for-the-badge"></a>
  <a href="README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-2ea44f?style=for-the-badge"></a>
  <a href="README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-555555?style=for-the-badge"></a>
  <a href="README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-555555?style=for-the-badge"></a>
  <a href="README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-555555?style=for-the-badge"></a>
  <a href="README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-555555?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

## MacOS 27 Golden Gate - QEMU Emulator Open-Source

> Tradução do [README em inglês](../README.md), que é a versão oficial.

Quatro scripts que levam um PC Linux x86-64 do zero até uma máquina virtual do
**macOS 27 Golden Gate** em execução. O QEMU emula em software (TCG) a CPU Apple silicon
na máquina `vmapple`. O **Ambrosia** é o firmware de boot, e o **reims-vgpu** desenha a
tela com a sua GPU via Vulkan.

> [!IMPORTANT]
> É emulação de nível de pesquisa, não um produto. Cada instrução arm64 é traduzida em
> software, então o convidado é lento. Leia a seção "Vai funcionar no meu PC?" antes de
> compilar qualquer coisa. O passo 1 verifica tudo e para mostrando a correção exata.

## Início rápido

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## Vai funcionar no meu PC?

São limites rígidos da pilha de emulação, não destes scripts. O passo 1 verifica cada linha.

| Requisito | Por quê |
|---|---|
| **Linux** x86-64 nativo, não WSL2 | O WSL2 tem kernel mais antigo, nenhum `/dev/udmabuf` utilizável e só a camada Vulkan D3D12 do Mesa |
| **Kernel Linux 7.2 ou mais novo** | Antes do 7.2 o kernel monta um udmabuf defeituoso sobre páginas grandes, e o reims-vgpu se recusa a iniciar. Fedora e Arch/CachyOS já trazem 7.2+. Ubuntu e Debian precisam de um kernel mainline |
| **GPU com driver Vulkan** (AMD RADV, Intel ANV, NVIDIA proprietário) | O dispositivo de vídeo do convidado renderiza na GPU do host. O reims-vgpu só recorre a um renderizador por CPU (llvmpipe) quando não há GPU, e aí a sua CPU emula o convidado e ainda desenha a tela dele; por isso o passo 1 para aí, a não ser que você use `--allow-cpu-vulkan` |
| `/dev/udmabuf` com leitura e escrita para o seu usuário | A memória do convidado chega à GPU por ele. O passo 1 oferece o módulo, a regra udev e o grupo |
| Mínimo de 12 GB de RAM, recomendado 16 GB+ | Nos testes do projeto original o convidado recebe 8 GiB, e o host chegou a 13,5 GiB |
| Mínimo de 4 threads de CPU, recomendado 8+ | O TCG traduz cada instrução do convidado |
| Mínimo de 60 GiB livres, recomendado 120 GiB | Compilação ~10 GiB, IPSW ~20 GiB, disco esparso da VM até o tamanho escolhido |
| Um IPSW do macOS 27 (`UniversalMac_27.x_<build>_Restore.ipsw`) | Baixado da Apple por você, ou pelo passo 3 com `--ipsw latest` |

### O que foi realmente verificado

| Afirmação | Fonte |
|---|---|
| macOS 27.0.1 (26A434) e 27.2.1 (26B131) chegaram à área de trabalho sob TCG em Linux x86-64 (Ryzen 7 8745H, Radeon 780M, 4 vCPUs, 8 GiB) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86), 11/11/2026, com um disco instalado num Mac |
| Restauração a partir do IPSW e boot sob TCG em Linux x86-64: macOS 14, 15 e 26 | [README do reims-vgpu](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1 restaurado do IPSW e inicializado sob TCG | Relato de um único colaborador, no Windows 11 (i7-12700H, RTX 3060) |
| Estes scripts | Testes unitários e de integração no CI, mais uma compilação completa no Ubuntu 24.04. **Este projeto não executou nenhum boot**: a máquina de compilação não tem GPU |

## Como funciona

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

Todo o código de terceiros é clonado em **commits fixados** (veja `lib/common.sh`). Nada é
modificado. O Ambrosia é recompilado a partir do código-fonte e comparado byte a byte com a
versão que o reims-ctl fixa. Tudo fica nesta pasta: `build/` (pode apagar) e `data/` (suas VMs).

## Os quatro passos

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
Detecta o WSL2 e a sua distribuição (apt, dnf ou pacman). Instala os pacotes de compilação,
o rustup e um driver Vulkan. Verifica kernel, GPU, Vulkan, `/dev/udmabuf`, RAM, CPU e disco.
Grava `build/host-report.txt` e sai com erro enquanto algo impedir a VM.

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
Primeiro compila o Ambrosia a partir do código-fonte e confirma que ele é idêntico, byte a
byte, à versão que o reims-ctl fixa. Se isso falhar, baixa essa versão e confere o SHA-256.
Depois clona o reims-vgpu e roda o instalador dele, `install-ctl.sh`, dentro deste projeto.
Isso compila a biblioteca gráfica Vulkan, o QEMU (`vmapple` + TCG + `reims-graphics-pci`),
o `reims-ctl` e o `reims-restore`. Por fim, confirma que o QEMU tem tudo que a VM precisa.
Os logs ficam em `build/logs/`. Se parar no meio, rode de novo: o que já foi compilado é
reaproveitado.

**3. `./3_prepare_macos.py [--ipsw CAMINHO|latest] [--name macos27] [--disk-gib 80]`**
Verifica se o IPSW é um ZIP64 completo, uma imagem UniversalMac que lista `VirtualMac2,1`,
e se é o macOS 27. Em seguida o `reims-restore inspect` também o verifica. Por fim roda
`reims-ctl create --ipsw`, que descriptografa e grava o sistema num disco esparso novo.
Nenhum kernelcache ou device tree é extraído à mão: o Ambrosia inicia o sistema restaurado.

**4. `./4_launch_vm.sh [NOME] [--percent 60] [--headless] [--dry-run]`**
Dá ao convidado 60% das threads de CPU (de 2 a 8) e 60% da RAM, sempre deixando 4 GiB para
o host. Também configura a rede NAT, a porta SSH e a GPU. Na primeiríssima inicialização,
roda o primeiro boot do macOS sem janela, detecta o reset e executa
`reims-restore finish-eacs` (até 3 tentativas). Depois abre a janela do macOS no Assistente
de Configuração. `--dry-run` mostra o comando exato do QEMU sem mudar nada.

## Desempenho

O TCG é um tradutor, não um hipervisor. No Ryzen de 8 núcleos do projeto original, o SSH
respondeu cerca de 2 minutos após o QEMU iniciar, e uma demo Metal rodou a 24-57 fps.
Espere bem menos num notebook de 4 núcleos. Serve para testes, desenvolvimento e
curiosidade, não para uso diário. Ainda não há áudio sob TCG: o reims-ctl só adiciona o
dispositivo virtio de som sob KVM.

## Windows

O WSL2 não roda isto (veja a tabela acima). No Windows, use o instalador nativo do
reims-vgpu, que compila a mesma pilha com MSYS2. O projeto original documenta este comando
do PowerShell:
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`.
Depois crie a VM com `reims-ctl create mac --ipsw <caminho do IPSW>`. O projeto original
diz que o suporte a Windows é mais recente que o de Linux, e o único relato do macOS 27 lá
até agora vem de um colaborador.

## Solução de problemas

| Sintoma | Correção |
|---|---|
| Passo 1: `kernel ... is older than 7.2` | Instale um kernel 7.2+ (Fedora/Arch já trazem; no Ubuntu use um kernel mainline) e reinicie |
| Passo 1: `Vulkan lists only CPU renderers` | Instale o driver Vulkan da sua GPU (`mesa-vulkan-drivers`, `vulkan-radeon`, `vulkan-intel`, driver NVIDIA) |
| Passo 1: `cannot open /dev/udmabuf` | Aceite a regra udev e o grupo oferecidos, depois saia e entre de novo na sessão |
| Passo 2 falha | Leia o fim de `build/logs/reims-install-ctl.log`; rode de novo, as partes prontas são reaproveitadas |
| O primeiro boot estoura o tempo | Use `./4_launch_vm.sh --first-boot-timeout 240` em CPUs lentas e veja `build/install/bin/reims-ctl logs macos27 --serial` |
| `reims-ctl doctor` mostra `FAIL /dev/kvm` | Normal antes do passo 3: sem VM, o doctor confere para uma VM x86-64, que precisa de KVM. A VM arm64 do macOS roda em TCG e não usa `/dev/kvm` |
| Qualquer outra coisa | `build/install/bin/reims-ctl doctor` verifica o host e a instalação |

## Aspectos legais

Este projeto **não distribui nenhum software da Apple**. Você mesmo baixa o macOS da Apple.
A licença do macOS só permite virtualizá-lo em hardware da marca Apple, então rodá-lo num PC
é decisão e responsabilidade sua. Sem vínculo com a Apple Inc. Nunca publique IPSWs,
imagens de disco, `aux.img` ou ECIDs: o `.gitignore` os bloqueia.

## Créditos

[reims-vgpu](https://github.com/steelbrain/reims-vgpu),
[Ambrosia](https://github.com/steelbrain/ambrosia),
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu) e o
[experimento de referência](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86),
de steelbrain e colaboradores, e o [QEMU](https://www.qemu.org/).
