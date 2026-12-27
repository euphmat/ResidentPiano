#!/bin/bash
# 常駐をやめて、アプリと設定を消す。ダウンロードした音源は残す（場所は最後に表示する）。
set -euo pipefail

launchctl bootout "gui/$(id -u)/com.euphmat.ResidentPiano" 2> /dev/null || true
rm -f "${HOME:?}/Library/LaunchAgents/com.euphmat.ResidentPiano.plist"
rm -f "${HOME:?}/Library/Application Support/ResidentPiano/com.euphmat.ResidentPiano.plist"
rm -rf /Applications/ResidentPiano.app
defaults delete com.euphmat.ResidentPiano 2> /dev/null || true
echo "ResidentPiano を削除しました。"
echo "音源も不要なら、このフォルダをゴミ箱に入れてください: $HOME/Library/Application Support/ResidentPiano"
