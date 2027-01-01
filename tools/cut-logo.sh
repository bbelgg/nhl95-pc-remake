#!/bin/sh
# Takes the plain background off a picture of a real logo, and puts it where the game finds it (docs/GET-MORE.md#logos).
# tools/cut-logo.sh <picture> <folder of the pack> <CODE> [--holes] [--round] [--chest]
# tools/cut-logo.sh <picture> <out.png> [--holes] [--round] [--chest]
#   CODE is the team's, with -dark or -light for one made for that ground: SEA, SEA-dark.
#   --holes  the background also shows inside the logo, as in an O. Not for a logo with that color in it
#   --round  a round logo that touches all four edges
#   --chest  what the team has on its chest when that is not its logo, such as a name across it
# The logo stays as it was drawn. A logo of the color of its background, such as white on white, needs another file.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
usage() { sed -n '2,10s/^# \{0,1\}//p' "$0" >&2; exit 2; }
[ $# -ge 2 ] && [ -f "$1" ] || usage
in="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; shift
if [ -d "$1" ]; then
	[ -f "$1/pack.json" ] && [ $# -ge 2 ] || usage
	pack="$(cd "$1" && pwd)"; code="$2"; shift 2
	tag="$(python3 - "$pack/pack.json" "${code%%-*}" <<'P'
import json, sys
info = json.load(open(sys.argv[1], encoding="utf-8"))
codes = [t["code"] for t in info["teams"]]
if sys.argv[2] not in codes:
    sys.exit(f"{sys.argv[2]} is no team of this pack: {' '.join(codes)}")
print(info["tag"])
P
)"
	case "$code" in *-*) end="-${code#*-}" ;; *) end="" ;; esac
	case "$end" in ""|-dark|-light) ;; *) echo "$end: only -dark or -light" >&2; exit 2 ;; esac
	case " $* " in *" --chest "*) out="$pack/logos/$tag-${code%%-*}-chest${end:--light}.png" ;; *) out="$pack/logos/$tag-$code.png" ;; esac
else
	case "$1" in *.png) ;; *) usage ;; esac
	mkdir -p "$(dirname "$1")"; out="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; shift
fi
said="$("$("$root/tools/find-godot.sh")" --headless --path "$root" --quit-after 3000 --script tools/cut-logo.gd -- "$in" "$out" "$@" 2>&1)" || true
printf '%s\n' "$said" | grep -v "^Godot Engine\|^$" || true
case "$said" in *"LOGO CUT"*) ;; *) exit 1 ;; esac
