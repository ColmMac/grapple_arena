#!/usr/bin/env bash
# Rebuilds every 3D asset: Blender makes the shapes, lune packs them for the game.
#   tools/build_assets.sh             models only
#   tools/build_assets.sh --renders   also the pictures in assets/previews
# BLENDER can name the program if it is not on PATH.
set -euo pipefail
cd "$(dirname "$0")/.."
blender=${BLENDER:-blender}
if ! command -v "$blender" > /dev/null 2>&1; then
	blender="C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"
fi
mkdir -p build/assets assets/roblox assets/blender assets/previews
"$blender" -b --factory-startup --python-exit-code 1 -P tools/blender/build_all.py -- --blend "$@" > build/assets/log.txt 2>&1 || {
	tail -30 build/assets/log.txt
	exit 1
}
grep -E "triangles|arena|done" build/assets/log.txt || true
lune run tools/bake
