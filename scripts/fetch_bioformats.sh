#!/bin/sh
# Download Bio-Formats for MATLAB into third_party/bfmatlab (git-ignored).
#   sh scripts/fetch_bioformats.sh
# Version pinned so every run of the pipeline reads files the same way.
# License: GPL-2.0 (Open Microscopy Environment).
set -e
VERSION=8.5.0
SHA256=7acc8148580685cc7bcac6fcd21e49e4e3a76cf5056ff6d5281a5eca42e47462

PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$PROJECT/third_party"
mkdir -p "$DEST/bfmatlab_download"
ZIP="$DEST/bfmatlab_download/bfmatlab-$VERSION.zip"

curl -sSL -o "$ZIP" "https://downloads.openmicroscopy.org/bio-formats/$VERSION/artifacts/bfmatlab.zip"
echo "$SHA256  $ZIP" | shasum -a 256 -c -
unzip -q -o "$ZIP" -d "$DEST"
echo "Bio-Formats $VERSION -> $DEST/bfmatlab"
