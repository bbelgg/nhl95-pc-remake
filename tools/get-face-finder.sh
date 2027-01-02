#!/usr/bin/env bash
# Fetches the face finder of the league maker into maker/finder/ (docs/FACES-ANYWHERE-PLAN.md): MediaPipe's program for the browser and its
# model, each at one fixed version, both under the Apache License 2.0. 18 MB, which are not in git. Without them the page works too,
# with the points of a face set by hand.
#   tools/get-face-finder.sh            from registry.npmjs.org and storage.googleapis.com
#   tools/get-face-finder.sh <folder>   from files that are here: mediapipe-tasks-vision-1.5.0.tgz and face_landmarker.task
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$root/maker/finder"
program=mediapipe-tasks-vision-1.5.0.tgz
model=face_landmarker.task
program_sum=a7c5ae711487d0d68b30d8d725d8fd468f89b3573a80d37d22879cab57db1350
model_sum=64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff
sum() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
mkdir -p "$root/tmp"
from="${1:-}"
work="$(mktemp -d "$root/tmp/finder.XXXXXX")"
trap 'rm -rf "$work"' EXIT
if [ -n "$from" ]; then
	cp "$from/$program" "$from/$model" "$work/"
else
	curl -fsSL --max-time 300 -o "$work/$program" https://registry.npmjs.org/@mediapipe/tasks-vision/-/tasks-vision-1.5.0.tgz
	curl -fsSL --max-time 300 -o "$work/$model" https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task
fi
[ "$(sum "$work/$program")" = "$program_sum" ] || { echo "The program is not the one that was tested: $program" >&2; exit 1; }
[ "$(sum "$work/$model")" = "$model_sum" ] || { echo "The model is not the one that was tested: $model" >&2; exit 1; }
tar -xzf "$work/$program" -C "$work" package/vision_bundle.mjs package/wasm/vision_wasm_internal.js package/wasm/vision_wasm_internal.wasm package/LICENSE package/NOTICE
rm -rf "$out"
mkdir -p "$out"
# (.js: the site's server knows no .mjs)
mv "$work/package/vision_bundle.mjs" "$out/vision_bundle.js"
mv "$work/package/wasm/"* "$work/package/LICENSE" "$work/package/NOTICE" "$work/$model" "$out/"
chmod 644 "$out"/*
touch "$out/.gdignore"
echo "The face finder is in maker/finder/ ($(du -sh "$out" | cut -f1 | tr -d ' '))"
