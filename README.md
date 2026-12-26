# ResidentPiano

Mac につないだ MIDI キーボードを、いつでもすぐ弾ける楽器にする常駐アプリです。Arturia のキーボードに合わせて作っています。

- **つなげば鳴る** — キーボードの電源が後から入っても自動で検知します。
- **待っている間は軽い** — 弾いていないときは音声出力を止め、キーボードが抜けたら音源もメモリから手放します。
- **止まらない** — 他のアプリからの終了要求は断り、強制終了されても launchd がすぐに起動し直します。
- **28 種類の楽器** — グランドピアノ、エレピ、オルガン、弦、管、ギター、シンセ、ドラム。使うものだけをダウンロードします。
- **画面で分かる切り替え** — ショートカットキーで楽器を替えると、絵と名前が画面に出ます。

macOS 13 以降で動きます。

## インストール

Xcode かコマンドラインツール（`xcode-select --install`）が必要です。

```sh
git clone https://github.com/euphmat/ResidentPiano.git
cd ResidentPiano
scripts/install.sh
```

初回は音源エンジンのビルドに数分かかります。終わるとメニューバーに鍵盤のアイコンが出て、最初の音源（ウォームグランド 22 MB、続けてコンサートグランド 748 MB）のダウンロードが始まります。更新も同じコマンドです。やめるときは `scripts/uninstall.sh` を使います。

## ショートカットキー

どのアプリを使っていても効きます。「設定…」で変えられます。

| キー | 操作 |
| --- | --- |
| ⌃⌥⌘N / ⌃⌥⌘P | 次の楽器 / 前の楽器 |
| ⌃⌥⌘1 〜 9 | メニューの上から 1 〜 9 番目の楽器 |
| ⌃⌥⌘I | 今の楽器を表示 |
| ⌃⌥⌘↑ / ⌃⌥⌘↓ | 音量 |
| ⌃⌥⌘M | 一時停止 / 再開（DAW などでキーボードを使うとき） |

キーボードからプログラムチェンジを送っても楽器を選べます（0 がメニューの一番上）。

## 仕組み

| 状態 | 音源 | 音声出力 |
| --- | --- | --- |
| キーボードなし・一時停止中 | 持たない（15 秒後に手放す） | 止まっている |
| キーボードあり・弾いていない | 先頭だけをメモリに置く | 止まっている |
| 演奏中 | 続きをディスクから流す | 動いている（128 フレーム） |

抜き差しは CoreMIDI の通知で知るので、定期的な確認はしません。無音が 60 秒続くと音声出力を止め、次の打鍵で動かします。止まっていた後の最初の 1 音だけは、出力が動き出すまでわずかに遅れます。

```
Sources/RPEngine            音源エンジン（C++、sfizz を利用）
Sources/ResidentPianoCore   カタログ、ダウンロード、MIDI の解釈、設定
Sources/ResidentPiano       macOS アプリ（AppKit、CoreMIDI、launchd）
Catalog/                    楽器の定義。scripts/build_catalog.py が同梱用のカタログを作る
Tools/audit                 音源を実際に鳴らして検査する道具
```

細かな設定は `defaults` で変えられます。変えたら `launchctl kickstart -k gui/$(id -u)/com.euphmat.ResidentPiano` で読み直します。

```sh
defaults write com.euphmat.ResidentPiano idleSeconds -float 300   # 音声出力を止めるまでの無音の秒数
defaults write com.euphmat.ResidentPiano bufferFrames -int 64     # 小さいほど遅延が減り、電力が増える
```

動作の記録は `log show --predicate 'subsystem == "com.euphmat.ResidentPiano"' --last 1h` で読めます。

## 開発

```sh
scripts/build-sfizz.sh   # 最初の 1 回だけ
swift test               # Xcode が必要。コマンドラインツールだけでは XCTest がない
scripts/build-app.sh     # build/ResidentPiano.app を作る
```

楽器を足すときは `Catalog/instruments.json` に書き、`scripts/build_catalog.py` を実行します。必要なファイルだけで鳴ることを確かめ、音量をそろえた値を書き出します。

## 音源とライセンス

音源はどれも再配布と演奏での利用が認められているもので、アプリには含めず、それぞれの公開元から取得します。

| 音源 | 作者 | ライセンス |
| --- | --- | --- |
| [Salamander Grand Piano V3](https://github.com/sfzinstruments/SalamanderGrandPiano) | Alexander Holm | CC BY 3.0 |
| [Headroom Piano](https://github.com/sfzinstruments/BengtNilsson.HeadroomPiano) | Bengt Nilsson | CC BY 4.0 |
| [jRhodes3d](https://github.com/sfzinstruments/jlearman.jRhodes3d) | Jeff Learman | CC BY 4.0 |
| [E-Pianos](https://github.com/sfzinstruments/GregSullivan.E-Pianos) | Greg Sullivan | CC BY 3.0 |
| [Versilian Community Sample Library](https://github.com/sgossner/VCSL) | Versilian Studios | CC0 1.0 |
| [VSCO 2 Community Edition](https://github.com/sgossner/VSCO-2-CE) | Versilian Studios | CC0 1.0 |
| [MTG Solo Saxophones](https://github.com/sfzinstruments/MTG.SoloSax) | Music Technology Group, UPF | CC BY 4.0 |
| [Spanish Classical Guitar](https://github.com/freepats/spanish-classical-guitar) | FreePats project | CC0 1.0 |
| [Electric Guitar FSBS (jazz)](https://github.com/freepats/electric-guitar-FSBS-jazz) | FreePats project | CC0 1.0 |
| [Rubner Double Bass](https://github.com/sfzinstruments/dsmolken.double-bass) | D. Smolken | CC0 1.0 |
| [Synth Strings 2](https://github.com/freepats/synth-strings-2) | FreePats project | CC0 1.0 |
| [Synth Pad Choir](https://github.com/freepats/synth-pad-choir) | FreePats project | CC0 1.0 |
| [MuldjordKit](https://github.com/freepats/muldjordkit) | DrumGizmo / FreePats project | CC BY 4.0 |

音源エンジンには [sfizz](https://github.com/sfztools/sfizz)（BSD 2-Clause）を使っています。
