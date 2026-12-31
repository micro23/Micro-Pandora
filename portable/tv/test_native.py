"""Offline ABI and alignment regressions for the three TV packages."""
from io import BytesIO
import struct
import unittest
from zipfile import ZipFile

from verify_native import ARM, ASSETS, check_elf, verify


def library(abi, alignment=None):
    kind, machine, page = ARM[abi]
    data = bytearray(128)
    data[:6] = b"\x7fELF" + bytes((kind, 1))
    struct.pack_into("<H", data, 18, machine)
    if kind == 2:
        struct.pack_into("<Q", data, 32, 64)
        struct.pack_into("<HH", data, 54, 56, 1)
        struct.pack_into("<IIQQQQQQ", data, 64, 1, 0, 0, 0, 0, 0, 0, alignment or page)
    else:
        struct.pack_into("<I", data, 28, 64)
        struct.pack_into("<HH", data, 42, 32, 1)
        struct.pack_into("<IIIIIIII", data, 64, 1, 0, 0, 0, 0, 0, 0, alignment or page)
    return data


def package(abis, bad_extension=False):
    apk = BytesIO()
    with ZipFile(apk, "w") as archive:
        for abi in abis:
            for name in ("libpython3.11.so", "libchaquopy_java.so"):
                archive.writestr(f"lib/{abi}/{name}", library(abi))
            archive.writestr(f"{ASSETS}bootstrap-native/{abi}/java/chaquopy.so", library(abi))
            modules = BytesIO()
            with ZipFile(modules, "w") as extensions:
                extensions.writestr("math.so", library(abi, 4096 if bad_extension else None))
            archive.writestr(f"{ASSETS}stdlib-{abi}.imy", modules.getvalue())
    return apk


class NativeRuntime(unittest.TestCase):
    def test_exact_splits(self):
        verify(package(ARM), "tv")
        for abi in ARM:
            verify(package([abi]), abi)
            with self.assertRaises(ValueError):
                verify(package([abi]), "tv")
            with self.assertRaises(ValueError):
                verify(package(ARM), abi)

    def test_reject_4k_arm64_extension_inside_python_archive(self):
        with self.assertRaisesRegex(ValueError, "math.so"):
            verify(package(ARM, bad_extension=True), "tv")

    def test_reject_wrong_cpu_and_misaligned_virtual_address(self):
        with self.assertRaises(ValueError):
            check_elf(library("armeabi-v7a"), "arm64-v8a", "wrong.so")
        data = library("arm64-v8a")
        struct.pack_into("<Q", data, 80, 4096)
        with self.assertRaises(ValueError):
            check_elf(data, "arm64-v8a", "unaligned.so")
