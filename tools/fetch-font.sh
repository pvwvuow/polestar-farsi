#!/bin/sh
# Fetch the pinned Vazirmatn variable font used by the addon zip.
# The font binary is not stored in this repository. It is licensed under
# the SIL Open Font License 1.1 and the license text ships in the zip at
# PolestarFarsi/Fonts/OFL.txt.
set -eu

cd "$(dirname "$0")/.."
mkdir -p addon/PolestarFarsi/Fonts

url="https://raw.githubusercontent.com/rastikerdar/vazirmatn/6e553e33489a8f9dfaccc76860a2e3f3c1e66de7/fonts/variable/Vazirmatn%5Bwght%5D.ttf"
out="addon/PolestarFarsi/Fonts/Vazirmatn.ttf"
want="696249a2c74b39ffdef55de4df2809c5b639d3ff80d618d8160a095d2fd49dca"

curl -fsSL "$url" -o "$out"
echo "$want  $out" | sha256sum -c -

# WoWFA merged chat face, pinned from the WoWFA repo (same binary that
# ships in WoWFA; OFL, license beside it as WoWFAChat-OFL.txt).
url2="https://raw.githubusercontent.com/pvwvuow/wowfa2/46800b91454cdff9ebcfb2f05d87c1837c1f2bc5/addon/WoWFA/Fonts/WoWFAChat.ttf"
out2="addon/PolestarFarsi/Fonts/WoWFAChat.ttf"
want2="e76335661602001522c33525d4317f33752205bcb8160e66239ca9a05e89aae2"
curl -fsSL "$url2" -o "$out2"
echo "$want2  $out2" | sha256sum -c -
