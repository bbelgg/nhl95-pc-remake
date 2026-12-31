#!/usr/bin/env bash
# Builds the native OPL2 chip (GDExtension) for macOS as one universal
# (arm64 + x86_64) library: native/bin/libopl2.macos.universal.dylib.
# Needs the Xcode command line tools and CMake. godot-cpp is cloned into tmp/.
# Without the library the game falls back to the (slower) GDScript OPL2.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cpp="$root/tmp/godot-cpp"
if [ ! -d "$cpp" ]; then
    git clone --depth 1 --branch godot-4.3-stable https://github.com/godotengine/godot-cpp.git "$cpp"
fi
cmake -S "$root/native/opl2" -B "$root/tmp/build-opl2-macos" -DGODOT_CPP_DIR="$cpp" \
    -DCMAKE_BUILD_TYPE=Release "-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64" -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0
# Bounded parallelism: an unbounded -j spawns hundreds of clang processes on
# godot-cpp and can exhaust memory.
jobs="${JOBS:-4}"
cmake --build "$root/tmp/build-opl2-macos" -j "$jobs"
lipo -info "$root/native/bin/libopl2.macos.universal.dylib"
