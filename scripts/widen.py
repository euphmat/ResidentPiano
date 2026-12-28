"""音がない鍵盤を、いちばん近い録音で鳴らすための SFZ を作る。build_catalog.py が使う。

- 音程のある楽器は、音域の両端の録音を 1 オクターブ先まで正しい音程で引き延ばす。ただし、
  88 鍵のピアノの両端は超えない。その先は、鳴らしても耳に聞こえにくい高さになるため。
  それより外側は、エンジンがオクターブ単位で折り返して音域に収める。
- 打楽器（instruments.json の kit）は音程に意味がないので引き延ばさず、折り返しだけを使う。
- 音域のすぐ外に効果音（息の音や弦をこする音）がある楽器では、それを外して音程のある音に替える。

録音そのものにも、元の音域の鳴り方にも手を加えない。ただし、元の SFZ の書き間違いで鳴らない
ところは、instruments.json の patch で正す。
"""
import math
import re
from dataclasses import dataclass, field

OCTAVE = 12
PIANO_LOW, PIANO_HIGH = 21, 108
OPCODE = re.compile(r"(\w+)=(.*?)(?=\s+\w+=|\s*$)")
LEVELS = ("global", "master", "group")
NOTICE = "// 音がない鍵盤を近くの録音で鳴らすもの。scripts/build_catalog.py が作る。手で編集しない。"


@dataclass
class Region:
    line: int  # 書き出した SFZ の中での行
    opcodes: dict[str, str]  # 見出しから受け継いだものも含む
    limited: bool  # 同時に鳴る数の制限を、見出しから受けているか
    low: int = field(init=False)
    high: int = field(init=False)
    center: int = field(init=False)

    def __post_init__(self) -> None:
        self.low = int(self.opcodes.get("lokey", 0))
        self.high = int(self.opcodes.get("hikey", 127))
        self.center = int(self.opcodes.get("pitch_keycenter", 60))

    def covers(self, key: int) -> bool:
        return self.low <= key <= self.high

    @property
    def struck(self) -> bool:
        """鍵盤を押したときに音を出すか。"""
        return self.opcodes.get("trigger", "attack") in ("attack", "first") and self.opcodes["sample"] != "*silence"


def parse(lines: list[str]) -> list[Region]:
    """rp-audit --export の出力（見出しごとに 1 行）を読む。"""
    inherited: dict[str, dict[str, str]] = {level: {} for level in LEVELS}
    regions = []
    for number, line in enumerate(lines):
        header, _, rest = line.partition(">")
        name, opcodes = header[1:], dict(OPCODE.findall(rest))
        if name in LEVELS:
            for level in LEVELS[LEVELS.index(name):]:
                inherited[level] = {}
            inherited[name] = opcodes
        elif name == "region":
            merged = {k: v for level in LEVELS for k, v in inherited[level].items() if k != "polyphony"}
            limited = any("polyphony" in inherited[level] for level in LEVELS)
            regions.append(Region(number, {**merged, **opcodes}, limited))
    return regions


def spans(keys: set[int]) -> list[tuple[int, int]]:
    """続いている鍵盤をまとめて、(低い端, 高い端) の一覧にする。"""
    starts = sorted(k for k in keys if k - 1 not in keys)
    ends = sorted(k for k in keys if k + 1 not in keys)
    return list(zip(starts, ends))


