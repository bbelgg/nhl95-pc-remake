# Agent notes — `tools/extract/`

Agent-facing summary for the NHL95PC extraction tooling. The authoritative
licence text and detailed provenance are in [`COPYING`](COPYING) and
[`README.md`](README.md); this file does not replace them.

## Scope of the licence

- Everything in this directory (the Python extraction scripts, `le.py`,
  `hockey.json`) is licensed under **GPL-2.0-only**. See `COPYING` for the full
  text.
- The GPL-2.0-only grant covers **these extraction scripts only**. It does **not**
  extend to the game code elsewhere in the repository, to EA's original game
  files, or to any data derived from them.
- The root project licence (MIT, see the repository root `LICENSE` and
  `PROVENANCE.md`) does **not** override this directory. These tools stay
  GPL-2.0-only.

## Attribution

- **StaticEck** developed `le.py`, `extract_tables.py`, and the compact
  `hockey.json` callback map during the
  reverse-engineering of NHL Hockey 95 (with Claude assistance, inside a checkout
  of the mzretools project by neuviemeporte) and gave permission to use, modify
  and redistribute them under GPL-2.0-only. That permission concerns the
  **extraction tooling in this directory**. `hockey.json` is a compact,
  EA-string-free `addr`+`name` projection of StaticEck's full disassembly name
  map; the full 2,593-routine map and the related local disassembly files
  (`hockey.map`, `hockey.sym`, `strings.txt`) stay local and are never
  committed or redistributed, because they contain EA-derived strings.
- `extract.py` and `extract_exe_data.py` were written for the NHL95PC project and
  use `le.py`.
- StaticEck's permission is **limited to this tooling**. It does **not** cover the
  SM-Liiga 92–93 jerseys, palettes, or any other roster/palette/game content
  elsewhere in the project, and must not be presented as such. (SM-Liiga
  92–93 material is a separate permission from **swos** — a different person.)

## EA material is not ours to license or redistribute

- `HOCKEY.EXE`, the game ISO, and the extracted EA data (`data/exe_data.bin`,
  `data/tables.json`) are **user-supplied inputs**, generated locally from the
  user's own legally obtained copy. They are **not** project assets and are
  **not** redistributable.
- These scripts produce EA-derived output from the user's own executable. They
  do **not** grant, and must not be described as granting, any ownership of or
  redistribution right over EA game files or EA-derived data.
- Never commit `HOCKEY.EXE`, the ISO, extracted EA data, or EA art/assets.

## Working in this directory

- Do not modify the extraction implementation or the reference digests unless
  that is the explicit task; the digests pin byte-identical output for the
  reference `HOCKEY.EXE`.
- Do not loosen the licence framing above, and do not re-point this tooling at
  the project's MIT grant.
