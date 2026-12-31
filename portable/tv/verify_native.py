"""Check the packaged ARM runtime, including Python extensions loaded from assets."""
from io import BytesIO
import struct
import sys
from zipfile import ZipFile


ARM = {"armeabi-v7a": (1, 40, 4096), "arm64-v8a": (2, 183, 16384)}
ASSETS = "assets/chaquopy/"


def check_elf(data, abi, name):
    elf_class, machine, page = ARM[abi]
    if (len(data) < 64 or data[:6] != b"\x7fELF" + bytes((elf_class, 1))
            or struct.unpack_from("<H", data, 18)[0] != machine):
        raise ValueError(f"{name} is not a little-endian {abi} library")
    if elf_class == 2:
        offset = struct.unpack_from("<Q", data, 32)[0]
        stride, count = struct.unpack_from("<HH", data, 54)
        header = struct.Struct("<IIQQQQQQ")
    else:
        offset = struct.unpack_from("<I", data, 28)[0]
        stride, count = struct.unpack_from("<HH", data, 42)
        header = struct.Struct("<IIIIIIII")
    if stride < header.size or offset + count * stride > len(data):
        raise ValueError(f"Malformed ELF program table in {name}")
    found = False
    for index in range(count):
        entry = header.unpack_from(data, offset + stride * index)
        if entry[0] != 1:  # PT_LOAD
            continue
        found = True
        file_offset, address = entry[2:4] if elf_class == 2 else entry[1:3]
        if entry[-1] < page or (address - file_offset) % page:
            raise ValueError(f"{name} does not support {page}-byte pages")
    if not found:
        raise ValueError(f"No loadable segments in {name}")


def verify(apk, target):
    expected = set(ARM) if target == "tv" else {target}
    with ZipFile(apk) as archive:
        paths = set(archive.namelist())
        for prefix in ("lib/", ASSETS + "bootstrap-native/"):
            actual = {p[len(prefix):].split("/")[0] for p in paths
                      if p.startswith(prefix) and p.endswith(".so")}
            if actual != expected:
                raise ValueError(f"{prefix} contains {actual}, expected {expected}")
        for abi in sorted(expected):
            lib = f"lib/{abi}/"
            bootstrap = f"{ASSETS}bootstrap-native/{abi}/"
            files = {p for p in paths if p.startswith((lib, bootstrap)) and p.endswith(".so")}
            required = {lib + "libpython3.11.so", lib + "libchaquopy_java.so", bootstrap + "java/chaquopy.so"}
            if not required <= files:
                raise ValueError(f"Missing runtime libraries: {required - files}")
            for path in files:
                check_elf(archive.read(path), abi, path)
            with ZipFile(BytesIO(archive.read(f"{ASSETS}stdlib-{abi}.imy"))) as modules:
                extensions = [p for p in modules.namelist() if p.endswith(".so")]
                if not extensions:
                    raise ValueError(f"Missing {abi} standard library extensions")
                for name in extensions:
                    check_elf(modules.read(name), abi, name)
            print(f"{abi} verified {len(files) + len(extensions)} native libraries")


if __name__ == "__main__":
    verify(*sys.argv[1:])
