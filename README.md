# ResidentPiano

Mac につないだ MIDI キーボードを、いつでもすぐ弾ける楽器にする常駐アプリです。Arturia のキーボードに合わせて作っています。

- **つなげば鳴る** — キーボードの電源が後から入っても自動で検知します。
- **待っている間は軽い** — 弾いていないときは音声出力を止め、キーボードが抜けたら音源もメモリから手放します。
- **止まらない** — 他のアプリからの終了要求は断り、強制終了されても launchd がすぐに起動し直します。
- **89 種類の楽器** — ピアノ、エレピ、チェンバロ、オルガン、マレット、弦、管、ギター、ベース、シンセ、打楽器、民族楽器。使うものだけをダウンロードします。
- **どの鍵盤でも鳴る** — もとの楽器の音域の外でも、すべての鍵盤で音が出ます。
- **画面で分かる切り替え** — ショートカットキーを押すと、使える楽器が分類ごとに並んだ一覧が画面に出ます。上下左右に動かして選びます。
- **いつも最大の音量** — アプリの中の音量は常に最大です。音の大きさは Mac の音量で決まります。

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
| ⌃⌥⌘← / ⌃⌥⌘→ | 一覧で左 / 右の楽器。端まで行くと隣の行へ続く |
| ⌃⌥⌘↑ / ⌃⌥⌘↓ | 一覧で上 / 下の楽器（分類の移動） |
| ⌃⌥⌘N / ⌃⌥⌘P | 次の楽器 / 前の楽器（→ / ← と同じ） |
| ⌃⌥⌘1 〜 9 | メニューの上から 1 〜 9 番目の楽器 |
| ⌃⌥⌘I | 今の楽器を表示 |
| ⌃⌥⌘M | 一時停止 / 再開（DAW などでキーボードを使うとき） |

キーボードからプログラムチェンジを送っても楽器を選べます（0 がメニューの一番上）。

## 仕組み

| 状態 | 音源 | 音声出力 |
| --- | --- | --- |
| キーボードなし・一時停止中 | 持たない（15 秒後に手放す） | 止まっている |
| キーボードあり・弾いていない | 先頭だけをメモリに置く | 止まっている |
| 演奏中 | 続きをディスクから流す | 動いている（128 フレーム） |

抜き差しは CoreMIDI の通知で知るので、定期的な確認はしません。無音が 60 秒続くと音声出力を止め、次の打鍵で動かします。止まっていた後の最初の 1 音だけは、出力が動き出すまでわずかに遅れます。

もとの音源に音がない鍵盤は、次の順に補います。

1. 音域の両端の録音を、88 鍵のピアノの範囲の中で、1 オクターブ先まで正しい音程で引き延ばす。
2. さらに外側の鍵盤は、オクターブ単位でずらして音域に収める。音名は変わらない。

打楽器は音程に意味がないので引き延ばさず、2 だけを使います。音域のすぐ外に息の音や弦をこする音などの効果音が入っている楽器では、効果音の代わりに音程のある音を鳴らします。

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

楽器を足すときは `Catalog/instruments.json` に書き、`scripts/build_catalog.py` を実行します。必要なファイルだけで鳴ることを確かめ、音量をそろえた値を書き出します。鍵盤ごとに音量のむらがある音源は、`scripts/build_overlays.py` で補正した SFZ を `Catalog/overlays/` に作ります。録音そのものは変えません。

`scripts/build_catalog.py` は、音域の外を補った SFZ（`<id>.wide.sfz`）も作り、128 鍵のすべてが、どの強さで何度弾いても鳴ることを確かめます。`Catalog/instruments.json` では、楽器ごとに次の指定ができます。

- `kit` — 打楽器のように、鍵盤ごとに別の音が並んでいる楽器。
- `fill` — `kit` の中で音が出ない鍵盤と、代わりに鳴らす鍵盤。
- `keep` — 音域の外にあるが、残しておく鍵盤の範囲（バグパイプの持続低音）。
- `patch` — もとの SFZ の書き間違いの訂正（録音ごとの、正しい値）。

