#!/usr/bin/env bash
# Exports the pack of the match server: build/server/nhl95.pck, with version.json beside it
# (nhl95.version.json: the commit, whether the tree was dirty, the date, GAME_VERSION).
# It holds the original game files, like the other builds. tools/web/release.sh publishes it.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
godot="$("$root/tools/find-godot.sh")" || { echo "Godot 4 not found (set NHL_GODOT)" >&2; exit 2; }
[ -f "$root/data/exe_data.bin" ] || { echo "Run ./setup.sh first (data/exe_data.bin missing)" >&2; exit 2; }
state="$("$root/tools/web/version.sh" state)"
out="$root/build/server"
mkdir -p "$out"
rm -f "$out/nhl95.pck" "$out/nhl95.version.json"
for private in "$root"/private/{logos,faces,masks} "$root"/private/packs/*/{logos,faces,masks}; do
  [ ! -d "$private" ] || touch "$private/.gdignore"
done
"$godot" --headless --path "$root" --import >/dev/null 2>&1 || true
"$godot" --headless --path "$root" --export-pack Server "$out/nhl95.pck"
[ -s "$out/nhl95.pck" ] || { echo "build-server: Godot made no pack" >&2; exit 1; }
if LC_ALL=C grep -aEq "(faces|logos|masks|hd-art|hd_pack|hd/pack)/([a-z0-9]+/)?[A-Za-z0-9_-]+\.(png|svg|webp)" "$out/nhl95.pck"; then
  echo "The pack holds private pictures (faces, logos, masks or hd_pack): not built" >&2
  rm -f "$out/nhl95.pck"
  exit 1
fi
# It starts as on the server, and stops because nobody tells it which match to run.
user="$(mktemp -d)"
trap 'rm -rf "$user"' EXIT
said="$(HOME="$user" XDG_DATA_HOME="$user/data" perl -e 'alarm 120; exec @ARGV' "$godot" --headless --main-pack "$out/nhl95.pck" --audio-driver Dummy -- --host-room < /dev/null 2>&1)" || true
if ! grep -q 'host-room: no launch on stdin' <<< "$said" || grep -q 'SCRIPT ERROR' <<< "$said"; then
  echo "$said" | tail -20 >&2
  echo "build-server: the pack does not start (above): not built" >&2
  rm -f "$out/nhl95.pck"
  exit 1
fi
"$root/tools/web/version.sh" write "$out/nhl95.version.json" "$state"
echo "Built: $out/nhl95.pck"
cat "$out/nhl95.version.json"
