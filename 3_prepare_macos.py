#!/usr/bin/env python3
"""Step 3 of 4: validate a macOS 27 IPSW and create the virtual machine from it.

usage:
  ./3_prepare_macos.py                                   interactive
  ./3_prepare_macos.py --ipsw PATH|latest [--name macos27] [--disk-gib 80] [--yes]
  ./3_prepare_macos.py --ipsw PATH --validate-only       only check the IPSW

What happens:
  1. The IPSW is checked here (a readable ZIP64 archive, a UniversalMac restore image
     that lists VirtualMac2,1, macOS 27.x) and then by `reims-restore inspect`, which
     parses its build identities and image formats.
  2. `reims-ctl create NAME --ipsw PATH --disk-size NG` restores macOS onto a new sparse
     disk (data/reims-ctl/vms/NAME/disk.img) with reims-restore: it decrypts and unpacks
     the OS image, writes the APFS container, the auxiliary storage (aux.img), the
     machine identity (ECID) and config.cpio, the Ambrosia boot bundle that replaces
     Apple's AVPBooter/iBoot. No kernelcache or device tree is extracted by hand: the
     booted kernel is the one in the restored system, loaded by Ambrosia.
  3. ./4_launch_vm.sh then runs the VM's first boot and `reims-restore finish-eacs`.

The IPSW is read in place and never copied. "latest" downloads the current macOS IPSW
(~20 GB) from Apple into data/reims-ctl/ipsw; Apple serves only the current release.
"""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import shutil
import subprocess
import sys
import zipfile
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional

PROJECT_ROOT = Path(__file__).resolve().parent
COMMON_SH = PROJECT_ROOT / "lib" / "common.sh"
TARGET_MAJOR = "27"
VM_PRODUCT_TYPE = "VirtualMac2,1"
MIN_IPSW_BYTES = 8 * 1024**3  # every macOS 14-27 UniversalMac IPSW is well above 8 GiB
DEFAULT_NAME = "macos27"
DEFAULT_DISK_GIB = 80
MIN_DISK_GIB = 40

USE_COLOR = sys.stdout.isatty() and not os.environ.get("NO_COLOR")


def _c(code: str, text: str) -> str:
    return f"\033[{code}m{text}\033[0m" if USE_COLOR else text


def log(msg: str) -> None:
    print(_c("36", "==> ") + msg, flush=True)


def ok(msg: str) -> None:
    print(_c("32", "[ok] ") + msg, flush=True)


def warn(msg: str) -> None:
    print(_c("33", "[warning] ") + msg, file=sys.stderr, flush=True)


class StepError(Exception):
    """A problem the user must fix; printed without a traceback."""


@dataclass
class IpswInfo:
    path: Path
    size: int
    version: str
    build: str
    product_types: List[str]

    @property
    def major(self) -> str:
        return self.version.split(".", 1)[0]


# ---------------------------------------------------------------------------
# Environment: the same paths lib/common.sh gives the bash scripts.
# ---------------------------------------------------------------------------
ENV_KEYS = (
    "PROJECT_ROOT", "BUILD_DIR", "DATA_DIR", "REIMS_CTL", "REIMS_RESTORE", "XDG_DATA_HOME",
    "XDG_CACHE_HOME", "REIMS_CTL_CONFIG_DIR", "CARGO_INSTALL_ROOT", "PATH",
)


def load_env() -> Dict[str, str]:
    """Source lib/common.sh in bash and return its settings (single source of truth)."""
    script = f'source "{COMMON_SH}" >/dev/null; ' + "; ".join(
        f'printf "%s\\0%s\\0" {k} "${{{k}}}"' for k in ENV_KEYS
    )
    try:
        out = subprocess.run(["bash", "-c", script], check=True, capture_output=True).stdout
    except (OSError, subprocess.CalledProcessError) as exc:
        raise StepError(f"could not read {COMMON_SH}: {exc}") from exc
    parts = out.decode("utf-8", "replace").split("\0")
    values = dict(zip(parts[0::2], parts[1::2]))
    env = dict(os.environ)
    env.update({k: v for k, v in values.items() if k in ENV_KEYS})
    return env


