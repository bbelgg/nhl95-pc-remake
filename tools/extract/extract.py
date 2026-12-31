#!/usr/bin/env python3
#
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 NHL95PC contributors
#
# This file is part of the NHL95PC extraction tools and is distributed under
# the GNU General Public License, version 2 (GPL-2.0-only). See COPYING.
#
# Orchestrates the extraction of the two EA-derived data files the Godot port
# needs from a user's own HOCKEY.EXE:
#
#     data/exe_data.bin   (via extract_exe_data.py)
#     data/tables.json    (via extract_tables.py)
#
#   python3 tools/extract/extract.py --exe <HOCKEY.EXE> [--out-dir data] [--verify]
#
# Both outputs are deterministic for a given HOCKEY.EXE release, so with
# --verify the script also compares their SHA-256 against the known reference
# digests of the original 1.13 MB North-American HOCKEY.EXE
# (da6efc206b01181c3f4a01a1e02d5e4a1a14be937463224e2fccc1a3e099b1b6). A
# different language release / patch produces different (but still valid) files;
# pass --no-verify to skip the comparison in that case.
#
# This script never reads or writes anything at game runtime; it is a one-shot
# setup tool. The original game files and the generated outputs stay local and
# are not distributed.
#

import argparse
import hashlib
import json
import os
import shutil
import struct
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import extract_exe_data  # noqa: E402
import extract_tables  # noqa: E402

# Known-good SHA-256 of the two generated files for the reference HOCKEY.EXE.
REFERENCE_EXE_SHA256 = "da6efc206b01181c3f4a01a1e02d5e4a1a14be937463224e2fccc1a3e099b1b6"
REFERENCE_OUTPUTS = {
    "exe_data.bin": "8d4273ffb325586654a6e9e83585877223066d1555912e866e5fec7631007e22",
    "tables.json": "ff4200491f7320c6ede0677043cd5ea6b93e6fc1873931a5c642bf96535ad88d",
}

NHLD_HEADER = struct.Struct("<4sIIII")


class OutputPublishError(Exception):
    def __init__(self, message, preserved_temp_dir=None):
        super().__init__(message)
        self.preserved_temp_dir = preserved_temp_dir


class OutputValidationError(Exception):
    pass


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def validate_nhld(path):
    with open(path, "rb") as f:
        header = f.read(NHLD_HEADER.size)
        if len(header) != NHLD_HEADER.size:
            raise OutputValidationError("exe_data.bin has a truncated NHLD header")
        magic, object_count, base, virtual_size, stored_size = NHLD_HEADER.unpack(header)
        f.seek(0, os.SEEK_END)
        file_size = f.tell()

    if magic != b"NHLD":
        raise OutputValidationError("exe_data.bin does not have an NHLD header")
    if object_count != 1:
        raise OutputValidationError(
            f"exe_data.bin has {object_count} NHLD objects (expected 1)")
    if base != extract_exe_data.DEFAULT_DATA_BASE:
        raise OutputValidationError(
            f"exe_data.bin base is 0x{base:x} (expected 0x{extract_exe_data.DEFAULT_DATA_BASE:x})")
    if virtual_size <= 0 or stored_size <= 0 or stored_size > virtual_size:
        raise OutputValidationError("exe_data.bin has invalid NHLD sizes")
    if file_size != 20 + stored_size:
        raise OutputValidationError(
            f"exe_data.bin size is {file_size} bytes (expected {20 + stored_size})")


def validate_staged_outputs(staged_exe_data, staged_tables):
    for path in (staged_exe_data, staged_tables):
        if not os.path.isfile(path) or os.path.getsize(path) == 0:
            raise OutputValidationError(f"staged output is missing or empty: {path}")

    validate_nhld(staged_exe_data)

    try:
        with open(staged_tables, encoding="utf-8") as f:
            tables = json.load(f)
    except (OSError, json.JSONDecodeError) as e:
        raise OutputValidationError(f"invalid staged tables.json: {e}") from e
    if not isinstance(tables, dict):
        raise OutputValidationError("staged tables.json does not contain an object")
    try:
        extract_tables.validate_tables(tables)
    except extract_tables.TableExtractionError as e:
        raise OutputValidationError(f"invalid staged tables.json: {e}") from e


def publish_outputs(staged_paths, final_paths, temp_dir):
    backups = {}
    replaced = []

    try:
        for staged_path, final_path in zip(staged_paths, final_paths):
            if os.path.lexists(final_path):
                backup_path = os.path.join(
                    temp_dir, os.path.basename(final_path) + ".old")
                if os.path.lexists(backup_path):
                    os.unlink(backup_path)
                try:
                    os.link(final_path, backup_path)
                except OSError:
                    shutil.copy2(final_path, backup_path)
                backups[final_path] = backup_path
            os.replace(staged_path, final_path)
            replaced.append(final_path)
    except OSError as e:
        rollback_errors = []
        for final_path in reversed(replaced):
            try:
                if final_path in backups:
                    os.replace(backups[final_path], final_path)
                else:
                    os.unlink(final_path)
            except OSError as rollback_error:
                rollback_errors.append(f"{final_path}: {rollback_error}")

        if rollback_errors:
            raise OutputPublishError(
                f"failed to publish outputs: {e}; rollback failed: "
                + "; ".join(rollback_errors)
                + f"; old outputs are preserved in {temp_dir}",
                preserved_temp_dir=temp_dir,
            ) from e
        raise OutputPublishError(str(e)) from e


def cleanup_temp_dir(path):
    try:
        shutil.rmtree(path)
    except OSError as e:
        print(f"WARNING: unable to remove temporary directory {path}: {e}",
              file=sys.stderr)


