<!-- LANGS:START -->
<p align="center">
  <a href="../README.md"><img alt="English" src="https://img.shields.io/badge/English-555555?style=for-the-badge"></a>
  <a href="README.es.md"><img alt="Español" src="https://img.shields.io/badge/Espa%C3%B1ol-555555?style=for-the-badge"></a>
  <a href="README.fr.md"><img alt="Français" src="https://img.shields.io/badge/Fran%C3%A7ais-555555?style=for-the-badge"></a>
  <a href="README.it.md"><img alt="Italiano" src="https://img.shields.io/badge/Italiano-555555?style=for-the-badge"></a>
  <a href="README.pt-BR.md"><img alt="Português" src="https://img.shields.io/badge/Portugu%C3%AAs-555555?style=for-the-badge"></a>
  <a href="README.de.md"><img alt="Deutsch" src="https://img.shields.io/badge/Deutsch-555555?style=for-the-badge"></a>
  <a href="README.ko.md"><img alt="한국어" src="https://img.shields.io/badge/%ED%95%9C%EA%B5%AD%EC%96%B4-555555?style=for-the-badge"></a>
  <a href="README.ja.md"><img alt="日本語" src="https://img.shields.io/badge/%E6%97%A5%E6%9C%AC%E8%AA%9E-2ea44f?style=for-the-badge"></a>
  <a href="README.zh-CN.md"><img alt="简体中文" src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-555555?style=for-the-badge"></a>
</p>
<!-- LANGS:END -->

## MacOS 27 Golden Gate - QEMU Emulator Open-Source

> これは[英語版 README](../README.md) の翻訳です。正式な内容は英語版を参照してください。

4 つのスクリプトで、x86-64 Linux PC をゼロから **macOS 27 Golden Gate** の仮想マシンが動く
状態まで持っていきます。QEMU が `vmapple` マシン上で Apple silicon の CPU をソフトウェア
(TCG) でエミュレートします。**Ambrosia** がブートファームウェアで、**reims-vgpu** が Vulkan
経由でホストの GPU を使って画面を描画します。

> [!IMPORTANT]
> これは研究段階のエミュレーションであり、製品ではありません。arm64 の命令をすべて
> ソフトウェアで変換するため、ゲストは低速です。何かをビルドする前に「自分の PC で動きますか?」
> の節を読んでください。ステップ 1 がすべてを確認し、問題があれば正確な対処法を示して停止します。

## クイックスタート

```bash
git clone https://github.com/FavoriteDevX/macos27-intel.git
cd macos27-intel
./1_check_and_install_deps.sh     # checks the host, installs packages and rustup
./2_build_emulator.sh             # builds QEMU, reims-vgpu, Ambrosia, reims-ctl (20-90 min)
./3_prepare_macos.py              # validates your macOS 27 IPSW and restores it into a VM
./4_launch_vm.sh                  # 60% of CPU/RAM, first boot, then the macOS window
```

## 自分の PC で動きますか?

以下はこのスクリプトではなく、エミュレーション環境そのものの必須条件です。ステップ 1 が各行を
確認します。

| 要件 | 理由 |
|---|---|
| ネイティブの x86-64 **Linux** (WSL2 は不可) | WSL2 はカーネルが古く、使える `/dev/udmabuf` がなく、Mesa の D3D12 Vulkan レイヤーしかありません |
| **Linux カーネル 7.2 以降** | 7.2 より前のカーネルは大きなページ上に不正な udmabuf を作るため、reims-vgpu が起動を拒否します。Fedora と Arch/CachyOS は 7.2 以降を提供しています。Ubuntu と Debian では mainline カーネルが必要です |
| **Vulkan ドライバーのある GPU** (AMD RADV、Intel ANV、NVIDIA プロプライエタリ) | ゲストのグラフィックデバイスはホストの GPU で描画します。reims-vgpu が CPU レンダラー (llvmpipe) を使うのは GPU がない場合だけで、そのときは CPU がゲストのエミュレーションと画面描画を両方こなします。そのためステップ 1 は、`--allow-cpu-vulkan` を付けない限りそこで停止します |
| 自分のユーザーで読み書きできる `/dev/udmabuf` | ゲストのメモリはこれを通じて GPU に渡ります。ステップ 1 がモジュール、udev ルール、グループの設定を提案します |
| RAM 最低 12 GB、推奨 16 GB 以上 | 元のプロジェクトのテストでは、ゲストに 8 GiB を割り当て、ホストの使用量は最大 13.5 GiB でした |
| CPU スレッド最低 4、推奨 8 以上 | TCG はゲストの命令を 1 つずつ変換します |
| 空き容量 最低 60 GiB、推奨 120 GiB | ビルド約 10 GiB、IPSW 約 20 GiB、VM のスパースディスクは設定したサイズまで増えます |
| macOS 27 の IPSW (`UniversalMac_27.x_<build>_Restore.ipsw`) | 自分で Apple からダウンロードするか、ステップ 3 で `--ipsw latest` を使います |