# ---------------------------------------------------------------------------
# IPSW validation (pure Python, no third-party modules)
# ---------------------------------------------------------------------------
def validate_ipsw(path: Path, min_bytes: int = MIN_IPSW_BYTES, allow_other_version: bool = False,
                  verify_crc: bool = False) -> IpswInfo:
    path = path.expanduser()
    if not path.exists():
        raise StepError(f"{path} does not exist")
    if not path.is_file():
        raise StepError(f"{path} is not a file")
    if path.suffix.lower() != ".ipsw":
        warn(f"{path.name} does not end in .ipsw; checking its contents anyway")
    size = path.stat().st_size
    if size < min_bytes:
        raise StepError(
            f"{path.name} is {size / 1024**3:.1f} GiB; a macOS restore IPSW is 15-20 GiB. "
            "It is probably an incomplete download: download it again."
        )
    if not zipfile.is_zipfile(path):
        raise StepError(f"{path.name} is not a ZIP archive: the download is damaged or it is not an IPSW")
    try:
        with zipfile.ZipFile(path) as zf:
            names = set(zf.namelist())
            if "BuildManifest.plist" not in names:
                raise StepError(f"{path.name} has no BuildManifest.plist: it is not a restore IPSW")
            manifest = plistlib.loads(zf.read("BuildManifest.plist"))
            if verify_crc:
                log("checking the CRC of every member (reads the whole file; takes minutes)")
                bad = zf.testzip()
                if bad:
                    raise StepError(f"{path.name} is damaged: {bad} fails its CRC")
    except (zipfile.BadZipFile, OSError, plistlib.InvalidFileException, ValueError) as exc:
        raise StepError(f"{path.name} cannot be read as an IPSW: {exc}") from exc

    version = str(manifest.get("ProductVersion", "")).strip()
    build = str(manifest.get("ProductBuildVersion", "")).strip()
    product_types = [str(t) for t in manifest.get("SupportedProductTypes", [])]
    if not version:
        raise StepError(f"{path.name}'s BuildManifest.plist names no ProductVersion")
    if VM_PRODUCT_TYPE not in product_types:
        shown = ", ".join(product_types[:6]) or "none"
        raise StepError(
            f"{path.name} does not support {VM_PRODUCT_TYPE} (it lists: {shown}). Use a "
            "'UniversalMac_<version>_<build>_Restore.ipsw', the image Apple publishes for Macs "
            "and virtual Macs, not an iPhone/iPad IPSW."
        )
    info = IpswInfo(path=path.resolve(), size=size, version=version, build=build,
                    product_types=product_types)
    if info.major != TARGET_MAJOR:
        msg = f"{path.name} is macOS {version} ({build}), not macOS {TARGET_MAJOR}"
        if not allow_other_version:
            raise StepError(msg + ". Pass --allow-other-version to restore it anyway (macOS 14 or later).")
        try:
            if int(info.major) < 14:
                raise StepError(msg + "; reims-restore needs macOS 14 or later")
        except ValueError:
            raise StepError(f"{path.name} has an unreadable ProductVersion {version!r}")
        warn(msg + "; continuing because of --allow-other-version")
    return info


# ---------------------------------------------------------------------------
# Helpers around reims-ctl / reims-restore
# ---------------------------------------------------------------------------
def run(cmd: List[str], env: Dict[str, str], capture: bool = False) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(cmd, env=env, check=True, text=True,
                              capture_output=capture)
    except FileNotFoundError as exc:
        raise StepError(f"{cmd[0]} is missing: run ./2_build_emulator.sh first") from exc
    except subprocess.CalledProcessError as exc:
        detail = (exc.stderr or exc.stdout or "").strip() if capture else ""
        raise StepError(f"{' '.join(cmd[:3])} ... failed (exit {exc.returncode}) {detail}") from exc


def existing_vms(env: Dict[str, str]) -> List[dict]:
    res = run([env["REIMS_CTL"], "list", "--json"], env, capture=True)
    try:
        data = json.loads(res.stdout or "[]")
    except json.JSONDecodeError:
        return []
    return data if isinstance(data, list) else data.get("vms", [])


def free_gib(path: Path) -> int:
    path.mkdir(parents=True, exist_ok=True)
    return shutil.disk_usage(path).free // 1024**3


def ask(prompt: str, default: Optional[str] = None) -> str:
    suffix = f" [{default}]" if default else ""
    answer = input(f"{prompt}{suffix}: ").strip()
    return answer or (default or "")


def clean_path(text: str) -> str:
    """Accept paths pasted or dragged into a terminal: quotes and escaped spaces."""
    text = text.strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in "'\"":
        text = text[1:-1]
    return text.replace("\\ ", " ")


def download_latest(env: Dict[str, str]) -> Path:
    cache = Path(env["DATA_DIR"]) / "reims-ctl" / "ipsw"
    if free_gib(cache) < 25:
        raise StepError(f"downloading needs ~20 GiB free in {cache}; only {free_gib(cache)} GiB are free")
    log("downloading the current macOS IPSW from Apple (about 20 GB; an interrupted download resumes)")
    res = subprocess.run([env["REIMS_RESTORE"], "download", "latest", "--cache", str(cache)],
                         env=env, text=True, stdout=subprocess.PIPE)
    if res.returncode != 0:
        raise StepError("the IPSW download failed; run this again to resume it")
    lines = [ln.strip() for ln in (res.stdout or "").splitlines() if ln.strip()]
    if not lines or not Path(lines[-1]).is_file():
        raise StepError(f"reims-restore did not print the downloaded IPSW's path: {res.stdout!r}")
    return Path(lines[-1])


