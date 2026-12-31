#!/usr/bin/env bash
# Builds the trimmed web engine (tools/web/engine_profile.py) and installs it as the custom
# template of the Web preset: export_templates/custom/web_nothreads_release.zip.
# Needs the Godot 4.6.3 source, Emscripten 4.0.11 (the version Godot's CI uses) and SCons:
#   NHL95_ENGINE_DIR, also from private/site.env: the folder with godot/, emsdk/ and venv/ (with scons)
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$here/tools/web/site.sh"
need NHL95_ENGINE_DIR
dir="$NHL95_ENGINE_DIR"
jobs="${JOBS:-4}"
# shellcheck disable=SC1091
source "$dir/emsdk/emsdk_env.sh" >/dev/null 2>&1
cd "$dir/godot"
"$dir/venv/bin/scons" platform=web target=template_release threads=no profile="$here/tools/web/engine_profile.py" -j"$jobs"
mkdir -p "$here/export_templates/custom"
cp bin/godot.web.template_release.wasm32.nothreads.zip "$here/export_templates/custom/web_nothreads_release.zip"
ls -la "$here/export_templates/custom/"
