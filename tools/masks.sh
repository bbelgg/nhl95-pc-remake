#!/bin/sh
# Makes the goalies' masks of the HD graphics from real photos (docs/GOALIE-MASKS.md).
# tools/masks.sh <folder of the photos> <folder masks/ of the pack> ["First Last"]
#   Reads recipe.json in the second folder. Without a name all its goalies. Beside the photos it leaves look-<name>.png for each:
#   the photos with the mask as it was found on them, the flat picture, and the mask from five sides, large and in the size of a match.
# Nothing is invented: a place that no photo shows gets the mask's own plain color.
# tools/masks.sh goalies <pack>                               who there is, the best first, and who has a mask
# tools/masks.sh sheet <out.png> <photo>...                   many photos on one picture
# tools/masks.sh crop <out.png> <photo> <x> <y> <size>        a part of one, enlarged, with lines to read places from
# tools/masks.sh match <pack> <home> <away> <folder> [name]   the goalies in a match, before and after; needs a screen
#   <pack> is its folder, or "original" for NHL 94-95
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
case "${1-} $#" in
  "goalies 2" | "sheet "[3-9] | "sheet "[1-9][0-9]* | "crop 6" | "match "[56])
    hidden=--headless; [ "$1" != match ] || hidden="--disable-vsync --audio-driver Dummy"
    # shellcheck disable=SC2086
    exec "$("$root/tools/find-godot.sh")" $hidden --path "$root" --script tools/mask-aids.gd -- "$@" ;;
esac
[ $# -ge 2 ] && [ -d "$1" ] && [ -f "$2/recipe.json" ] || { sed -n '2,12s/^# \{0,1\}//p' "$0" >&2; exit 2; }
photos="$(cd "$1" && pwd)"
out="$(cd "$2" && pwd)"; shift 2
said="$("$("$root/tools/find-godot.sh")" --headless --path "$root" --quit-after 3000 --script tools/masks.gd -- "$photos" "$out" "$@" 2>&1)" || true
printf '%s\n' "$said" | grep -v "^Godot Engine\|^$" || true
case "$said" in *"MASKS DONE"*) ;; *) exit 1 ;; esac
