#!/usr/bin/env bash
# Exports the macOS app: build/macos/NHL Hockey 95.app (universal, ad-hoc signed).
# Needs Godot 4.6 (tools/find-godot.sh) with its export templates installed
# (Editor > Manage Export Templates, or unpack templates/macos.zip into
# ~/Library/Application Support/Godot/export_templates/<version>/), and a
# completed ./setup.sh. The app bundles your game files and the generated data,
# so it is for your own use only: never redistribute it.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
godot="$("$root/tools/find-godot.sh")" || { echo "Godot 4 not found (set NHL_GODOT)" >&2; exit 2; }
[ -f "$root/data/exe_data.bin" ] || { echo "Run ./setup.sh first (data/exe_data.bin missing)" >&2; exit 2; }
[ -f "$root/native/bin/libopl2.macos.universal.dylib" ] || echo "note: no native OPL2 (tools/build-opl2-macos.sh); the app uses the GDScript OPL2"
out="$root/build/macos/NHL Hockey 95.app"
mkdir -p "$root/build/macos"
rm -rf "$out"
for private in private/logos private/faces; do   # keep the private logos and photos out of the project
	[ ! -d "$root/$private" ] || touch "$root/$private/.gdignore"
done
"$godot" --headless --path "$root" --import >/dev/null 2>&1 || true
"$godot" --headless --path "$root" --export-release "macOS" "$out"
# The HD graphics, the same as players download. A fresh copy: files that the pack no longer has must not
# stay behind.
python3 "$root/tools/web/pack-hd.py"
rm -rf "$root/build/macos/hd_pack"
cp -R "$root/build/hd-web/pack" "$root/build/macos/hd_pack"
echo "Built: $out"