def main(argv=None):
    here = os.path.dirname(os.path.abspath(__file__))
    default_map = os.path.join(here, "hockey.json")

    ap = argparse.ArgumentParser(
        description="Generate data/exe_data.bin and data/tables.json from HOCKEY.EXE.")
    ap.add_argument("--exe", required=True, help="path to the original HOCKEY.EXE")
    ap.add_argument("--out-dir", default="data",
                    help="directory the generated files are written to (default: data)")
    ap.add_argument("--map", default=default_map,
                    help="callback name map; default: the compact hockey.json beside this script")
    ap.add_argument("--verify", dest="verify", action="store_true", default=True,
                    help="verify the generated SHA-256 digests against the reference "
                         "HOCKEY.EXE release (default)")
    ap.add_argument("--no-verify", dest="verify", action="store_false",
                    help="skip the reference digest comparison")
    args = ap.parse_args(argv)

    if sys.version_info < (3, 8):
        print("ERROR: Python 3.8 or newer is required.", file=sys.stderr)
        return 1

    exe = os.path.abspath(args.exe)
    out_dir = os.path.abspath(args.out_dir)
    map_path = os.path.abspath(args.map)

    if not os.path.isfile(exe):
        print(f"ERROR: HOCKEY.EXE not found: {exe}", file=sys.stderr)
        return 1
    if not os.path.isfile(map_path):
        print(f"ERROR: callback map not found: {map_path}", file=sys.stderr)
        return 1

    actual_exe_sha = sha256_of(exe)
    print(f"HOCKEY.EXE: {exe}")
    print(f"  sha256 {actual_exe_sha}")
    if args.verify and actual_exe_sha != REFERENCE_EXE_SHA256:
        print(f"  NOTE: this is not the reference HOCKEY.EXE (expected {REFERENCE_EXE_SHA256}).")
        print("        Extraction will still run, but the outputs are not expected to "
              "match the reference digests.")

    try:
        os.makedirs(out_dir, exist_ok=True)
    except OSError as e:
        print(f"ERROR: unable to create output directory {out_dir}: {e}", file=sys.stderr)
        return 1

    temp_dir = None
    try:
        temp_dir = tempfile.mkdtemp(prefix=".extract-", dir=out_dir)
    except OSError as e:
        print(f"ERROR: unable to create temporary staging directory in {out_dir}: {e}",
              file=sys.stderr)
        return 1

    # The staging directory must be removed on every exit path. The single exception is a
    # publish failure whose rollback itself failed: there OutputPublishError carries a
    # preserved staging directory holding the old outputs for manual recovery, so cleanup
    # is deliberately skipped. try/finally guarantees cleanup even if an unexpected
    # exception escapes extraction, validation, or publication; such an exception is
    # re-raised rather than swallowed.
    keep_temp_dir = False
    try:
        staged_exe_data = os.path.join(temp_dir, "exe_data.bin")
        staged_tables = os.path.join(temp_dir, "tables.json")
        staged_paths = (staged_exe_data, staged_tables)
        final_paths = (
            os.path.join(out_dir, "exe_data.bin"),
            os.path.join(out_dir, "tables.json"),
        )

        print("\n[1/2] Extracting executable data into temporary staging")
        result = extract_exe_data.main(
            [exe, staged_exe_data, "--data-base", hex(extract_exe_data.DEFAULT_DATA_BASE)])
        if result != 0:
            return result

        print("\n[2/2] Extracting static tables into temporary staging")
        result = extract_tables.main([exe, staged_tables, "--map", map_path])
        if result != 0:
            return result

        try:
            validate_staged_outputs(staged_exe_data, staged_tables)
            actual = {
                name: sha256_of(path)
                for name, path in zip(REFERENCE_OUTPUTS, staged_paths)
            }
            print("\nStaged outputs:")
            bad = []
            for name, path in zip(REFERENCE_OUTPUTS, staged_paths):
                print(f"  {name}: {actual[name]}")
                if args.verify:
                    expected = REFERENCE_OUTPUTS[name]
                    match = "OK" if actual[name] == expected else "MISMATCH"
                    print(f"    reference {expected} [{match}]")
                    if actual[name] != expected:
                        bad.append(name)
            if bad:
                raise OutputValidationError(
                    "verification FAILED for: " + ", ".join(bad))
            if not args.verify:
                print("    reference digest comparison skipped")

            print("\nPublishing verified outputs")
            publish_outputs(staged_paths, final_paths, temp_dir)
        except (OutputValidationError, OutputPublishError) as e:
            print(f"ERROR: {e}", file=sys.stderr)
            if isinstance(e, OutputPublishError) and e.preserved_temp_dir:
                keep_temp_dir = True
                print(f"ERROR: temporary staging directory preserved: {e.preserved_temp_dir}",
                      file=sys.stderr)
            return 1

        print("\nGenerated files:")
        for name in REFERENCE_OUTPUTS:
            final_path = os.path.join(out_dir, name)
            actual_final = sha256_of(final_path)
            print(f"  {name}: {actual_final}")
            if args.verify:
                print(f"    reference {REFERENCE_OUTPUTS[name]} "
                      f"[{'OK' if actual_final == REFERENCE_OUTPUTS[name] else 'MISMATCH'}]")

        if args.verify:
            print("\nRESULT: OK - both outputs match the reference digests.")
        else:
            print("\nRESULT: OK - outputs generated (reference verification skipped).")
        return 0
    finally:
        if not keep_temp_dir:
            cleanup_temp_dir(temp_dir)


if __name__ == "__main__":
    sys.exit(main())
