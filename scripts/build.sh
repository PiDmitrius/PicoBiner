#!/bin/sh
# Builds build/PicoBiner.app (arm64 + x86_64, macOS 15+) with the stock Command Line Tools and signs it locally.
# The argument is a codesign identity from the keychain; without it the signature is ad-hoc. No network needed.
set -eu
cd "$(dirname "$0")/.."
[ "$(uname -s)" = Darwin ] || { echo "build.sh: macOS only" >&2; exit 2; }
[ $# -le 1 ] || { echo "usage: scripts/build.sh [SIGNING_IDENTITY]" >&2; exit 2; }
identity=${1:--}

app=build/PicoBiner.app
bin=$app/Contents/MacOS/PicoBiner
rm -rf build
mkdir -p "$app/Contents/MacOS" build/module-cache
cp Info.plist "$app/Contents/Info.plist"

# Icon: 16 and 32 px come from their own SVGs, larger sizes from the 1024 one.
iconset=build/PicoBiner.iconset
mkdir -p "$iconset" "$app/Contents/Resources"
png() {
  sips -s format png -z "$2" "$2" "Resources/$1" --out "$iconset/$3" >/dev/null
  [ "$(sips -g pixelWidth "$iconset/$3" | awk '/pixelWidth/ {print $2}')" = "$2" ] || { echo "build.sh: $3 is not $2 px" >&2; exit 1; }
}
png PicoBiner-16.svg 16 icon_16x16.png
png PicoBiner-32.svg 32 icon_16x16@2x.png
png PicoBiner-32.svg 32 icon_32x32.png
png PicoBiner.svg 64 icon_32x32@2x.png
png PicoBiner.svg 128 icon_128x128.png
png PicoBiner.svg 256 icon_128x128@2x.png
png PicoBiner.svg 256 icon_256x256.png
png PicoBiner.svg 512 icon_256x256@2x.png
png PicoBiner.svg 512 icon_512x512.png
png PicoBiner.svg 1024 icon_512x512@2x.png
iconutil -c icns "$iconset" -o "$app/Contents/Resources/PicoBiner.icns"
rm -rf "$iconset"
for arch in arm64 x86_64; do
  swiftc -swift-version 5 -O -target "$arch-apple-macos15.0" -module-cache-path build/module-cache \
    -module-name PicoBiner Sources/Core/*.swift Sources/macOS/*.swift -o "build/PicoBiner-$arch"
done
lipo -create build/PicoBiner-arm64 build/PicoBiner-x86_64 -output "$bin"
rm -rf build/PicoBiner-arm64 build/PicoBiner-x86_64 build/module-cache
codesign --force --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"

foreign=$(otool -L "$bin" | grep -v ':$' | awk '{print $1}' | grep -Ev '^(/usr/lib/|/System/Library/)' || true)
[ -z "$foreign" ] || { echo "build.sh: non-system dependencies: $foreign" >&2; exit 1; }

lipo -archs "$bin"
codesign -dv "$app" 2>&1 | grep -E '^(Identifier|Authority|Signature)='
shasum -a 256 "$bin"
du -sk "$app"
