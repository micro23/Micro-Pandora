import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile
from portable.mac_release_archive import check_layout


class MacReleaseArchiveTests(unittest.TestCase):
    def test_valid_app_only(self):
        with tempfile.TemporaryDirectory() as folder:
            archive = Path(folder) / "test.zip"
            with ZipFile(archive, "w") as bundle:
                bundle.writestr("Micro-Pandora.app/Contents/Info.plist", "fixture")
            check_layout(archive)

    def test_reject_sidecars_and_traversal(self):
        with tempfile.TemporaryDirectory() as folder:
            archive = Path(folder) / "test.zip"
            for bad in ("__MACOSX/._Micro-Pandora.app", "Micro-Pandora.app/._Info.plist",
                        "/Micro-Pandora.app/file", "Micro-Pandora.app/../file", "other/file"):
                with self.subTest(bad=bad):
                    with ZipFile(archive, "w") as bundle:
                        bundle.writestr("Micro-Pandora.app/Contents/Info.plist", "fixture")
                        bundle.writestr(bad, "bad")
                    with self.assertRaisesRegex(ValueError, "unexpected layout"):
                        check_layout(archive)