def widen(instrument: dict, exported: str) -> tuple[str | None, int, int]:
    """(読み込む SFZ、エンジンへ渡す低い端、高い端) を返す。元の SFZ のままでよければ None。"""
    lines = exported.splitlines()
    regions = parse(lines)
    low, high = instrument["low"], instrument["high"]
    keep = range(instrument["keep"][0], instrument["keep"][1] + 1) if "keep" in instrument else range(0)
    struck = [r for r in regions if r.struck]
    sounding = {key for r in struck for key in range(r.low, r.high + 1)}

    def center_at(key: int) -> int:
        return min((r.center for r in struck if r.covers(key)), key=lambda center: abs(center - key))

    # 元の SFZ で、音域から切れ目なく続いている鍵盤の端。
    edge_low, edge_high = low, high
    while edge_low - 1 in sounding:
        edge_low -= 1
    while edge_high + 1 in sounding:
        edge_high += 1

    # 録音の高さから 1 オクターブ先まで使う。元の SFZ がもっと先まで引き延ばしていても、音が崩れるので使わない。
    play_low, play_high = edge_low, edge_high
    if not instrument.get("kit"):
        lowest, highest = center_at(edge_low), center_at(edge_high)
        play_low = min(low, lowest, max(PIANO_LOW, lowest - OCTAVE))
        play_high = max(high, highest, min(PIANO_HIGH, highest + OCTAVE))
    if keep:
        play_low, play_high = min(play_low, keep[0]), max(play_high, keep[-1])
    # 奏法を切り替える鍵盤は、演奏では押させない。
    switches = {int(r.opcodes["sw_last"]) for r in regions if "sw_last" in r.opcodes}
    play_low = max([play_low, *(key + 1 for key in switches if key < low)])
    play_high = min([play_high, *(key - 1 for key in switches if key > high)])

    wanted = set(range(play_low, play_high + 1)) - set(range(edge_low, edge_high + 1)) - set(keep)
    effects = [r for r in regions if any(r.covers(key) for key in wanted)]
    added = [(edge_low if first < low else edge_high, first, last) for first, last in spans(wanted)]
    added = [(r, first, last) for edge, first, last in added for r in regions
             if r.covers(edge) and not any(name.startswith(("on_lo", "start_lo")) for name in r.opcodes)]

    patch = instrument.get("patch", {})
    if patch or effects or any(r.limited for r, _, _ in added):
        # 元の SFZ の間違いを正し、効果音を外し、端の録音の受け持ちを広げたものに、丸ごと置き換える。
        for region in regions:
            for name, value in patch.get(region.opcodes["sample"], {}).items():
                lines[region.line] += f" {name}={value}"
        for region, first, last in added:
            lines[region.line] += f" lokey={min(region.low, first)} hikey={max(region.high, last)}"
        dropped = {r.line for r in effects}
        return "\n".join([NOTICE, *(l for n, l in enumerate(lines) if n not in dropped)]) + "\n", play_low, play_high

    copies = [{**r.opcodes, "lokey": str(first), "hikey": str(last)} for r, first, last in added]
    for key, source in instrument.get("fill", {}).items():
        # 打楽器の中で欠けている鍵盤。重ねた無音の録音に止められないよう、同時に鳴る数の制限は外す。
        copies += [{**{k: v for k, v in r.opcodes.items() if k != "note_polyphony"}, "lokey": key, "hikey": key}
                   for r in struck if r.covers(source)]
    if not copies:
        return None, play_low, play_high
    name = instrument["sfz"].rsplit("/", 1)[-1]
    text = [NOTICE, f'#include "{name}"', "", "<control>", "<global>"]
    text += ["<region> " + " ".join(f"{k}={v}" for k, v in copy.items()) for copy in copies]
    return "\n".join(text) + "\n", play_low, play_high


def silent_strikes(exported: str, play_low: int, play_high: int) -> list[str]:
    """play_low から play_high までの鍵盤で、強さ・弾く順番・乱数しだいで音が出ない組み合わせを返す。"""
    lines = exported.splitlines()
    controllers = {number: float(value) for line in lines if line.startswith("<control>")
                   for number, value in re.findall(r"set_hdcc(\d+)=(\S+)", line)}

    def active(region: Region) -> bool:
        if region.opcodes.get("sw_last") != region.opcodes.get("sw_default"):
            return False
        for name, value in region.opcodes.items():
            if limit := re.fullmatch(r"(lo|hi)hdcc(\d+)", name):
                now = controllers.get(limit[2], 0.0)
                if now < float(value) - 1e-5 if limit[1] == "lo" else now > float(value) + 1e-5:
                    return False
        return True

    found = []
    struck = [r for r in parse(lines) if r.struck and active(r)]
    for key in range(play_low, play_high + 1):
        here = [r for r in struck if r.covers(key)]
        for velocity in range(1, 128):
            hit = [r.opcodes for r in here
                   if float(r.opcodes.get("lovel", 0)) <= velocity <= float(r.opcodes.get("hivel", 127))]
            for turn in range(math.lcm(*(int(o.get("seq_length", 1)) for o in hit))):
                reached = 0.0  # 乱数の 0 からここまでは、どれかの録音が受け持っている。
                for start, end in sorted((float(o.get("lorand", 0)), float(o.get("hirand", 1))) for o in hit
                                         if turn % int(o.get("seq_length", 1)) == int(o.get("seq_position", 1)) - 1):
                    if start <= reached + 1e-4:
                        reached = max(reached, end)
                if reached < 1 - 1e-4:
                    found.append(f"鍵盤 {key} 強さ {velocity} の {turn + 1} 回目")
    return found
