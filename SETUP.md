# Setting up the NHL Hockey 95 PC mod from your own NHL Hockey 95 game files

The NHL Hockey 95 PC mod is a from-scratch Godot port of the engine, but it uses
data from the original **EA SPORTS NHL Hockey 95 (PC/DOS)** game for its
graphics, sound, rosters, team colours, presentation, and simulation tables.
Those original files are copyrighted by EA and are **not** distributed with this
repository. You must supply your own legally obtained copy.

This guide explains how to turn your own game copy into the files the project
needs, using the bundled setup script. It is written for someone who has never
seen this repository before.

---

## 1. What you need

* **A copy of NHL Hockey 95 (PC/DOS)**, as either:
  * the original **CD / ISO image** (`EA-NHLHockey95-MSDOS.iso` or similar), or
  * an **installed game directory** (a folder containing the game's files,
    including `HOCKEY.EXE` and the `.PPV`, `.TIL`, `.MAP`, `.BGP`, `.VIV`, ... data files).
* **Python 3.8 or newer** — <https://www.python.org/downloads/>
  * Windows: tick *"Add Python to PATH"* during installation.
* **Godot 4.6.3** — to run the game once it is set up, and to extract
  the NHL 95 Image Gallery images and make the HD graphics in setup steps 3 and 4.
  Without Godot on `PATH` (or `NHL_GODOT` pointing at it) those optional steps are
  skipped: the in-game gallery stays empty and matches have the classic graphics.
  * **Version:** the tests and every build use **Godot 4.6.3** (Linux and
    macOS). Godot 4.3 no longer runs the game; 4.4 and 4.5 are untested.
  * The scripts find Godot through `tools/find-godot.sh`: `NHL_GODOT`, then
    `godot` on `PATH`, then a `Godot*.app` in `~/Applications` or `/Applications`
    on macOS.
* Platform notes:
  * **Linux:** a standard toolchain (`sha256sum`, and one of `udisksctl`,
    `mount -o loop`, or `7z` for reading the ISO; `7z` needs no admin rights).
  * **macOS:** nothing extra. The scripts run with the system `bash` 3.2 and
    `shasum`, and ISO reading uses the built-in `hdiutil`.
  * **Windows:** PowerShell 5.1+ (built into Windows 10/11). ISO reading uses the
    built-in `Mount-DiskImage`; no administrator rights are normally required.

---

## 2. What the setup does

`setup.sh` (Linux/macOS) and `setup.ps1` (Windows) run the same four steps,
the last two of which are optional:

1. **Copy the original game files.** The required files (422, including
   `HOCKEY.EXE`) are copied from your ISO or game directory into
   `assets/original_gamefiles/`. Every file's **SHA-256 is verified** against a
   manifest before anything is copied, so a wrong or corrupted source is
   rejected up front.
2. **Generate the extracted data.** Two data files that the game loads at
   startup are extracted from your `HOCKEY.EXE`:
   * `data/exe_data.bin` — the game's relocated executable data object.
   * `data/tables.json` — the static simulation/menu tables.

   Their digests are verified against the reference release.
3. **Extract the NHL 95 Image Gallery images (optional).** If Godot is on
   `PATH` (or `NHL_GODOT` points at it), nine original gallery images are
   rendered from your game files into `assets/exports/`:
   `ctbkgd_bkgd.png`, `easndesk_desk.png`, `eadesk0_desk.png`,
   `eadesk1_desk.png`, `eadesk2_desk.png`, `arena_rink.png`, `embnhl_bkgd.png`,
   `embscup_bkgd.png`, `lockroom_room.png`. They feed the in-game
   *Extras → Image gallery* screen. This step is **best-effort**: it never
   fails the setup, and without it (or without the gallery banks) the gallery
   simply shows its built-in "(no images available)" message.