# ---------------------------------------------------------------------------
# Main flow
# ---------------------------------------------------------------------------
def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="Validate a macOS 27 IPSW and create the VM from it (step 3 of 4).")
    p.add_argument("--ipsw", help="path to UniversalMac_27.x_..._Restore.ipsw, or 'latest' to download it")
    p.add_argument("--name", help=f"VM name (default {DEFAULT_NAME})")
    p.add_argument("--disk-gib", type=int, help=f"virtual disk size in GiB (default {DEFAULT_DISK_GIB}, sparse)")
    p.add_argument("--yes", "-y", action="store_true", help="do not ask for confirmation")
    p.add_argument("--validate-only", action="store_true", help="only validate the IPSW")
    p.add_argument("--allow-other-version", action="store_true",
                   help="accept an IPSW of macOS 14-26 instead of 27")
    p.add_argument("--verify-crc", action="store_true",
                   help="also check every member's CRC (reads all ~20 GB)")
    return p.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    interactive = sys.stdin.isatty() and not args.yes
    env = load_env()
    reims_ctl, reims_restore = Path(env["REIMS_CTL"]), Path(env["REIMS_RESTORE"])
    have_tools = reims_ctl.is_file() and reims_restore.is_file()
    if not have_tools and not args.validate_only:
        raise StepError("reims-ctl/reims-restore are not built yet: run ./2_build_emulator.sh first")

    # 1. The IPSW
    ipsw_arg = args.ipsw
    if not ipsw_arg:
        if not interactive:
            raise StepError("give --ipsw PATH (or --ipsw latest)")
        print("Download the macOS 27 IPSW from Apple (file UniversalMac_27.x_<build>_Restore.ipsw),")
        print("or type 'latest' to let reims-restore download the current release.")
        ipsw_arg = clean_path(ask("Path to the macOS 27 .ipsw"))
        if not ipsw_arg:
            raise StepError("no IPSW given")
    if ipsw_arg == "latest":
        if not have_tools:
            raise StepError("'latest' needs reims-restore: run ./2_build_emulator.sh first")
        ipsw_path = download_latest(env)
    else:
        ipsw_path = Path(clean_path(ipsw_arg))

    log(f"validating {ipsw_path}")
    info = validate_ipsw(ipsw_path, allow_other_version=args.allow_other_version,
                         verify_crc=args.verify_crc)
    ok(f"macOS {info.version} ({info.build}), {info.size / 1024**3:.1f} GiB, supports {VM_PRODUCT_TYPE}")
    if have_tools:
        log("reims-restore inspect (build identities, image formats, encryption)")
        run([str(reims_restore), "inspect", str(info.path)], env)
        ok("reims-restore can read this IPSW")
    else:
        warn("reims-restore is not built yet; only the basic checks ran")
    if args.validate_only:
        return 0

    # 2. VM name and disk size
    vms = existing_vms(env)
    taken = {str(v.get("name")) for v in vms if isinstance(v, dict)}
    name = args.name or (ask("VM name", DEFAULT_NAME) if interactive else DEFAULT_NAME)
    if not name.replace("-", "").replace("_", "").isalnum():
        raise StepError(f"VM name {name!r}: use letters, digits, '-' and '_' only")
    if name in taken:
        raise StepError(f"a VM named {name!r} already exists: start it with ./4_launch_vm.sh {name}, "
                        f"or delete it with: {reims_ctl} delete {name}")
    disk = args.disk_gib
    if disk is None:
        disk = int(ask("Virtual disk size in GiB", str(DEFAULT_DISK_GIB))) if interactive else DEFAULT_DISK_GIB
    if disk < MIN_DISK_GIB:
        raise StepError(f"{disk} GiB is too small; macOS 27 needs at least {MIN_DISK_GIB} GiB")
    vm_root = Path(env["DATA_DIR"]) / "reims-ctl" / "vms"
    free = free_gib(vm_root)
    if free < 30:
        raise StepError(f"only {free} GiB free in {vm_root}; the restore alone writes ~20 GiB")
    if free < disk:
        warn(f"the disk is sparse, but it can grow to {disk} GiB and only {free} GiB are free")

    print()
    print(f"  IPSW : {info.path} (macOS {info.version}, {info.build})")
    print(f"  VM   : {name}  ->  {vm_root / name}")
    print(f"  Disk : {disk} GiB (sparse raw image; grows as the guest writes)")
    print()
    if interactive and ask("Restore macOS onto this new VM now? (y/N)", "n").lower()[:1] not in ("y", "s"):
        print("Nothing was changed.")
        return 1

    # 3. Restore (reims-ctl drives reims-restore and records the VM)
    log("restoring macOS (decrypting and writing the system; 10-40 minutes)")
    run([str(reims_ctl), "create", name, "--ipsw", str(info.path), "--disk-size", f"{disk}G",
         "--logs", "true"], env)
    (Path(env["DATA_DIR"]) / "default-vm").write_text(name + "\n", encoding="utf-8")
    ok(f"VM {name!r} created")
    print()
    print("Next: ./4_launch_vm.sh " + name)
    print("  The first start runs macOS's first boot, which creates its Data volume and resets")
    print("  the VM; 4_launch_vm.sh detects that, runs `reims-restore finish-eacs` and starts")
    print("  the VM again into Setup Assistant.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except StepError as err:
        print(_c("31", "[error] ") + str(err), file=sys.stderr)
        sys.exit(1)
    except KeyboardInterrupt:
        print("\ninterrupted", file=sys.stderr)
        sys.exit(130)
