#!/bin/sh
# Render the plate art for the ring's styles (Layout > Style): white shapes the game tints, each
# filling its whole image so it stretches to any plate size. WoW reads 8-bit RGBA PNGs, hence PNG32.
set -e
cd "$(dirname "$0")/.."
# Square: Ribbon, Hairline and Blocks.
magick -size 64x64 xc:white -depth 8 PNG32:media/square.png
# Dot: Pips (drawn at 4x, then shrunk for a soft edge).
magick -size 256x256 xc:none -fill white -draw "circle 128,128 128,6" -resize 64x64 -depth 8 PNG32:media/dot.png
# Square outline: Blocks' empty plates.
magick -size 256x256 xc:none -fill none -stroke white -strokewidth 30 -draw "rectangle 15,15 240,240" \
    -resize 64x64 -depth 8 PNG32:media/outline-square.png
# Plate outline: Neon's empty plates, a rounded bar's edge (thicker along the short sides, which
# shrink most on screen).
magick -size 512x128 xc:none -fill none -stroke white -strokewidth 30 -draw "roundrectangle 15,15 496,112 40,40" \
    -resize 128x32! -depth 8 PNG32:media/outline-plate.png
echo "plates: media/square.png dot.png outline-square.png outline-plate.png"
# Segment and its outline: Blocks, rounded corners.
magick -size 256x256 xc:none -fill white -draw "roundrectangle 0,0 255,255 56,56" -resize 64x64 -depth 8 PNG32:media/segment.png
magick -size 256x256 xc:none -fill none -stroke white -strokewidth 30 -draw "roundrectangle 15,15 240,240 50,50" \
    -resize 64x64 -depth 8 PNG32:media/outline-segment.png
# Round glow: Pips, a soft halo that fades to nothing at the edge.
magick -size 64x64 radial-gradient:white-none -depth 8 PNG32:media/glow-dot.png
# Soft glow: Neon and Hairline, a blurred bar half the image wide and a quarter tall, so it hugs
# a plate drawn at 2x by 4x.
magick -size 128x64 xc:none -fill white -draw "roundrectangle 32,24 96,40 8,8" -blur 0x9 -depth 8 PNG32:media/glow-soft.png
echo "plates: segment.png outline-segment.png glow-dot.png glow-soft.png"
# Rails: Gauge outline's empty plates, the two ends of each rung only (the band's edges), so laid end to end they draw
# the piece's outline.
magick -size 64x64 xc:none -fill white -draw "rectangle 0,0 7,63" -draw "rectangle 56,0 63,63" -depth 8 PNG32:media/rails.png
# Shard: a slanted segment, like Daylight UI's slanted bar ends.
magick -size 256x256 xc:none -fill white -draw "polygon 64,0 256,0 192,255 0,255" -resize 64x64 -depth 8 PNG32:media/shard.png
echo "plates: rails.png shard.png"
