#!/bin/bash
# Draws docs/demo.gif and the pictures in the README again. Needs ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swift build
mkdir -p docs "$work/demo"
.build/debug/Hrana -AppleLanguages '(en)' -AppleLocale en_US --demo "$work/demo"
ffmpeg -v error -y -framerate 15 -i "$work/demo/%04d.png" \
  -vf "scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=96:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" docs/demo.gif
cp "$work/demo/"settings-*.png docs/
ls -la docs
