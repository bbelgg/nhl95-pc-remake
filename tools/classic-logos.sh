#!/bin/sh
# Small logos in the manner of 1994 for the teams of a roster pack, for the classic graphics (docs/PACKS.md).
# tools/classic-logos.sh <folder of the pack> [<folder of its logos>]
#   makes <pack>/classic/CODE-ice.png, -box.png and -crest.png from the real logos, where there is none yet, puts
#   them all into <pack>/classic.json, and draws tmp/classic-logos-<pack>.png to look at.
# Retouch a picture with any pixel editor and run it again. Delete one to have it made anew.
# A club that looks as in 1994-95 can have the original's: <pack>/classic/like.json, such as {"CGY": {"like": "CGY"}}.
# "swap": {"21": 103} there changes colors on the ice, and "make": ["box", "crest"] has those made from its real logo.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
[ $# -ge 1 ] && [ -f "$1/pack.json" ] || { sed -n '2,9s/^# \{0,1\}//p' "$0" >&2; exit 2; }
pack="$(cd "$1" && pwd)"
logos="$(cd "${2:-$pack/logos}" 2>/dev/null && pwd || true)"
mkdir -p "$pack/classic" "$root/tmp"
touch "$pack/classic/.gdignore"
said="$("$("$root/tools/find-godot.sh")" --headless --path "$root" --quit-after 3000 --script tools/classic-logos.gd -- "$pack/" "$logos" 2>&1)" || true
printf '%s\n' "$said" | grep -v "^Godot Engine\|^$" || true
case "$said" in *"CLASSIC LOGOS DONE"*) ;; *) exit 1 ;; esac
"$root/tools/roster-pack.py" sum "$pack"
