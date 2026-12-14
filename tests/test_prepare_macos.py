"""Unit tests for 3_prepare_macos.py: IPSW validation and helpers.

Run: python3 -m unittest discover -s tests -v
"""

import importlib.util
import plistlib
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("prepare_macos", ROOT / "3_prepare_macos.py")
prepare = importlib.util.module_from_spec(_spec)
sys.modules["prepare_macos"] = prepare
_spec.loader.exec_module(prepare)


def make_ipsw(directory: Path, version="27.2.1", build="26B131",
              types=("VirtualMac2,1", "Mac14,2"), manifest=True, name="UniversalMac_test_Restore.ipsw"):
    path = directory / name
    with zipfile.ZipFile(path, "w") as zf:
        if manifest:
            zf.writestr("BuildManifest.plist", plistlib.dumps({
                "ProductVersion": version,
                "ProductBuildVersion": build,
                "SupportedProductTypes": list(types),
                "BuildIdentities": [],
            }))
        zf.writestr("Restore.plist", plistlib.dumps({"ProductVersion": version}))
    return path


class ValidateIpswTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def validate(self, path, **kw):
        return prepare.validate_ipsw(path, min_bytes=0, **kw)

    def test_accepts_macos_27_universal_mac_ipsw(self):
        info = self.validate(make_ipsw(self.dir))
        self.assertEqual(info.version, "27.2.1")
        self.assertEqual(info.build, "26B131")
        self.assertEqual(info.major, "27")
        self.assertIn("VirtualMac2,1", info.product_types)

    def test_rejects_other_major_without_flag(self):
        with self.assertRaisesRegex(prepare.StepError, "not macOS 27"):
            self.validate(make_ipsw(self.dir, version="26.6.2", build="25G83"))

    def test_accepts_other_major_with_flag(self):
        info = self.validate(make_ipsw(self.dir, version="26.6.2"), allow_other_version=True)
        self.assertEqual(info.major, "26")

    def test_rejects_versions_reims_restore_cannot_restore(self):
        with self.assertRaisesRegex(prepare.StepError, "14 or later"):
            self.validate(make_ipsw(self.dir, version="13.6"), allow_other_version=True)

    def test_rejects_ipsw_without_virtual_mac(self):
        with self.assertRaisesRegex(prepare.StepError, "VirtualMac2,1"):
            self.validate(make_ipsw(self.dir, types=("iPhone17,1",)))

    def test_rejects_missing_manifest(self):
        with self.assertRaisesRegex(prepare.StepError, "BuildManifest"):
            self.validate(make_ipsw(self.dir, manifest=False))

    def test_rejects_non_zip(self):
        path = self.dir / "fake.ipsw"
        path.write_bytes(b"not a zip at all" * 100)
        with self.assertRaisesRegex(prepare.StepError, "not a ZIP"):
            self.validate(path)

    def test_rejects_truncated_download(self):
        path = make_ipsw(self.dir)
        with self.assertRaisesRegex(prepare.StepError, "incomplete download"):
            prepare.validate_ipsw(path)  # real 8 GiB floor

    def test_rejects_missing_file_and_directory(self):
        with self.assertRaisesRegex(prepare.StepError, "does not exist"):
            self.validate(self.dir / "missing.ipsw")
        with self.assertRaisesRegex(prepare.StepError, "not a file"):
            self.validate(self.dir)

    def test_crc_check_passes_on_intact_archive(self):
        info = self.validate(make_ipsw(self.dir), verify_crc=True)
        self.assertEqual(info.version, "27.2.1")


class HelperTests(unittest.TestCase):
    def test_clean_path_strips_quotes_and_escapes(self):
        self.assertEqual(prepare.clean_path("'/a b/c.ipsw'"), "/a b/c.ipsw")
        self.assertEqual(prepare.clean_path('"/x.ipsw"'), "/x.ipsw")
        self.assertEqual(prepare.clean_path("/a\\ b/c.ipsw "), "/a b/c.ipsw")

    def test_load_env_matches_common_sh(self):
        env = prepare.load_env()
        self.assertEqual(Path(env["PROJECT_ROOT"]), ROOT)
        self.assertEqual(Path(env["XDG_DATA_HOME"]), ROOT / "data")
        self.assertEqual(Path(env["REIMS_CTL"]), ROOT / "build" / "install" / "bin" / "reims-ctl")
        self.assertTrue(env["PATH"].startswith(str(ROOT / "build" / "install" / "bin")))


if __name__ == "__main__":
    unittest.main()