4. **Make the HD graphics (optional).** With Godot, the art in `hd/pack` and a
   few pictures enlarged from your game files become `build/hd-web/pack`, which
   the game uses at once ([docs/HD.md](docs/HD.md)). This never fails the setup
   either: without it matches have the classic graphics. With `cwebp`
   (`brew install webp`) the result is smaller.

All results stay on your machine. `assets/original_gamefiles/`,
`data/exe_data.bin`, `data/tables.json`, the nine extracted gallery images and
`build/hd-web/` are **git-ignored** and must not be committed or redistributed. The five
`assets/exports/gem*.png` menu backgrounds are separate: they were
made with Gemini for this project ([PROVENANCE.md](PROVENANCE.md)) and are in the repository.

---

## 3. Linux and macOS — `setup.sh`

> **Verification status:** this script and the game have been exercised on **Linux**
> and **macOS** (Apple Silicon, macOS system bash 3.2). **Windows** (`setup.ps1`, §4)
> is documented from static review only. If something does not work, please open an issue.

```sh
# From your own CD/ISO image:
./setup.sh --iso /path/to/NHL95.iso

# From an installed game directory:
./setup.sh --dir /path/to/installed/game

# Or pass a path and let it auto-detect (a file = ISO, a folder = install):
./setup.sh /path/to/NHL95.iso
```

Re-running `./setup.sh` with no arguments is safe: it re-uses the already-copied
`assets/original_gamefiles/HOCKEY.EXE` and regenerates the data files.

Options: `--out-dir <dir>` (default `data`), `--no-verify` (skip the reference
digest comparison), `-h` for help.

---

## 4. Windows — `setup.ps1`

In PowerShell (from the project root):

```powershell
# From your own CD/ISO image:
.\setup.ps1 -Iso D:\NHL95.iso

# From an installed game directory:
.\setup.ps1 -Dir C:\Games\NHL95

# Or pass a path and let it auto-detect:
.\setup.ps1 D:\NHL95.iso
```

If you run `.\setup.ps1` with no arguments and `HOCKEY.EXE` is not already
installed, the game-file copier opens graphical pickers to choose an ISO or a
game folder.

Re-running is safe: identical files are skipped. Options: `-OutDir <dir>`
(default `data`), `-NoVerify`.

> **Note:** `setup.ps1` and the Windows path of this workflow follow the same
> steps and validation rules as the Linux/macOS script, but they have not been
> exercised on a Windows machine as part of preparing this release. If something
> does not work, please open an issue.

---

## 5. What gets created

| Path | Purpose | Tracked in Git? |
|---|---|---|
| `assets/original_gamefiles/` | The original game data copied from your copy | No (git-ignored) |
| `data/exe_data.bin` | Extracted executable data, read by `loaders/Exe.gd` | No (git-ignored, generated) |
| `data/tables.json` | Extracted simulation tables, read by `data/Tables.gd` | No (git-ignored, generated) |
| `assets/exports/*.png` (nine gallery images) | Original NHL 95 Image Gallery art, shown by *Extras → Image gallery* | No (git-ignored, generated) |
| `build/hd-web/pack` | The HD graphics, with a few pictures enlarged from your game files | No (git-ignored, generated) |

The extraction tooling lives in `tools/extract/` (see its `README.md`). It is
only needed to (re)generate the data files — the game never runs Python or reads
`HOCKEY.EXE` at play time. The gallery images are rendered by
`tools/export_bkgd.gd --gallery`; re-running setup refreshes them and never
overwrites the five project-owned `gem*.png` menu backgrounds that live in the
same directory.

---

## 6. Running the game

Open the project folder in the Godot editor and press *Run*, or from a terminal:

```sh
godot --path .
```

By default the intro is skipped and the modern front menu is used. To opt into
the original intro or the original bar menu, set `NHL_SHOW_INTRO=1` or
`NHL_OLD_MENU=1` for the launch:

```sh
# Linux/macOS (bash)
NHL_SHOW_INTRO=1 godot --path .
NHL_OLD_MENU=1 godot --path .
```

