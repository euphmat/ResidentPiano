#!/bin/bash
# 組み立てたアプリを実際に常駐させ、終了要求・強制終了・キーボードの抜き差し・メモリを確かめる。
#
# 使い方: Tests/e2e/run.sh <ResidentPiano.app> <wurlitzer を入れた音源のフォルダ>
# RESIDENTPIANO_SOURCE_HOST に、cp80 の取得元を渡す。画面の写しを build/ に残す。
# 設定と launchd の登録を書き換えるので、CI でだけ使う。
set -uo pipefail
cd "$(dirname "$0")/../.."

APP="$1"
INSTRUMENTS="$2"
LABEL=com.euphmat.ResidentPiano
DOMAIN="gui/$(id -u)"
START="$(date '+%Y-%m-%d %H:%M:%S')"
FAILED=0

check() { if eval "$2"; then echo "✓ $1"; else echo "✗ $1"; FAILED=1; fi; }
agent_pid() { launchctl print "$DOMAIN/$LABEL" 2> /dev/null | awk '$1 == "pid" { print $3; exit }'; }
logs() { log show --start "$START" --style compact --predicate "subsystem == \"$LABEL\"" 2> /dev/null; }
wait_for() { for _ in $(seq 1 "$2"); do eval "$1" && return 0; sleep 0.5; done; return 1; }
wait_log() { wait_for "logs | grep -q '$1'" "${2:-20}"; }
memory() { footprint "$1" 2> /dev/null | awk '/phys_footprint:/ { print $2, $3; exit }'; }

swiftc -O Tools/fake-keyboard/main.swift -o build/fake-keyboard || exit 1

SUPPORT="$HOME/Library/Application Support/ResidentPiano/Instruments"
mkdir -p "$SUPPORT"
cp -R "$INSTRUMENTS"/. "$SUPPORT/"
defaults write "$LABEL" didOfferFirstDownload -bool true
defaults write "$LABEL" idleSeconds -float 5
defaults write "$LABEL" unfinishedDownloads -array cp80
launchctl setenv RESIDENTPIANO_ALLOW_VIRTUAL_MIDI 1
launchctl setenv RESIDENTPIANO_SOURCE_HOST "$RESIDENTPIANO_SOURCE_HOST"

echo "== 常駐の開始"
open "$APP"
check "launchd の管理下で起動する" 'wait_for "[[ -n \$(agent_pid) ]]" 30'
check "前に取り終えていなかった音源を、続きから取る" 'wait_log "音源を追加しました: cp80"'
sleep 3
PID="$(agent_pid)"
echo "   キーボードを待っているときのメモリ: $(memory "$PID")"

echo "== 終了要求と強制終了"
osascript -e "tell application id \"$LABEL\" to quit" 2>&1 | sed 's/^/   osascript: /' &
check "外部からの終了要求を断る" 'wait_log "外部からの終了要求を断りました" 10 && [[ "$(agent_pid)" == "$PID" ]]'
for signal in KILL TERM; do
    OLD="$(agent_pid)"
    SECONDS=0
    kill -"$signal" "$OLD"
    check "SIG$signal の後に起動し直す" 'wait_for "[[ -n \$(agent_pid) && \$(agent_pid) != $OLD ]]" 30'
    echo "   復帰まで約 $SECONDS 秒"
    sleep 2
done

echo "== キーボードの検知と演奏"
build/fake-keyboard "Minilab3 MCU" 1 > /dev/null
check "DAW 操作用のポートはつながない" '! logs | grep -q "キーボード: Minilab3 MCU"'
build/fake-keyboard "Minilab3 MIDI" 12 &
KEYBOARD=$!
check "後から現れたキーボードを検知する" 'wait_log "キーボード: Minilab3 MIDI"'
check "音源を読み込む" 'wait_log "音源を読み込みました"'
if wait_log "音声出力を始めました" 16; then
    echo "✓ 打鍵で音声出力を始める"
    sleep 4
    PID="$(agent_pid)"
    echo "   演奏中のメモリ: $(memory "$PID")  CPU: $(ps -o %cpu= -p "$PID")%"
else
    echo "- 音声出力を始められない（出力デバイスのない環境では正常）"
fi
wait "$KEYBOARD"
check "抜けたことを検知する" 'wait_log "キーボード: なし"'
check "抜けた後に音源を手放す" 'wait_log "音源を手放しました" 50'
PID="$(agent_pid)"
echo "   手放した後のメモリ: $(memory "$PID")"
BEFORE="$(ps -o cputime= -p "$PID")"
sleep 20
echo "   待機 20 秒の間の CPU 時間: $BEFORE → $(ps -o cputime= -p "$PID")"

echo "== 設定画面"
open "$APP"
sleep 3
screencapture -x build/settings.png
check "設定画面の制約がぶつからない" '! log show --start "$START" --predicate "process == \"ResidentPiano\"" | grep -q "satisfy constraints"'

echo "== 上下左右での楽器選び"
# 一覧の見た目を確かめるため、すべての楽器を取得済みに見せかける。
python3 - "$APP" "$SUPPORT" << 'PYTHON'
import json, pathlib, sys
catalog = json.loads(next(pathlib.Path(sys.argv[1]).rglob("catalog.json")).read_text(encoding="utf-8"))
for instrument in catalog["instruments"]:
    folder = pathlib.Path(sys.argv[2], instrument["id"])
    folder.mkdir(exist_ok=True)
    (folder / ".complete").write_text(catalog["sources"][instrument["source"]]["commit"])
PYTHON
OLD="$(agent_pid)"
kill -TERM "$OLD"
wait_for "[[ -n \$(agent_pid) && \$(agent_pid) != $OLD ]]" 30
sleep 3
press() {
    osascript -e "tell application \"System Events\" to key code $1 using {control down, option down, command down}" 2>&1 | head -2
    sleep 0.7
}
selected() { defaults read "$LABEL" instrument; }
FIRST="$(selected)"
press 124
screencapture -x build/hud-right.png
check "→ で隣の楽器へ移る" '[[ "$(selected)" != "$FIRST" ]]'
press 123
check "← でもとの楽器へ戻る" '[[ "$(selected)" == "$FIRST" ]]'
press 125
press 125
press 125
screencapture -x build/hud-down.png
check "↓ で別の分類の楽器へ移る" '[[ "$(selected)" != "$FIRST" ]]'
press 126
press 126
press 126
check "↑ でもとの楽器へ戻る" '[[ "$(selected)" == "$FIRST" ]]'

echo "== 記録"
logs | tail -40
launchctl bootout "$DOMAIN/$LABEL"
exit "$FAILED"