音源を選ぶ基準は次のとおりです。

- 再配布と演奏での利用が認められていて、GitHub から 1 ファイルずつ取得できる。
- 強弱のある楽器は、ほぼすべての鍵盤に、強さの違う録音か同じ強さの別の録音が 2 つ以上ある。オルガン・チェンバロ・笛・リード楽器のように強さで音色があまり変わらない楽器とシンセは、録音の間隔が狭い。
- 音程が合っていて、隣り合う鍵盤で音量が大きく変わらない（補正した後の値で判断する）。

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
| [jSteelDrum](https://github.com/sfzinstruments/jlearman.SteelDrum) | Jeff Learman | Unlicense |
| [Bigcat Cello](https://github.com/sfzinstruments/karoryfer-bigcat.cello) | Karoryfer Samples | CC0 1.0 |
| [Button Accordion HN](https://github.com/freepats/button-accordion-HN) | FreePats project | CC0 1.0 |
| [Bagpipe](https://github.com/freepats/bagpipe) | FreePats project | CC0 1.0 |
| [Cithara Barbarica](https://github.com/sfzinstruments/cithara-barbarica) | sfzinstruments | CC0 1.0 |
| [Weresax](https://github.com/sfzinstruments/karoryfer.weresax) | Karoryfer Samples | CC0 1.0 |
| [Shinyguitar](https://github.com/sfzinstruments/karoryfer.shinyguitar) | Karoryfer Samples | CC0 1.0 |
| [Electric Guitar FSBS (clean)](https://github.com/freepats/electric-guitar-FSBS-clean) | FreePats project | CC0 1.0 |
| [Electric Guitar FSBS (distortion 1)](https://github.com/freepats/electric-guitar-FSBS-dist1) | FreePats project | CC0 1.0 |
| [Electric Guitar FSBS (distortion 2)](https://github.com/freepats/electric-guitar-FSBS-dist2) | FreePats project | CC0 1.0 |
| [Black And Green Guitars](https://github.com/sfzinstruments/karoryfer.black-and-green-guitars) | Karoryfer Samples | CC0 1.0 |
| [Fashionbass](https://github.com/sfzinstruments/karoryfer.fashionbass) | Karoryfer Samples | CC0 1.0 |
| [Swagbass](https://github.com/sfzinstruments/karoryfer.swagbass) | Karoryfer Samples | CC0 1.0 |
| [Growlybass](https://github.com/sfzinstruments/karoryfer.growlybass) | Karoryfer Samples | CC0 1.0 |
| [Pastabass](https://github.com/sfzinstruments/karoryfer.pastabass) | Karoryfer Samples | CC0 1.0 |
| [Ergo EUB](https://github.com/sfzinstruments/karoryfer.ergo) | Karoryfer Samples | CC0 1.0 |
| [New Age](https://github.com/freepats/new-age) | FreePats project | CC0 1.0 |
| [Synth Pad Bowed](https://github.com/freepats/synth-pad-bowed) | FreePats project | CC0 1.0 |
| [Synth Soundtrack](https://github.com/freepats/synth-soundtrack) | FreePats project | CC0 1.0 |
| [Synth Brass 1](https://github.com/freepats/synth-brass-1) | FreePats project | CC0 1.0 |
| [Synth Square](https://github.com/freepats/synth-square) | FreePats project | CC0 1.0 |
| [Synth Bass 2](https://github.com/freepats/synth-bass-2) | FreePats project | CC0 1.0 |
| [Virtuosity Drums](https://github.com/sfzinstruments/virtuosity_drums) | Versilian Studios / Karoryfer Samples | CC0 1.0 |
| [World Percussion](https://github.com/freepats/world-percussion) | FreePats project | CC0 1.0 |

音源エンジンには [sfizz](https://github.com/sfztools/sfizz)（BSD 2-Clause）を使っています。
