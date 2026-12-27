#!/bin/bash
# 音源エンジンの土台になる sfizz を、決まった版で静的ライブラリにする。
# 結果は .deps/sfizz/{include,lib} に置き、同じ版がすでにあれば何もしない。
set -euo pipefail

SFIZZ_COMMIT=3af11ddfae02dbd33e272b8949346a8869f455ec
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/.deps/sfizz"
WORK="$ROOT/.deps/work"

if [[ "$(cat "$PREFIX/commit" 2>/dev/null)" == "$SFIZZ_COMMIT" ]]; then
    exit 0
fi

mkdir -p "$WORK"
CMAKE="$(command -v cmake || true)"
if [[ -z "$CMAKE" ]]; then
    # cmake がない Mac でも、Xcode コマンドラインツールの python3 だけで用意できる。
    python3 -m venv "$WORK/venv"
    "$WORK/venv/bin/pip" install --quiet cmake
    CMAKE="$WORK/venv/bin/cmake"
fi

SOURCE="$WORK/sfizz"
if [[ "$(git -C "$SOURCE" rev-parse HEAD 2>/dev/null)" != "$SFIZZ_COMMIT" ]]; then
    rm -rf "$SOURCE"
    git init --quiet "$SOURCE"
    git -C "$SOURCE" fetch --quiet --depth 1 https://github.com/sfztools/sfizz "$SFIZZ_COMMIT"
    git -C "$SOURCE" checkout --quiet FETCH_HEAD
fi

"$CMAKE" -S "$SOURCE" -B "$WORK/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DENABLE_LTO=OFF \
    -DSFIZZ_SHARED=OFF -DSFIZZ_STATIC=ON -DSFIZZ_BUNDLED_STATIC=ON \
    -DSFIZZ_JACK=OFF -DSFIZZ_RENDER=OFF -DSFIZZ_UNRANDOMIZE=OFF
"$CMAKE" --build "$WORK/build" --config Release --parallel

mkdir -p "$PREFIX/include" "$PREFIX/lib"
cp "$SOURCE/src/sfizz.h" "$SOURCE/src/sfizz_message.h" "$PREFIX/include/"
cp "$SOURCE/LICENSE" "$PREFIX/LICENSE"
cp "$(find "$WORK/build" -name 'libsfizz*.a' -size +1000k | head -1)" "$PREFIX/lib/libsfizz.a"
echo "$SFIZZ_COMMIT" > "$PREFIX/commit"
