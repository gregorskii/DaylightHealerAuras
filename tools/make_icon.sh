#!/bin/sh
# Render the icon from docs/media/icon.svg: the add-on's 64 px PNG (TOC IconTexture and the
# Daylight UI plugin icon), and PNGs for GitHub (512) and CurseForge's project avatar (400).
# WoW reads 8-bit RGBA PNGs only, hence PNG32.
set -e
cd "$(dirname "$0")/.."
rsvg-convert -w 512 -h 512 docs/media/icon.svg -o docs/media/icon-512.png
rsvg-convert -w 400 -h 400 docs/media/icon.svg -o docs/media/icon-400.png
rsvg-convert -w 64 -h 64 docs/media/icon.svg -o "${TMPDIR:-/tmp}/dha-icon-64.png"
magick "${TMPDIR:-/tmp}/dha-icon-64.png" -depth 8 PNG32:media/icon.png
rm -f "${TMPDIR:-/tmp}/dha-icon-64.png"
echo "icon: media/icon.png, docs/media/icon-512.png, docs/media/icon-400.png"