```powershell
# Windows (PowerShell)
$env:NHL_SHOW_INTRO = "1"; godot --path .
$env:NHL_OLD_MENU = "1"; godot --path .
```

The two opt-ins are independent and can be combined.

You no longer need the ISO, Python, or the extraction tools to play.

Every other switch (direct match start, screenshots, debug output) is listed in
[docs/ENVIRONMENT.md](docs/ENVIRONMENT.md).

### A macOS app

After setup, `tools/build-macos.sh` builds `build/macos/NHL Hockey 95.app`
(universal, ad-hoc signed). It needs the Godot 4.6.3 export templates
(Godot editor: *Editor → Manage Export Templates → Download and Install*).
The app contains your original game files, so keep it for your own use and do
not share it. Open it once with right-click → *Open*, because it is not
notarized.

### Running the tests

```sh
tools/test.sh                    # all suites; log in tmp/test.log
tools/test.sh LineEditorTests    # one suite, or one test method by name
```

A run ends with `tests finished, failures: N, known failures: K`; both should be
0. `tools/check.sh` checks the scripts in a few seconds and needs no game files.

---

## 7. Troubleshooting

* **"python3 not found" / "Python was not found"** — Install Python 3.8+ and
  make sure it is on your `PATH` (on Windows tick *"Add Python to PATH"*).
* **"Failed to access ISO image"** (Linux) — None of `udisksctl`, `mount -o
  loop` and `7z` was usable. Install `7z` (package `p7zip-full`) for a
  no-admin fallback, or mount the ISO yourself and pass its directory with
  `--dir`.
* **"Source checksum verification failed"** — The files do not match the
  expected NHL Hockey 95 (PC) release. Make sure you pointed the script at the
  right ISO/directory and that the disc is not damaged. A different language
  release or patch will not match the manifest.
* **"no object at base 0xc0000" / "not a supported LE/LX executable"** — The
  `HOCKEY.EXE` is not the expected file. Confirm its SHA-256 is
  `da6efc206b01181c3f4a01a1e02d5e4a1a14be937463224e2fccc1a3e099b1b6`.
* **"generated files do not match the reference digests"** — You are probably
  using a different `HOCKEY.EXE` (another language/patch). The generated files
  may still be fine; re-run with `--no-verify` (bash) or `-NoVerify`
  (PowerShell) if you know the source is good.
* **"HOCKEY.EXE was not found in assets/original_gamefiles"** — The copy step
  did not run or failed. Run the setup again with an explicit `--iso`/`-Iso` or
  `--dir`/`-Dir`.
* **"Image Gallery: empty (skipped ...)"** — Godot was not found, so step 3 was
  skipped. Install Godot 4.6.3 on your `PATH` (or set `NHL_GODOT` to its path)
  and re-run the setup.
* **"Image Gallery: extraction failed; the gallery will stay empty"** — One or
  more of the gallery banks (`CTBKGD`, `EASNDESK`, `EADESK0`-`EADESK2`,
  `ARENA`, `EMBNHL`, `EMBSCUP`, `LOCKROOM`, `EMBPAL`) was missing from the
  copied game files or could not be decoded. The game itself still runs; the
  *Extras → Image gallery* screen shows "(no images available)". Check
  that the setup copied all 422 files from a clean NHL Hockey 95 (PC) source
  and re-run the setup.
* **The gallery shows only some images** — A partial extraction wrote only the
  images it could decode; the messages above name the bank that failed.

For anything else, the scripts print the failing step and a non-zero exit code.

---

## 8. Why can't the game files just be downloaded?

EA's original game files and anything derived from them (including
`data/exe_data.bin` and `data/tables.json`) are copyrighted. This project
repository contains only its own code and assets; whoever sets it up generates
the original-derived data locally from a copy they own. See the *Licensing* section
of the [README](README.md).
