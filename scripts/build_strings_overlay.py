#!/usr/bin/env python3
"""VSCO 2 CE の弦 4 セクションを 1 台の鍵盤に並べた「ストリングス」の SFZ を作る。

使い方: build_strings_overlay.py <VSCO-2-CE の SFZ ブランチの場所> <出力 sfz>
"""
import re
import sys
from pathlib import Path

# (元の SFZ, 受け持つ低い鍵盤, 高い鍵盤, 音量の補正 dB)。補正は中央付近の和音の音量を実測してそろえた値。
SECTIONS = [
    ("ContrabassSusVB.sfz", 24, 35, 0.0),
    ("CelloEnsSusVib.sfz", 36, 54, 0.0),
    ("ViolaEnsSusVib.sfz", 55, 66, -3.0),
    ("ViolinEnsSusVib.sfz", 67, 98, 9.0),
]


def regions(path: Path):
    text = re.sub(r"//[^\n]*", "", path.read_text(encoding="utf-8", errors="replace"))
    default_path = re.search(r"default_path=([^\n]+)", text).group(1).strip().replace("\\", "/")
    for block in re.split(r"<region>", text)[1:]:
        block = re.split(r"<\w+>", block)[0]
        opcodes = dict(re.findall(r"(\w+)=([^\n]+?)(?=\s+\w+=|\s*\n|\s*$)", block))
        opcodes["sample"] = default_path + opcodes["sample"].strip()
        yield opcodes


def main() -> None:
    root, output = Path(sys.argv[1]), Path(sys.argv[2])
    lines = [
        "// ストリングス（コントラバス・チェロ・ビオラ・バイオリンを鍵盤に並べたもの）",
        "// 音源: VSCO 2 Community Edition (CC0 1.0) — Versilian Studios",
        "// scripts/build_strings_overlay.py が作る。手で編集しない。",
        "",
        "<global>",
        "ampeg_attack=0.02",
        "ampeg_release=0.9",
    ]
    for name, low, high, gain in SECTIONS:
        found = list(regions(root / name))
        top = max(int(r["hikey"]) for r in found)
        lines += ["", f"<group> // {name}", f"group_volume={gain}"]
        for opcodes in found:
            lokey, hikey = int(opcodes["lokey"]), int(opcodes["hikey"])
            if hikey == top:  # 最高音の録音を、受け持ちの上端まで引き延ばす。
                hikey = max(hikey, high)
            lokey, hikey = max(lokey, low), min(hikey, high)
            if lokey > hikey:
                continue
            opcodes.update(lokey=str(lokey), hikey=str(hikey))
            lines += ["<region>"] + [f"{key}={value}" for key, value in opcodes.items()]
    output.write_text("\n".join(lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
