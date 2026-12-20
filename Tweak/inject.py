#!/usr/bin/env python3
"""Inject SideScrollTweak.dylib into a decrypted IPA.

Usage: inject.py <input.ipa> <SideScrollTweak.dylib> <output.ipa>

Copies the dylib into the app's Frameworks folder, adds an LC_LOAD_DYLIB command
to the main executable, and sets NSCameraUsageDescription. The result is unsigned:
sign it with your sideloading tool.
"""
import plistlib
import shutil
import stat
import struct
import sys
import tempfile
import zipfile
from pathlib import Path

CAMERA_TEXT = "Camera Control scrolls the page. No images are captured."

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABF
CPU_TYPE_ARM64 = 0x0100000C
LC_SEGMENT_64 = 0x19
LC_CODE_SIGNATURE = 0x1D
LC_ENCRYPTION_INFO_64 = 0x2C
LOAD_COMMANDS = {0xC, 0x80000018, 0x8000001F, 0x80000023}  # load, weak, reexport, upward
S_ZEROFILL_TYPES = {0x1, 0xC, 0x12}  # zerofill, gb_zerofill, thread_local_zerofill


def fail(message):
    sys.exit(f"error: {message}")


def patch_slice(data, base, load_path):
    magic, _, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from("<8I", data, base)
    if magic != MH_MAGIC_64:
        fail("only 64-bit little-endian Mach-O slices are supported")
    header = 32
    commands = []
    first_data = None
    offset = base + header
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<2I", data, offset)
        body = bytes(data[offset : offset + size])
        if cmd == LC_ENCRYPTION_INFO_64 and struct.unpack_from("<I", body, 16)[0] != 0:
            fail("the executable is still App Store encrypted (cryptid != 0); decrypt it first")
        if cmd in LOAD_COMMANDS:
            name_offset = struct.unpack_from("<I", body, 8)[0]
            if body[name_offset:].split(b"\0", 1)[0] == load_path:
                return False
        if cmd == LC_SEGMENT_64:
            nsects = struct.unpack_from("<I", body, 64)[0]
            for index in range(nsects):
                section = 72 + index * 80
                sect_offset, = struct.unpack_from("<I", body, section + 48)
                flags, = struct.unpack_from("<I", body, section + 64)
                size_bytes, = struct.unpack_from("<Q", body, section + 40)
                if sect_offset and size_bytes and (flags & 0xFF) not in S_ZEROFILL_TYPES:
                    first_data = sect_offset if first_data is None else min(first_data, sect_offset)
        commands.append((cmd, body))
        offset += size

    name = load_path + b"\0"
    cmdsize = (24 + len(name) + 7) // 8 * 8
    dylib = struct.pack("<6I", 0xC, cmdsize, 24, 2, 0, 0) + name
    dylib += b"\0" * (cmdsize - len(dylib))

    end = header + sizeofcmds + cmdsize
    if first_data is None or end > first_data:
        fail(f"not enough free space after the load commands ({cmdsize} bytes needed)")

    # Keep LC_CODE_SIGNATURE last, where signing tools expect it.
    at = next((i for i, (cmd, _) in enumerate(commands) if cmd == LC_CODE_SIGNATURE), len(commands))
    commands.insert(at, (0xC, dylib))
    blob = b"".join(body for _, body in commands)
    data[base + header : base + header + len(blob)] = blob
    struct.pack_into("<2I", data, base + 16, ncmds + 1, sizeofcmds + cmdsize)
    return True


def patch_binary(path, load_path):
    data = bytearray(path.read_bytes())
    magic, = struct.unpack_from(">I", data, 0)
    patched = False
    if magic in (FAT_MAGIC, FAT_MAGIC_64):
        count, = struct.unpack_from(">I", data, 4)
        found = False
        for index in range(count):
            if magic == FAT_MAGIC:
                cpu, _, offset, _, _ = struct.unpack_from(">5I", data, 8 + index * 20)
            else:
                cpu, _, offset, _, _, _ = struct.unpack_from(">2I2Q2I", data, 8 + index * 32)
            if cpu == CPU_TYPE_ARM64:
                found = True
                patched |= patch_slice(data, offset, load_path)
        if not found:
            fail("no arm64 slice in the executable")
    else:
        if struct.unpack_from("<I", data, 4)[0] != CPU_TYPE_ARM64:
            fail("the executable is not arm64")
        patched = patch_slice(data, 0, load_path)
    path.write_bytes(data)
    return patched


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    source, dylib, output = (Path(arg).resolve() for arg in sys.argv[1:])
    with tempfile.TemporaryDirectory() as work:
        work = Path(work).resolve()
        with zipfile.ZipFile(source) as archive:
            for member in archive.infolist():
                target = (work / member.filename).resolve()
                if not target.is_relative_to(work):
                    fail(f"unsafe path in IPA: {member.filename}")
            # zipfile ignores Unix modes and symlinks; restore both so executables still run.
            for member in archive.infolist():
                mode = member.external_attr >> 16
                target = work / member.filename
                if stat.S_ISLNK(mode):
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.symlink_to(archive.read(member).decode())
                    continue
                archive.extract(member, work)
                if mode & 0o777 and not member.is_dir():
                    target.chmod(mode & 0o777)
        apps = [p for p in (work / "Payload").glob("*.app") if not p.name.startswith("._")]
        if len(apps) != 1:
            fail("expected exactly one Payload/*.app in the IPA")
        app = apps[0]

        info_path = app / "Info.plist"
        info = plistlib.loads(info_path.read_bytes())
        executable = app / info["CFBundleExecutable"]
        load_path = f"@executable_path/Frameworks/{dylib.name}".encode()
        added = patch_binary(executable, load_path)

        frameworks = app / "Frameworks"
        frameworks.mkdir(exist_ok=True)
        shutil.copy2(dylib, frameworks / dylib.name)

        if "NSCameraUsageDescription" not in info:
            info["NSCameraUsageDescription"] = CAMERA_TEXT
        info_path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))

        # The original signature no longer matches; the sideloading tool re-signs.
        shutil.rmtree(app / "_CodeSignature", ignore_errors=True)
        shutil.rmtree(app / "SC_Info", ignore_errors=True)

        output.unlink(missing_ok=True)
        with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as archive:
            for path in sorted(work.rglob("*")):
                relative = path.relative_to(work)
                if path.is_symlink():
                    entry = zipfile.ZipInfo(str(relative))
                    entry.external_attr = (0o120777 << 16)
                    archive.writestr(entry, str(path.readlink()))
                elif path.is_file():
                    archive.write(path, relative)
    state = "added" if added else "already present"
    print(f"{info.get('CFBundleIdentifier', app.name)}: load command {state}")
    print(f"Wrote {output}")


if __name__ == "__main__":
    main()
