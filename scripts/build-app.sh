#!/bin/bash
# ResidentPiano.app を build/ に組み立てる。
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-sfizz.sh
swift build --configuration release --product ResidentPiano
BIN="$(swift build --configuration release --show-bin-path)"

rm -rf build/ResidentPiano.app
CONTENTS=build/ResidentPiano.app/Contents
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN/ResidentPiano" "$CONTENTS/MacOS/"
strip -x "$CONTENTS/MacOS/ResidentPiano"
cp Sources/ResidentPiano/Info.plist "$CONTENTS/"

# swift build は、使った SDK の版として対応する最低の macOS の版を記録することがある。
# そのままだと画面が古い macOS 向けの互換表示になるので、実際の版に直す。
vtool -set-build-version macos "$(plutil -extract LSMinimumSystemVersion raw "$CONTENTS/Info.plist")" \
    "$(xcrun --sdk macosx --show-sdk-version)" -replace \
    -output "$CONTENTS/MacOS/ResidentPiano" "$CONTENTS/MacOS/ResidentPiano"

cp -R Sources/ResidentPiano/Resources/Catalog Sources/ResidentPiano/Resources/Icons "$CONTENTS/Resources/"
cp .deps/sfizz/LICENSE "$CONTENTS/Resources/sfizz-LICENSE.txt"

ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z $size $size Design/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" > /dev/null
    sips -z $((size * 2)) $((size * 2)) Design/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil --convert icns "$ICONSET" --output "$CONTENTS/Resources/AppIcon.icns"

codesign --force --sign - build/ResidentPiano.app
echo build/ResidentPiano.app
