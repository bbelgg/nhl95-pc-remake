#!/usr/bin/env bash
#
# setup.sh - one-command setup of the NHL Hockey 95 PC mod from your own NHL Hockey 95 PC files.
#
# This is the top-level entry point for Linux and macOS. It:
#
#   1. Copies the required original game data files (and HOCKEY.EXE) from your
#      NHL 95 ISO image or installed game directory into assets/original_gamefiles/
#      (kept local and untracked), verifying every file's SHA-256.
#   2. Runs the extraction tooling to generate the two EA-derived data files the
#      game loads at startup:
#           data/exe_data.bin
#           data/tables.json
#      and verifies their SHA-256 against the reference release.
#   3. Optionally extracts the nine original NHL 95 Image Gallery images from
#      the copied game files into assets/exports/ (kept local, never committed).
#      This step needs Godot 4.6 on PATH (or NHL_GODOT); it is skipped with a
#      note when Godot is not available, and it never fails the setup.
#   4. Makes the HD graphics (docs/HD.md) in build/hd-web/pack from hd/pack and
#      your game files. It needs Godot too, and never fails the setup.
#
# The original game files, the generated data and the gallery images stay on
# your machine; nothing is committed or distributed. After setup, the game runs
# without the ISO, Python or the extraction tools.
#
# Usage:
#   ./setup.sh --iso /path/to/NHL95.iso
#   ./setup.sh --dir /path/to/installed/game
#   ./setup.sh /path/to/NHL95.iso          # auto-detected: file = ISO, dir = install
#   ./setup.sh                              # re-generate data/ from an already
#                                           # copied assets/original_gamefiles/HOCKEY.EXE
#
# Options:
#   --iso <path>     Source is an ISO image.
#   --dir <path>     Source is an installed game directory.
#   --out-dir <dir>  Where data/exe_data.bin and data/tables.json are written
#                    (default: data).
#   --no-verify      Do not compare the generated files against the reference
#                    digests (use for a different language release / patch).
#   -h, --help       Show this help.
#
# Requirements: bash 3.2+ (the macOS system bash is fine) and python3 (3.8+).
# Steps 3 and 4 (both optional) additionally need Godot 4.6,
# found by tools/find-godot.sh (NHL_GODOT, `godot` on PATH, or a Godot*.app in
# /Applications or ~/Applications on macOS); they are skipped when none is found.

set -uo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
copier="$script_dir/tools/original_gamefiles/setup-original-gamefiles.sh"
extract="$script_dir/tools/extract/extract.py"
game_files="$script_dir/assets/original_gamefiles"

log()  { printf '== %s\n' "$*"; }
die()  { printf 'ERR: %s\n' "$*" >&2; exit 1; }

usage() { sed -n '3,42p' "$0" | sed 's/^# \{0,1\}//'; }

if [ -z "${BASH_VERSION:-}" ]; then
    printf 'ERR: setup.sh must be run with bash (3.2 or newer).\n' >&2
    exit 1
fi

source_path=""
source_type=""
out_dir="data"
verify=1

while [ $# -gt 0 ]; do
    case "$1" in
        --iso)
            [ $# -ge 2 ] && [ -n "${2:-}" ] || die "Option $1 requires a non-empty path argument."
            source_type=iso; source_path="$2"; shift 2 ;;
        --dir)
            [ $# -ge 2 ] && [ -n "${2:-}" ] || die "Option $1 requires a non-empty path argument."
            source_type=dir; source_path="$2"; shift 2 ;;
        --out-dir)
            [ $# -ge 2 ] && [ -n "${2:-}" ] || die "Option $1 requires a non-empty directory argument."
            out_dir="$2"; shift 2 ;;
        --no-verify) verify=0; shift ;;
        -h|--help) usage; exit 0 ;;
        --*) die "Unknown option: $1" ;;
        *)
            if [ -z "$source_path" ]; then source_path="$1"; else die "Unexpected argument: $1"; fi
            shift
            ;;
    esac
