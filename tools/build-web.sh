#!/usr/bin/env bash
# Exports the browser build: build/web/ (index.html, .wasm, .pck, .js), with version.json: the
# commit, whether the tree was dirty, the date and GAME_VERSION.
# Needs Godot 4.6 (tools/find-godot.sh) with the web no-threads templates installed and a
# completed ./setup.sh. Like the macOS app, this build packs your game files and the
# generated data: serve it locally, or on the invite-only site (docs/WEB.md), never openly.
# Serve it with tools/serve-web.py, then open http://localhost:8060/
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
godot="$("$root/tools/find-godot.sh")" || { echo "Godot 4 not found (set NHL_GODOT)" >&2; exit 2; }
[ -f "$root/data/exe_data.bin" ] || { echo "Run ./setup.sh first (data/exe_data.bin missing)" >&2; exit 2; }
for pack in "$root"/private/packs/*/pack.json; do       # what it says of its files, and how much it holds
	[ ! -f "$pack" ] || python3 "$root/tools/roster-pack.py" check "$(dirname "$pack")" || exit 1
done
state="$("$root/tools/web/version.sh" state)"
# Online in the menu: for a site of your own (private/site.env), unless NHL95_WEB_ONLINE says otherwise
source "$root/tools/web/site.sh"
online="${NHL95_WEB_ONLINE:-$([ -z "${NHL95_SITE:-}" ] && echo 0 || echo 1)}"
# The STUN server of "Play a friend", which a version without Online has: another one, or none (docs/CODE-PLAY-PLAN.md)
stun="${NHL95_WEB_STUN:-}"
[[ "$stun" =~ ^[A-Za-z0-9.:-]*$ ]] || { echo "NHL95_WEB_STUN is no HOST:PORT: $stun" >&2; exit 2; }
out="$root/build/web"
rm -rf "$out"
mkdir -p "$out"
for private in "$root"/private/{logos,faces,masks} "$root"/private/packs/*/{logos,faces,masks}; do   # keep the private logos and photos out of the game's own files
	[ ! -d "$private" ] || touch "$private/.gdignore"
done
"$godot" --headless --path "$root" --import >/dev/null 2>&1 || true
"$godot" --headless --path "$root" --export-release "Web" "$out/index.html"
if LC_ALL=C grep -aEq "(faces|masks|logos|hd-art|hd_pack|hd/pack)/([a-z0-9]+/)?[A-Za-z0-9_-]+\.(png|svg|webp)" "$out/index.pck"; then
	echo "The package holds private pictures (faces, masks, logos or hd_pack): not built" >&2
	rm -f "$out/index.pck"
	exit 1
fi
# the files the package leaves out (GameFiles.LATE_FILES): fetched after start from gamefiles/
mkdir -p "$out/gamefiles"
for n in XBRUCE2.VIV; do
	src="$(find "$root/assets/original_gamefiles" -maxdepth 1 -iname "$n" | head -1)"
	[ -n "$src" ] || { echo "missing $n in assets/original_gamefiles" >&2; exit 2; }
	cp "$src" "$out/gamefiles/$(echo "$n" | tr '[:upper:]' '[:lower:]')"
done
# the page's own scripts (its HTML is tools/web/shell.html, filled in by the export)
cp "$root/tools/web/shell.js" "$root/tools/web/hd.js" "$root/tools/web/screen.js" "$root/tools/web/code.js" "$root/tools/web/packs.js" "$out/"
grep -q 'src="shell.js"' "$out/index.html" || { echo "The page is not tools/web/shell.html (html/custom_html_shell in export_presets.cfg)" >&2; exit 1; }
if [ "$online" = 1 ]; then
	sed 's/data-online="no"/data-online="yes"/' "$out/index.html" > "$out/index.new" && mv "$out/index.new" "$out/index.html"
	grep -q 'data-online="yes"' "$out/index.html" || { echo "The page has no place for data-online (tools/web/shell.html)" >&2; exit 1; }
fi
grep -q 'data-stun="' "$out/index.html" || { echo "The page has no place for data-stun (tools/web/shell.html)" >&2; exit 1; }
if [ -n "$stun" ]; then
	sed "s/data-stun=\"[^\"]*\"/data-stun=\"${stun#none}\"/" "$out/index.html" > "$out/index.new" && mv "$out/index.new" "$out/index.html"
fi
# the league maker, a page of its own: <site>/maker/index.html
"$root/tools/build-maker.sh" "$out/maker" >/dev/null
# the pictures of the HD graphics, which the page fetches by itself: already compressed (docs/HD.md)
python3 "$root/tools/web/pack-hd.py"
cp -Rc "$root/build/hd-web/site" "$out/hd" 2>/dev/null || cp -R "$root/build/hd-web/site" "$out/hd"
# precompressed copies for the server (tools/serve-web.py sends them when the browser accepts them);
# NHL95_WEB_QUICK=1 leaves them out, for a local test
[ "${NHL95_WEB_QUICK:-0}" = 1 ] || printf '%s\0' "$out"/*.wasm "$out"/*.pck "$out"/*.js "$out"/gamefiles/* $(ls "$out"/maker/finder/*.* 2>/dev/null) | xargs -0 -n 1 -P 4 sh -c \
	'gzip -9 -k -f "$1" && if command -v brotli >/dev/null; then brotli -q 11 -f -k "$1"; fi' sh
"$root/tools/web/version.sh" write "$out/version.json" "$state"
echo "Built: $out ($([ "$online" = 1 ] && echo with || echo without) Online)"
cat "$out/version.json"
ls -la "$out"
