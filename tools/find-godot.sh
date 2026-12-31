#!/usr/bin/env bash
# Prints the path of the Godot 4 editor binary to use, or exits 1.
# Order: $NHL_GODOT, `godot` on PATH, then (macOS) Godot*.app bundles in
# /Applications and ~/Applications, newest name last-sorted first.
if [ -n "${NHL_GODOT:-}" ]; then printf '%s\n' "$NHL_GODOT"; exit 0; fi
if command -v godot >/dev/null 2>&1; then command -v godot; exit 0; fi
if [ "$(uname -s)" = "Darwin" ]; then
    for app in $(ls -d "$HOME"/Applications/Godot*.app /Applications/Godot*.app 2>/dev/null | sort -r); do
        bin="$app/Contents/MacOS/Godot"
        [ -x "$bin" ] && { printf '%s\n' "$bin"; exit 0; }
    done
fi
exit 1