done

# ---------------------------------------------------------------------------
# 0. Prerequisites
# ---------------------------------------------------------------------------
if [ ! -f "$copier" ]; then die "Copier not found: $copier"; fi
if [ ! -f "$extract" ]; then die "Extraction script not found: $extract"; fi
if ! command -v python3 >/dev/null 2>&1; then
    die "python3 not found. Install Python 3.8 or newer (https://www.python.org/downloads/)."
fi

# ---------------------------------------------------------------------------
# 1. Copy the original game files (skip if the source is already in place)
# ---------------------------------------------------------------------------
if [ -z "$source_path" ]; then
    if [ -f "$game_files/HOCKEY.EXE" ]; then
        log "No source given; using already-installed $game_files/HOCKEY.EXE"
    else
        die "No source given and $game_files/HOCKEY.EXE is missing. Pass your NHL 95 ISO or game directory."
    fi
else
    if [ -z "$source_type" ]; then
        if [ -d "$source_path" ]; then source_type=dir
        elif [ -f "$source_path" ]; then source_type=iso
        else die "Source not found: $source_path"; fi
    fi
    log "Step 1/4: copying original game files from $source_path"
    "$copier" "--$source_type" "$source_path" || die "Original game file copy failed."
fi

exe="$game_files/HOCKEY.EXE"
if [ ! -f "$exe" ]; then
    die "HOCKEY.EXE was not found in $game_files. It is required to generate the data files."
fi

# ---------------------------------------------------------------------------
# 2. Generate data/exe_data.bin and data/tables.json
# ---------------------------------------------------------------------------
log "Step 2/4: generating data files from HOCKEY.EXE"
verify_args=()
[ "$verify" = "1" ] || verify_args+=(--no-verify)
python3 "$extract" --exe "$exe" --out-dir "$out_dir" ${verify_args[@]+"${verify_args[@]}"} || {
    die "Extraction failed. See the messages above."
}

# ---------------------------------------------------------------------------
# 3. Extract the nine original Image Gallery images (optional; needs Godot)
# ---------------------------------------------------------------------------
# These are EA images extracted from the user's own game files, so like the
# game files themselves they stay local and are never committed. The step is
# best-effort: a missing Godot or a missing gallery bank leaves the in-game
# gallery empty (it shows its own "(no images available)" state) but the
# installation is still complete and playable, so failures never abort setup.
exporter="$script_dir/tools/export_bkgd.gd"
exports_dir="$script_dir/assets/exports"
gallery_status="skipped"
if [ ! -f "$exporter" ]; then
    log "Step 3/4: skipping Image Gallery extraction (tools/export_bkgd.gd not found)"
elif ! godot_bin="$("$script_dir/tools/find-godot.sh")"; then
    log "Step 3/4: skipping Image Gallery extraction (Godot not found; see tools/find-godot.sh)"
    log "          Install Godot 4.6 and re-run ./setup.sh, or run:"
    log "            godot --path \"$script_dir\" --headless --script tools/export_bkgd.gd -- --gallery"
