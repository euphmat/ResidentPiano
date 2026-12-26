#!/bin/bash
# ビルドして「アプリケーション」フォルダへ入れ、常駐を始める。更新のときも同じコマンドでよい。
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh

launchctl bootout "gui/$(id -u)/com.euphmat.ResidentPiano" 2> /dev/null || true
rm -rf /Applications/ResidentPiano.app
cp -R build/ResidentPiano.app /Applications/
open /Applications/ResidentPiano.app
echo "常駐を始めました。メニューバーの鍵盤のアイコンを見てください。"
