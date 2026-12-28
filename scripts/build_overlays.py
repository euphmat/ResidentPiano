#!/usr/bin/env python3
"""元の SFZ を手直しした SFZ を Catalog/overlays/ に作る。録音そのものには手を加えない。

- LEVELED: 録音ごとの音量のむらをならす。録音の聴感音量を測り、音の高さと強さに沿った
  なだらかな曲線からの外れを volume で打ち消す。音域による自然な強弱は残る。
- STRINGS: VSCO 2 CE の弦 4 セクションを、奏法ごとに 1 台の鍵盤に並べる。

使い方: build_overlays.py --sources <音源を置いた場所> [出力名 ...]
  置き場所は build_catalog.py と同じ。LEVELED と、並べた弦の奏法には numpy・scipy・soundfile が要る。
"""
import argparse
import json
import posixpath
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAX_CORRECTION = 18.0  # dB
REGISTER = 0.5  # 音域による強弱を残す割合

# 出力名: (音源, 元の SFZ, 加える <global> の内容)
LEVELED = {
    "viola.sfz": ("vsco", "ViolaEnsSusVib.sfz", {}),
    "violins.sfz": ("vsco", "ViolinEnsSusVib.sfz", {}),
    "oboe.sfz": ("vsco", "OboeSusVib.sfz", {}),
    "bassoon.sfz": ("vsco", "BassoonSus.sfz", {}),
    "trombone.sfz": ("vsco", "TromboneSus.sfz", {}),
    "tuba.sfz": ("vsco", "TubaSus.sfz", {}),
    "harmon-trumpet.sfz": ("vsco", "TrumpetHarmonMuteSus.sfz", {}),
    "muted-trumpet.sfz": ("vsco", "TrumpetStraightMuteSus.sfz", {}),
    "muted-horn.sfz": ("vsco", "FHornMute.sfz", {}),
    "kawai-grand.sfz": ("vcsl", "Chordophones/Zithers/Grand Piano, Kawai.sfz", {}),
    "french-harpsichord.sfz": ("vcsl", "Chordophones/Zithers/Harpsichord, French.sfz", {}),
    "lute-harpsichord.sfz": ("vcsl", "Chordophones/Zithers/Harpsichord, English - Lute.sfz", {}),
    "quiet-organ.sfz": ("vcsl", "Aerophones/Edge-blown Aerophones/Pipe Organ - Quiet.sfz", {}),
    "alto-recorder.sfz": ("vcsl", "Aerophones/Edge-blown Aerophones/Baroque Alto Recorder - SusVib.sfz", {}),
    "tenor-recorder.sfz": ("vcsl", "Aerophones/Edge-blown Aerophones/Baroque Tenor Recorder - SusVib.sfz", {}),
    "balafon.sfz": ("vcsl", "Idiophones/Struck Idiophones/Balafon - Traditional Mallet.sfz", {}),
    "dan-tranh.sfz": ("vcsl", "Chordophones/Zithers/Dan Tranh - Normal.sfz", {}),
    "solo-cello.sfz": ("bigcat", "Programs/vc_arco_sus_map.sfz", {"ampeg_attack": "0.02", "ampeg_release": "0.4"}),
    "cello-pizzicato.sfz": ("bigcat", "Programs/vc_pizz_basic.sfz", {"ampeg_release": "0.4"}),
    "bowed-bass.sfz": ("rubner", "d_smolken_rubner_bass_arco.sfz", {}),
}

# 出力名: (説明, 立ち上がりの秒数, 余韻の秒数, 各セクションの SFZ の末尾, 音量の補正 dB)
# 補正が None のものは、LEVELED と同じ方法で 4 セクションを通してならす。
STRINGS = {
    "strings.sfz": ("ストリングス", 0.02, 0.9, ("SusVB", "SusVib", "SusVib", "SusVib"), (0.0, 0.0, -3.0, 9.0)),
    "strings-tremolo.sfz": ("ストリングスのトレモロ", 0.02, 0.9, ("Trem",) * 4, None),
    "strings-spiccato.sfz": ("ストリングスのスピッカート", 0.001, 3.0, ("Spic",) * 4, None),
    "strings-pizzicato.sfz": ("ストリングスのピチカート", 0.001, 4.0, ("Pizz",) * 4, None),
}
# (セクション, 受け持つ低い鍵盤, 高い鍵盤)
SECTIONS = [("Contrabass", 24, 35), ("CelloEns", 36, 54), ("ViolaEns", 55, 66), ("ViolinEns", 67, 98)]


