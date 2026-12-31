#!/usr/bin/env python3
#
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 StaticEck and NHL95PC contributors
#
# This file is part of the NHL95PC extraction tools and is distributed under
# the GNU General Public License, version 2 (GPL-2.0-only). See COPYING.
#
# Developed for the NHL95PC Godot port. The LE parsing is provided by le.py,
# which was developed by StaticEck with Claude assistance inside a checkout of
# the mzretools project by neuviemeporte. This licence covers the extraction
# tooling only; it does not apply to EA's original game files or to any data
# derived from them.
#
# Extracts the data object of HOCKEY.EXE (the LE image behind the DOS/4GW stub)
# into the NHLD container format consumed by loaders/Exe.gd.
#
#   extract_exe_data.py <HOCKEY.EXE> <exe_data.bin> [--data-base 0xC0000]
#
# Steps:
#   1. le.py locates the bound MZ stub and the LE header behind it (the game's
#      LE header sits at file offset 0x28fec, behind the stub at 0x26654) and
#      reads the object table and fixup records.
#   2. All internal fixups are applied, producing a flat memory image in which
#      code/data references hold their linear addresses.
#   3. The data object (base 0xc0000 by default) is selected; its full
#      virtual-size image is taken.
#   4. Trailing BSS zero bytes are stripped (the game's data object has a
#      virtual size of 0x3ab90 but only 0x18b67 bytes of initialised data).
#   5. The NHLD container is written:
#         "NHLD", u32 object_count = 1, then per object:
#         u32 base, u32 virtual_size, u32 stored_size, stored bytes.
#
# Unlike the executable itself, the output does not depend on the load base, so
# the result is byte-identical for every copy of a given HOCKEY.EXE release.
#

import argparse
import os
import struct
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from le import LEError, LEExecutable, OBJ_WRITABLE  # noqa: E402

NHLD_MAGIC = b"NHLD"

# Base address of the initialised data object of HOCKEY.EXE ("data2").
DEFAULT_DATA_BASE = 0xC0000


def build_nhld(le, data_base):
    """Return the NHLD container bytes for the object at data_base."""
    obj = None
    for o in le.objects:
        if o.base == data_base:
            obj = o
            break
    if obj is None:
        bases = ", ".join("0x%x" % o.base for o in le.objects)
        raise LEError(
            f"no object at base 0x{data_base:x} in {le.path} "
            f"(objects: {bases}). This does not look like the expected "
            "HOCKEY.EXE data layout."
        )
    if not obj.flags & OBJ_WRITABLE:
        raise LEError(
            f"object at base 0x{obj.base:x} is not a writable data object "
            f"(flags 0x{obj.flags:x})"
        )
    if obj.vsize <= 0:
        raise LEError(f"object at base 0x{obj.base:x} has an invalid virtual size {obj.vsize}")
    if len(obj.data) != obj.vsize:
        raise LEError(
            f"object at 0x{obj.base:x} loaded {len(obj.data)} bytes, "
            f"expected virtual size 0x{obj.vsize:x}."
        )

    # Strip the trailing BSS (uninitialised) zero bytes.
    end = len(data := obj.data)
    while end > 0 and data[end - 1] == 0:
        end -= 1
    stored = bytes(data[:end])
    if end == 0:
        raise LEError(
            f"the data object at 0x{obj.base:x} is entirely zero; "
            "fixups may have failed or this is not HOCKEY.EXE."
        )

    buf = bytearray()
    buf += NHLD_MAGIC
    buf += struct.pack("<I", 1)
    buf += struct.pack("<III", obj.base, obj.vsize, len(stored))
    buf += stored
    blob = bytes(buf)
    validate_nhld(blob, obj, len(stored))
    return blob, obj


def validate_nhld(blob, obj, stored_size):
    if len(blob) < 20 or blob[:4] != NHLD_MAGIC:
        raise LEError("internal error: generated NHLD container has an invalid header")
    object_count = struct.unpack_from("<I", blob, 4)[0]
    base, vsize, stored = struct.unpack_from("<III", blob, 8)
    if object_count != 1 or base != obj.base or vsize != obj.vsize or stored != stored_size:
        raise LEError("internal error: generated NHLD container has inconsistent fields")
    if stored <= 0 or stored > vsize or len(blob) != 20 + stored:
        raise LEError("internal error: generated NHLD container is incomplete")


def atomic_write(path, blob):
    out_path = os.path.abspath(path)
    out_dir = os.path.dirname(out_path) or "."
    os.makedirs(out_dir, exist_ok=True)
    fd, temp_path = tempfile.mkstemp(prefix=".exe_data.", suffix=".tmp", dir=out_dir)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(blob)
            f.flush()
            os.fsync(f.fileno())
        os.replace(temp_path, out_path)
    except BaseException:
        try:
            os.unlink(temp_path)
        except FileNotFoundError:
            pass
        raise


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Extract the data object of HOCKEY.EXE into an NHLD container.")
    ap.add_argument("exe", help="path to the original HOCKEY.EXE")
    ap.add_argument("out", help="path of the NHLD file to write (e.g. data/exe_data.bin)")
    ap.add_argument("--data-base", type=lambda s: int(s, 0), default=DEFAULT_DATA_BASE,
                    help="base address of the data object to extract "
                         f"(default: 0x{DEFAULT_DATA_BASE:x})")
    args = ap.parse_args(argv)

    if not os.path.isfile(args.exe):
        ap.error(f"executable not found: {args.exe}")

    try:
        le = LEExecutable(args.exe)
        le.apply_fixups()
        if not le.fixups:
            raise LEError(
                f"no internal fixups found in {args.exe}; this does not look like HOCKEY.EXE."
            )
        if le.fixup_errors:
            raise LEError(
                f"{le.fixup_errors} unsupported import/entry fixups in {args.exe}; "
                "the extracted image would be incomplete."
            )
        blob, obj = build_nhld(le, args.data_base)
    except LEError as e:
        print(f"ERROR: {args.exe}: {e}", file=sys.stderr)
        return 1

    try:
        atomic_write(args.out, blob)
    except OSError as e:
        print(f"ERROR: could not write {args.out}: {e}", file=sys.stderr)
        return 1

    stored_size = struct.unpack_from("<I", blob, 16)[0]
    print(f"Extracted data object of {args.exe}")
    print(f"  LE header:    0x{le.le_offset:x} (stub 0x{le.stub_offset:x})")
    print(f"  Fixups:       {len(le.fixups)} internal, {le.fixup_errors} unsupported")
    print(f"  Data object:  base 0x{obj.base:x}, virtual size 0x{obj.vsize:x}")
    print(f"  Stored size:  0x{stored_size:x} ({stored_size} bytes, BSS stripped)")
    print(f"  Output:       {args.out} ({len(blob)} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
