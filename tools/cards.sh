#!/usr/bin/env bash
# The pictures on the cards of the map vote.
#   tools/cards.sh                  packs what is in assets/cards, for example after you put a picture of your own there
#   tools/cards.sh --render         takes them again from the models of the maps first
#   tools/cards.sh --render City    only this one
# BLENDER can name the program if it is not on PATH.
set -euo pipefail
cd "$(dirname "$0")/.."
blender=${BLENDER:-blender}
if ! command -v "$blender" > /dev/null 2>&1; then
	blender="C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"
fi
rm -rf build/assets/cards
mkdir -p build/assets/cards
"$blender" -b --factory-startup --python-exit-code 1 -P tools/blender/cards.py -- "$@" > build/assets/cards.txt 2>&1 || {
	tail -30 build/assets/cards.txt
	exit 1
}
grep "^card" build/assets/cards.txt
lune run tools/bake_cards
