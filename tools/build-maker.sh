#!/usr/bin/env bash
# The league maker (maker/, docs/PACK-MAKER-PLAN.md) as a page of its own: tools/build-maker.sh [folder], tmp/maker-web without one.
# tools/build-web.sh puts it beside the game. Plain files with no build step: only what the page needs is copied.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="${1:-$root/tmp/maker-web}"
case "$out" in */maker|*/maker-web) ;; *) echo "The folder has to be called maker or maker-web: $out" >&2; exit 2 ;; esac
rm -rf "$out"
mkdir -p "$out"
cp "$root/maker/index.html" "$root/maker/guide.html" "$root/data/pack-rules.json" "$root/tools/season-kits.json" "$out/"
cp "$root/docs/MAKE-A-PACK.md" "$out/guide.md"
cp -R "$root/maker/core" "$root/maker/page" "$root/maker/sample" "$out/"
# the face finder (tools/get-face-finder.sh): the page finds no faces without it, and their points are set by hand
if [ -f "$root/maker/finder/face_landmarker.task" ]; then
	cp -Rc "$root/maker/finder" "$out/" 2>/dev/null || cp -R "$root/maker/finder" "$out/"
else
	echo "The league maker has no face finder: tools/get-face-finder.sh fetches it" >&2
fi
echo "Built: $out"
