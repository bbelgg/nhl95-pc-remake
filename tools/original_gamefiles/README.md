# Original game-file manifest and copier

This directory holds the manifest of the original NHL Hockey 95 (PC/DOS) files
that the project needs, plus the cross-platform copier scripts that install them
from a user's own copy. The original files themselves are **not** stored here and
are **not** tracked in Git: only the file names and their SHA-256 checksums are.

## Contents

| File | Purpose |
|---|---|
| `manifest.txt` | The required original files (one name per line, 422 entries). |
| `manifest.sha256` | The expected SHA-256 of each file (`<hash>  <name>`, same order). |
| `setup-original-gamefiles.sh` | Linux/macOS copier (bash 4+). |
| `setup-original-gamefiles.ps1` | Windows copier (PowerShell). |
| `Setup-OriginalGameFiles.bat` | Double-click launcher for the PowerShell copier. |

## What the scripts do

Given an ISO image or an installed game directory, the scripts:

1. Check that **every** manifest file is present in the source (case-insensitive,
   rejecting ambiguous case-only matches).
2. Verify every file's **SHA-256** against `manifest.sha256`.
3. Copy the files into `assets/original_gamefiles/` (git-ignored), skipping any
   that are already identical, and never overwriting a differing file.

Nothing is copied unless all checksums pass, so a wrong or corrupted source is
rejected before any change is made. Re-running is safe.

## Files included

The manifest covers the runtime game data (`.PPV` sprite banks, `.TIL`/`.MAP`
tiles, `.BGP` backgrounds, `.VIV`/`.KMS` audio and music, the team/player
databases, fonts, palettes, ...) plus the installer/utility files shipped on the
disc. It also includes **`HOCKEY.EXE`**, which is *not* needed at runtime but is
required by `tools/extract/extract.py` to generate `data/exe_data.bin` and
`data/tables.json`.

The manifest pins the North-American PC release. A different language release or
patch will not match these checksums.

## Source types

* **ISO image** — mounted read-only (`hdiutil` on macOS, `udisksctl`/`mount -o
  loop` on Linux, `Mount-DiskImage` on Windows). On Linux, if none of those is
  available, the ISO is extracted with `7z` instead, which needs no
  administrator rights.
* **Installed directory** — used directly; it must contain all manifest files.

You normally do not run these scripts directly: the top-level `setup.sh` /
`setup.ps1` call the copier and then run the extraction step. See
[`../../SETUP.md`](../../SETUP.md).