else
    log "Step 3/4: extracting the NHL 95 Image Gallery images from your game files"
    # tools/export_bkgd.gd resolves the game directory itself: NHL_GAME_DIR when
    # set, otherwise the project's assets/original_gamefiles.
    game_dir_for_gallery="${NHL_GAME_DIR:-$game_files}"
    gallery_log="$script_dir/tmp/setup_gallery.log"
    mkdir -p "$script_dir/tmp"
    # Exit codes from the exporter: 0 ok, 1 unusable sources, 2 pre-existing
    # conflicting file(s), 3 publication failure (rolled back). The script runs
    # with `set -uo pipefail` (no errexit), so a non-zero status is captured via
    # PIPESTATUS and never aborts setup: the gallery step is best-effort.
    # A fresh checkout has no .godot/ class cache yet, so class_name types used
    # by the exporter would not resolve: import the project once first.
    "$godot_bin" --headless --path "$script_dir" --import >/dev/null 2>&1 || true
    NHL_GAME_DIR="$game_dir_for_gallery" "$godot_bin" --headless --path "$script_dir" \
            --script tools/export_bkgd.gd -- --gallery 2>&1 | tee "$gallery_log"
    rc=${PIPESTATUS[0]}
    present=0
    for f in ctbkgd_bkgd easndesk_desk eadesk0_desk eadesk1_desk eadesk2_desk \
             arena_rink embnhl_bkgd embscup_bkgd lockroom_room; do
        [ -f "$exports_dir/$f.png" ] && present=$((present + 1))
    done
    if [ "$rc" -eq 0 ] && [ "$present" -eq 9 ]; then
        gallery_status="ok"
        log "          NHL 95 Image Gallery: 9/9 original images in assets/exports (local, not committed)."
    elif [ "$rc" -eq 2 ]; then
        gallery_status="conflict"
        log "          NHL 95 Image Gallery: not extracted — conflicting pre-existing file(s) in"
        log "          assets/exports (paths above). Nothing was published and your files were not"
        log "          overwritten. Move or remove the listed paths and re-run ./setup.sh to extract"
        log "          the original images."
    elif [ "$rc" -eq 3 ]; then
        gallery_status="failed"
        log "          NHL 95 Image Gallery: publication failed and was rolled back; see the"
        log "          messages above for the failing path. Nothing was left half-written."
        log "          Fix the cause (permissions, disk space) and re-run ./setup.sh."
    elif [ "$rc" -ne 0 ]; then
        # Extraction/publication genuinely failed this run (bad or missing source,
        # unusable bank). Any files already on disk are leftovers, not a success.
        gallery_status="failed"
        log "          NHL 95 Image Gallery: extraction failed; see the messages above."
        log "          Supply the original gallery banks (CTBKGD, EASNDESK, EADESK0-2, ARENA,"
        log "          EMBNHL, EMBSCUP, LOCKROOM, EMBPAL) with your own copy of the game and re-run ./setup.sh."
    else
        gallery_status="partial"
        log "          NHL 95 Image Gallery: $present/9 images present in assets/exports; see the messages above."
        log "          The gallery will show the images that were extracted."
    fi
fi

# ---------------------------------------------------------------------------
# 4. Make the HD graphics (optional; needs Godot)
# ---------------------------------------------------------------------------
# A few of their pictures are the original game's, enlarged from the user's own
# files. They stay local. Without them the game has its classic graphics.
hd_status="none (skipped; needs Godot)"
if godot_bin="$("$script_dir/tools/find-godot.sh" 2>/dev/null)"; then
    log "Step 4/4: making the HD graphics"
    if NHL_GODOT="$godot_bin" python3 "$script_dir/tools/web/pack-hd.py"; then
        hd_status="build/hd-web/pack (local, not committed)"
    else
        hd_status="none (failed; see above)"
    fi
else
    log "Step 4/4: skipping the HD graphics (Godot not found; run tools/web/pack-hd.py later)"
fi

log "------------------------------------------------------------"
log "Setup complete."
log "  Original game files: $game_files (local, not distributed)"
log "  Generated data:      $out_dir/exe_data.bin, $out_dir/tables.json"
case "$gallery_status" in
    ok)       log "  Image Gallery:       assets/exports (9/9 original images, local, not committed)" ;;
    partial)  log "  Image Gallery:       assets/exports (partial; see above)" ;;
    conflict) log "  Image Gallery:       assets/exports (conflicting pre-existing file(s); nothing extracted; see above)" ;;
    failed)   log "  Image Gallery:       empty (extraction failed; see above)" ;;
    *)        log "  Image Gallery:       empty (skipped; needs Godot and the original gallery banks)" ;;
esac
log "  HD graphics:         $hd_status"
log "You can now run the game with Godot; the ISO is no longer needed."
