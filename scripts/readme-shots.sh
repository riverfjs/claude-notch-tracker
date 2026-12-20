#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

out="$PWD/.build/readme-shots"
rm -rf "$out"
mkdir -p "$out"
README_SHOTS_DIR="$out" swift test --filter ReadmeShots

palette="split[a][b];[a]palettegen=max_colors=256:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a"

for shot in "$out"/shot-*.png "$out"/chip-*.png; do
  ffmpeg -y -loglevel error -i "$shot" -vf "$palette" -pix_fmt pal8 "docs/readme/$(basename "$shot")"
done

gif() {
  ffmpeg -y -loglevel error -f concat -safe 0 -i "$1" \
    -vf "fps=25,scale=$3:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
    -loop 0 "$2"
}

gif "$out/tour/frames.ffconcat" docs/readme/tour.gif 800
gif "$out/providers/frames.ffconcat" docs/readme/providers.gif 640
gif "$out/transparency/frames.ffconcat" docs/readme/transparency.gif 420
ffmpeg -y -loglevel error -f concat -safe 0 -i "$out/codex-mark/frames.ffconcat" \
  -vf "fps=25,scale=360:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=8:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
  -loop 0 docs/readme/codex-mark.gif
