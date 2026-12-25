#!/bin/sh
# Build dist/DaylightHealerAuras-<version>-forever.zip: the add-on folder as players install it.
set -e
cd "$(dirname "$0")/.."
VERSION="${1:?usage: tools/package.sh <version>}"
NAME=DaylightHealerAuras
OUT="dist/$NAME"
ZIP="$NAME-$VERSION-forever.zip"
mkdir -p dist
[ -d "$OUT" ] && mv "$OUT" "${TMPDIR:-/tmp}/$NAME-old-$$"
mkdir -p "$OUT/media"
cp "$NAME.toc" ./*.lua LICENSE LICENSE-HALO.txt "$OUT/"
cp media/*.png "$OUT/media/"
sed -i.bak "s/@project-version@/$VERSION/" "$OUT/$NAME.toc" && rm -f "$OUT/$NAME.toc.bak"
( cd dist && rm -f "$ZIP" && zip -qr "$ZIP" "$NAME" )
echo "dist/$ZIP"
