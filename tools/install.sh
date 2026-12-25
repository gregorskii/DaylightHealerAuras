#!/bin/sh
# Copy the add-on into the WoW Forever AddOns folder (its own files only), version "dev".
set -e
cd "$(dirname "$0")/.."
DEST="${WOW_FOREVER_ADDONS:-/Applications/World of Warcraft/_forever_/Interface/AddOns}/DaylightHealerAuras"
mkdir -p "$DEST"
rsync -a --delete --include='DaylightHealerAuras.toc' --include='*.lua' --include='LICENSE*' \
    --include='media/***' --exclude='*' ./ "$DEST/"
sed -i.bak "s/@project-version@/dev/" "$DEST/DaylightHealerAuras.toc" && rm -f "$DEST/DaylightHealerAuras.toc.bak"
echo "installed to $DEST"
