#!/usr/bin/env bash
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

echo "📦 Packaging Universal Media & File Downloader..."

# 1. Sync source files into dist/
mkdir -p dist
cp -r background content popup offscreen icons lib dist/
cp manifest.json LICENSE dist/

# 2. Package into zip (Chrome/Edge/Brave) and xpi (Firefox) archives
rm -f Universal-Media-Downloader.zip Universal-Media-Downloader.xpi SHA256SUMS
cd dist
zip -r ../Universal-Media-Downloader.zip . -x ".*" -x "__MACOSX" > /dev/null
cp ../Universal-Media-Downloader.zip ../Universal-Media-Downloader.xpi
cd ..
sha256sum Universal-Media-Downloader.zip Universal-Media-Downloader.xpi > SHA256SUMS

echo "✅ Package created successfully: Universal-Media-Downloader.zip ($(du -h Universal-Media-Downloader.zip | cut -f1))"
echo "✅ Firefox XPI created successfully: Universal-Media-Downloader.xpi ($(du -h Universal-Media-Downloader.xpi | cut -f1))"
echo "📂 Unpacked folder ready at: $DIR/dist"