def parse(path: Path, base: str = "") -> tuple[dict[str, str], list[dict[str, str]]]:
    """SFZ を読み、<global> の内容と、<group> の内容を合わせた <region> の一覧を返す。"""
    text = re.sub(r"//[^\n]*", "", path.read_text(encoding="utf-8", errors="replace"))
    default_path, shared, group, found = "", {}, {}, []
    for header, block in re.findall(r"<(\w+)>([^<]*)", text):
        opcodes = dict(re.findall(r"(\w+)=([^\n]+?)(?=\s+\w+=|\s*\n|\s*$)", block))
        opcodes.pop("group_label", None)
        if header == "control":
            default_path = opcodes.get("default_path", "").strip()
        elif header == "global":
            shared, group = opcodes, {}
        elif header == "group":
            group = opcodes
        elif header == "region":
            sample = (default_path + opcodes["sample"].strip()).replace("\\", "/")
            opcodes["sample"] = posixpath.normpath(posixpath.join(base, sample))
            found.append({**group, **opcodes})
    return shared, found


def loudness(path: Path, offset: int) -> float:
    """録音の聴感音量 (dB)。K 特性をかけた 0.3 秒ごとの音量の、鳴り始めから 1 秒での最大。"""
    import numpy as np
    import soundfile
    from scipy.signal import bilinear, lfilter

    data, rate = soundfile.read(path, frames=soundfile.info(path).samplerate, start=offset, always_2d=True)
    # ITU-R BS.1770 の 2 段の特性を、録音のサンプリング周波数に合わせて作る。
    w0, q, gain = 2 * np.pi * 1681.97, 0.70718, 10 ** (3.99984 / 20)
    shelf = bilinear([gain, gain ** 0.4996667 * w0 / q, w0 ** 2], [1, w0 / q, w0 ** 2], rate)
    w1 = 2 * np.pi * 38.135
    highpass = bilinear([1, 0, 0], [1, w1 / 0.50033, w1 ** 2], rate)
    power = (lfilter(*highpass, lfilter(*shelf, data, axis=0), axis=0) ** 2).mean(axis=1)
    window = min(len(power), int(0.3 * rate))
    total = np.concatenate([[0.0], np.cumsum(power)])
    return float(10 * np.log10(((total[window:] - total[:-window]) / window).max() + 1e-12))


def level(root: Path, regions: list[dict[str, str]]) -> None:
    """音の高さの 2 次式と強さの 2 次式で音量をなぞり、外れた分を volume で打ち消す。

    音域による強弱は、鍵盤で弾いて低い音や高い音が埋もれないよう半分だけ残す。
    """
    import numpy as np

    played = [r for r in regions if r.get("trigger", "attack") == "attack"]
    pitch = np.array([float(r.get("pitch_keycenter", 60)) for r in played])
    pitch = (pitch - pitch.mean()) / 12
    force = np.array([(velocity(r, "lo") + velocity(r, "hi")) / 254 for r in played])
    now = np.array([loudness(root / r["sample"], int(r.get("offset", 0))) + float(r.get("volume", 0))
                    for r in played])
    columns = [np.ones_like(pitch), pitch, pitch ** 2]
    columns += [force ** n for n in range(1, min(3, len(set(force.round(2)))))]
    matrix = np.stack(columns, axis=1)
    weight = np.ones_like(now)
    for _ in range(10):  # 外れた録音に引きずられないよう、外れるほど軽く扱う。
        root_weight = np.sqrt(weight)
        factors = np.linalg.lstsq(matrix * root_weight[:, None], now * root_weight, rcond=None)[0]
        weight = 1 / np.maximum(1, np.abs(now - matrix @ factors) / 2)
    factors[1:3] *= REGISTER
    for region, change in zip(played, np.clip(matrix @ factors - now, -MAX_CORRECTION, MAX_CORRECTION)):
        region["volume"] = f"{float(region.get('volume', 0)) + change:.1f}"


