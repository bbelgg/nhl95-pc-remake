# Extraction tools

This directory contains the small Python toolchain that turns a user's own
`HOCKEY.EXE` into the two EA-derived data files the Godot port loads at startup:

| Generated file | Consumed by | Produced by |
|---|---|---|
| `data/exe_data.bin` | `loaders/Exe.gd` | `extract_exe_data.py` |
| `data/tables.json` | `data/Tables.gd` | `extract_tables.py` |

You normally do **not** run these scripts by hand: the top-level `setup.sh`
(Linux/macOS) and `setup.ps1` (Windows) call `extract.py`, which runs both
extractors and verifies the output digests. This README documents the scripts
themselves.

These tools are only needed when (re)generating data. The game does **not**
read `HOCKEY.EXE`, `hockey.json` or any script here at runtime.

## Requirements

* Python 3.8 or newer. No third-party packages: `le.py` uses only the standard
  library (`struct`, `sys`, `argparse`).

## Usage

From the project root, with `HOCKEY.EXE` (your own copy) available:

```sh
# Both outputs at once, with digest verification (recommended):
python3 tools/extract/extract.py --exe /path/to/HOCKEY.EXE --out-dir data

# Or each extractor on its own:
python3 tools/extract/extract_exe_data.py /path/to/HOCKEY.EXE data/exe_data.bin
python3 tools/extract/extract_tables.py  /path/to/HOCKEY.EXE data/tables.json --map tools/extract/hockey.json
```

`extract.py` options:

* `--exe <path>` (required) — the original `HOCKEY.EXE`.
* `--out-dir <dir>` (default `data`) — where the two files are written.
* `--map <path>` (default the `hockey.json` in this directory) — the
  address→name callback map used for menu item names.
* `--no-verify` — skip the comparison against the reference digests. Use this
  for a non-reference `HOCKEY.EXE` (a different language release or patch);
  extraction still runs and the outputs are still valid, they just will not
  match the reference digests.

The scripts fail with a non-zero exit status and a clear message if the input is
missing, is not an LE/LX executable, or does not have the expected data layout.

## Reference digests

For the reference North-American `HOCKEY.EXE`
(`da6efc206b01181c3f4a01a1e02d5e4a1a14be937463224e2fccc1a3e099b1b6`, 1,179,067
bytes), the outputs are byte-identical every run:

| File | SHA-256 |
|---|---|
| `data/exe_data.bin` | `8d4273ffb325586654a6e9e83585877223066d1555912e866e5fec7631007e22` |
| `data/tables.json` | `ff4200491f7320c6ede0677043cd5ea6b93e6fc1873931a5c642bf96535ad88d` |

`extract.py --verify` (the default) compares against these and reports a
mismatch.

## What the extractors do

* `extract_exe_data.py` parses `HOCKEY.EXE` as a bound LE image (the DOS/4GW
  stub is at file offset `0x26654`, the LE header at `0x28fec`), applies all
  internal fixups (26,790 of them), selects the data object at base `0xc0000`,
  strips the trailing BSS zero bytes (virtual size `0x3ab90` → stored
  `0x18b67`) and writes the `NHLD` container described in `loaders/Exe.gd`.
* `extract_tables.py` reads the fixed simulation tables out of the relocated
  data object and writes them as JSON. `hockey.json` supplies the menu-callback
  names; the compact 114-entry map shipped here is sufficient for byte-identical
  output (the full disassembly map is *not* needed and is not distributed,
  because it embeds EA strings).

## Licence

The extraction tools in this directory are licensed under the **GNU General
Public License, version 2 only (GPL-2.0-only)**. See `COPYING` for the full text;
the copyright and licence notices in the individual source files are retained.

* `le.py`, `extract_tables.py`, and the compact `hockey.json` callback map are
  the tooling's original components. They are distributed under GPL-2.0-only
  with permission from their authors. Part of this work was carried out inside a
  checkout of the mzretools project by neuviemeporte; the upstream mzretools C++
  code is GPL-2.0, and no mzretools C++ source is included here.
* `extract_exe_data.py` and `extract.py` were written for this project and use
  `le.py`.
* `hockey.json` is a compact, EA-string-free `addr`+`name` projection of a
  larger disassembly name map (`hockey.map` / the full `hockey.json`). It carries
  only routine addresses and the human-assigned callback names recorded in that
  map — no EA strings, bytes, or original linker symbols — and is covered by the
  same GPL-2.0-only permission as `le.py` and `extract_tables.py`. Only this
  **114-entry compact projection** may be published. The full 2,593-routine map
  and the related local disassembly files (`hockey.map`, `hockey.sym`,
  `strings.txt`) must **never** be committed or redistributed: those local files
  contain EA-derived strings or metadata. The full local map is deliberately
  **not** distributed and is not needed for byte-identical extraction output.

This licence covers the **extraction tools in this directory only**. It does
**not** apply to EA's original game files (`HOCKEY.EXE`, the ISO,
`assets/original_gamefiles/`) or to any data derived from them
(`data/exe_data.bin`, `data/tables.json`), all of which stay local and are not
distributed. The game code outside this directory is licensed separately under
the root MIT licence (see `LICENSE` and `PROVENANCE.md`) and does not link
against these tools at runtime.