### 実際に確認されていること

| 内容 | 出典 |
|---|---|
| macOS 27.0.1 (26A434) と 27.2.1 (26B131) が x86-64 Linux の TCG でデスクトップまで起動 (Ryzen 7 8745H、Radeon 780M、vCPU 4、8 GiB) | [experiment-macOS-arm64-on-linux-x86](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86)、2026-11-11、Mac でインストールしたディスクを使用 |
| x86-64 Linux の TCG で IPSW から復元して起動: macOS 14、15、26 | [reims-vgpu の README](https://github.com/steelbrain/reims-vgpu) |
| macOS 27.2.1 を IPSW から復元し TCG で起動 | 1 人のコントリビューターによる報告、Windows 11 (i7-12700H、RTX 3060) |
| このスクリプト群 | CI での単体テストと統合テスト、Ubuntu 24.04 での完全ビルド。**このプロジェクトでは起動を実行していません**: ビルドマシンに GPU がないためです |

## 仕組み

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

外部のコードはすべて**固定したコミット**でクローンします (`lib/common.sh` を参照)。何も
変更しません。Ambrosia はソースから再ビルドし、reims-ctl が固定しているリリースとバイト単位で
比較します。すべてこのフォルダー内に置かれます: `build/` (削除可) と `data/` (VM)。

## 4 つのステップ

**1. `./1_check_and_install_deps.sh [--yes] [--check-only]`**
WSL2 とディストリビューション (apt、dnf、pacman) を検出します。ビルド用パッケージ、rustup、
Vulkan ドライバーをインストールします。カーネル、GPU、Vulkan、`/dev/udmabuf`、RAM、CPU、
ディスクを確認します。`build/host-report.txt` を書き出し、VM を妨げる問題が残っている間は
エラーで終了します。

**2. `./2_build_emulator.sh [--yes] [--jobs N]`**
まず Ambrosia をソースからビルドし、reims-ctl が固定しているリリースとバイト単位で同一か
確認します。うまくいかない場合は、そのリリースをダウンロードして SHA-256 を確認します。
次に reims-vgpu をクローンし、そのプロジェクト自身のインストーラー `install-ctl.sh` を
このプロジェクト内で実行します。これで Vulkan グラフィックライブラリ、QEMU (`vmapple` +
TCG + `reims-graphics-pci`)、`reims-ctl`、`reims-restore` がビルドされます。最後に、VM
に必要な機能が QEMU にそろっているか確認します。ログは `build/logs/` にあります。途中で
止まった場合は再実行してください。ビルド済みの部分は再利用されます。

**3. `./3_prepare_macos.py [--ipsw パス|latest] [--name macos27] [--disk-gib 80]`**
IPSW が完全な ZIP64 アーカイブであること、`VirtualMac2,1` を含む UniversalMac イメージである
こと、macOS 27 であることを確認します。さらに `reims-restore inspect` でも確認します。最後に
`reims-ctl create --ipsw` を実行し、システムを復号して新しいスパースディスクに書き込みます。
kernelcache や device tree を手作業で取り出すことはありません。復元したシステムは Ambrosia
が起動します。

**4. `./4_launch_vm.sh [名前] [--percent 60] [--headless] [--dry-run]`**
ゲストに CPU スレッドの 60% (2〜8) と RAM の 60% を割り当て、ホストには常に 4 GiB を残します。
NAT ネットワーク、SSH ポート、GPU も設定します。初回は macOS の最初の起動をウィンドウなしで
実行し、リセットを検出して `reims-restore finish-eacs` を実行します (最大 3 回)。その後 macOS
のウィンドウを開き、設定アシスタントを表示します。`--dry-run` は何も変更せず、実際の QEMU
コマンドを表示します。

## パフォーマンス

TCG はハイパーバイザーではなく変換器です。元のプロジェクトの 8 コア Ryzen では、QEMU の起動
から約 2 分で SSH が応答し、Metal のデモは 24〜57 fps で動きました。4 コアのノート PC では
かなり遅くなると考えてください。テスト、開発、好奇心には役立ちますが、日常の作業向けでは
ありません。TCG ではまだ音が出ません。reims-ctl は KVM のときだけ virtio オーディオデバイスを
追加します。

## Windows

WSL2 では実行できません (上の表を参照)。Windows では reims-vgpu のネイティブ Windows
インストーラーを使ってください。MSYS2 で同じ構成をビルドします。元のプロジェクトは次の
PowerShell コマンドを案内しています:
`irm https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/install.ps1 | iex`。
その後 `reims-ctl create mac --ipsw <IPSW のパス>` で VM を作成します。元のプロジェクトに
よると、Windows 対応は Linux より新しく、Windows で macOS 27 が動いた報告は今のところ
コントリビューター 1 人によるものだけです。

## トラブルシューティング

| 症状 | 対処 |
|---|---|
| ステップ 1: `kernel ... is older than 7.2` | 7.2 以降のカーネルをインストールして (Fedora/Arch は標準で提供、Ubuntu は mainline カーネル) 再起動します |
| ステップ 1: `Vulkan lists only CPU renderers` | GPU の Vulkan ドライバーをインストールします (`mesa-vulkan-drivers`、`vulkan-radeon`、`vulkan-intel`、NVIDIA ドライバー) |
| ステップ 1: `cannot open /dev/udmabuf` | 提案された udev ルールとグループ設定を受け入れ、ログアウトして再ログインします |
| ステップ 2 が失敗する | `build/logs/reims-install-ctl.log` の末尾を読みます。再実行すると、ビルド済みの部分は再利用されます |
| 初回起動がタイムアウトする | 遅い CPU では `./4_launch_vm.sh --first-boot-timeout 240` を使い、`build/install/bin/reims-ctl logs macos27 --serial` を確認します |
| `reims-ctl doctor` に `FAIL /dev/kvm` と出る | ステップ 3 の前なら正常です。VM がまだないと、doctor は KVM が必要な x86-64 VM を前提に確認します。arm64 の macOS VM は TCG で動き、`/dev/kvm` を使いません |
| その他 | `build/install/bin/reims-ctl doctor` がホストとインストール状態を確認します |

## 法的事項

このプロジェクトは **Apple のソフトウェアを配布しません**。macOS は自分で Apple から
ダウンロードします。macOS のライセンスは Apple ブランドのハードウェア上でのみ仮想化を許可して
います。PC で実行するかどうかはあなたの判断であり、責任もあなたにあります。Apple Inc. とは
関係ありません。IPSW、ディスクイメージ、`aux.img`、ECID は決して公開しないでください。
`.gitignore` がそれらを防ぎます。

## クレジット

[reims-vgpu](https://github.com/steelbrain/reims-vgpu)、
[Ambrosia](https://github.com/steelbrain/ambrosia)、
[qemu-reims-vgpu](https://github.com/steelbrain/qemu-reims-vgpu)、
[参照実験](https://github.com/steelbrain/experiment-macOS-arm64-on-linux-x86)
を作った steelbrain とコントリビューターの皆さん、そして [QEMU](https://www.qemu.org/)。