def velocity(region: dict[str, str], side: str) -> float:
    """録音が受け持つ強さの範囲の端。クロスフェードは中間を境目とみなす。"""
    name, fade = f"{side}vel", "xfin" if side == "lo" else "xfout"
    if f"{fade}_lovel" in region:
        return (float(region[f"{fade}_lovel"]) + float(region[f"{fade}_hivel"])) / 2
    return float(region.get(name, 0 if side == "lo" else 127))


def write(regions: list[dict[str, str]]) -> list[str]:
    return [line for r in regions for line in ["<region>", *(f"{key}={value}" for key, value in r.items())]]


def leveled(sources: Path, name: str) -> str:
    source, sfz, extra = LEVELED[name]
    definition = json.loads((ROOT / "Catalog/instruments.json").read_text(encoding="utf-8"))
    instrument = next(i for i in definition["instruments"] if i["sfz"] == name)
    origin = definition["sources"][source]
    shared, regions = parse(sources / source / sfz, posixpath.dirname(sfz))
    # 楽器の音域の外に置かれた効果音などは除く。
    regions = [r for r in regions
               if int(r["hikey"]) >= instrument["low"] and int(r["lokey"]) <= instrument["high"]]
    level(sources / source, regions)
    lines = [
        f"// {sfz} の録音ごとの音量のむらをならしたもの",
        f"// 音源: {origin['credit']} ({origin['license']})",
        "// scripts/build_overlays.py が作る。手で編集しない。",
        "",
        "<global>",
        *(f"{key}={value}" for key, value in {**shared, **extra}.items()),
    ]
    return "\n".join(lines + write(regions)) + "\n"


def strings(sources: Path, title: str, attack: float, release: float, suffixes, gains) -> str:
    root = sources / "vsco"
    lines = [
        f"// {title}（コントラバス・チェロ・ビオラ・バイオリンを鍵盤に並べたもの）",
        "// 音源: VSCO 2 Community Edition (CC0 1.0) — Versilian Studios",
        "// scripts/build_overlays.py が作る。手で編集しない。",
        "",
        "<global>",
        f"ampeg_attack={attack}",
        f"ampeg_release={release}",
    ]
    sections = []
    for (section, low, high), suffix in zip(SECTIONS, suffixes):
        found = parse(root / f"{section}{suffix}.sfz")[1]
        top = max(int(r["hikey"]) for r in found)
        kept = []
        for region in found:
            lokey, hikey = int(region["lokey"]), int(region["hikey"])
            if hikey == top:  # 最高音の録音を、受け持ちの上端まで引き延ばす。
                hikey = max(hikey, high)
            lokey, hikey = max(lokey, low), min(hikey, high)
            if lokey <= hikey:
                region.update(lokey=str(lokey), hikey=str(hikey))
                kept.append(region)
        sections.append(kept)
    if gains is None:
        level(root, [region for section in sections for region in section])
        gains = (0.0,) * 4
    for (section, _, _), suffix, kept, gain in zip(SECTIONS, suffixes, sections, gains):
        lines += ["", f"<group> // {section}{suffix}.sfz", f"group_volume={gain}", *write(kept)]
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--sources", type=Path, required=True)
    parser.add_argument("names", nargs="*")
    options = parser.parse_args()
    for name in options.names or [*LEVELED, *STRINGS]:
        if name in LEVELED:
            text = leveled(options.sources, name)
        else:
            text = strings(options.sources, *STRINGS[name])
        (ROOT / "Catalog/overlays" / name).write_text(text, encoding="utf-8")


if __name__ == "__main__":
    main()
