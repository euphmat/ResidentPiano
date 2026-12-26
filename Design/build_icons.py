#!/usr/bin/env python3
"""楽器の絵とアプリアイコンを SVG で組み立て、PNG に書き出す。

使い方: build_icons.py   （PNG への描画には Node.js の Playwright を使う）
"""
import json
import math
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ICONS = ROOT / "Sources/ResidentPiano/Resources/Icons"

W, S, G, D = "#ffffff", "#dfe5f2", "#f6c453", "#23253a"  # 白・影・金・濃紺

TILES = {
    "piano": ("#4a5bd4", "#2a2f86"),
    "electric": ("#1fa3a3", "#0d5a6b"),
    "keyboard": ("#b9772f", "#6d3b16"),
    "mallet": ("#ef8a3c", "#b0431c"),
    "strings": ("#c9414f", "#74182f"),
    "wind": ("#3a8fe0", "#1c4a97"),
    "guitar": ("#3fa565", "#17603f"),
    "synth": ("#8f55d6", "#4a2390"),
    "drums": ("#5d6b82", "#2c3546"),
}


def keys(x, y, width, height, count=10):
    """白鍵と黒鍵。"""
    step = width / count
    out = f'<rect x="{x}" y="{y}" width="{width}" height="{height}" rx="2" fill="{W}"/>'
    for i in range(1, count):
        out += f'<path d="M{x + i * step:.1f} {y}V{y + height}" stroke="#9aa3b8" stroke-width="1.6"/>'
        if i % 7 not in (3, 0):
            out += f'<rect x="{x + i * step - step * .3:.1f}" y="{y}" width="{step * .6:.1f}" height="{height * .58:.1f}" rx="1.2" fill="{D}"/>'
    return out


def line(d, color=W, width=6, extra=""):
    return f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round" {extra}/>'


def fill(d, color=W, extra=""):
    return f'<path d="{d}" fill="{color}" {extra}/>'


def rect(x, y, w, h, color=W, r=4):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{color}"/>'


def dot(x, y, r, color=W):
    return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{color}"/>'


def turn(angle, body, x=128, y=128):
    return f'<g transform="rotate({angle} {x} {y})">{body}</g>'


def grand_piano():
    return (
        fill("M62 112 L150 42 Q206 52 208 112 Z", S)
        + line("M96 110 L128 62", G, 4)
        + fill("M46 112 H206 Q214 112 214 120 V146 H46 Z", D)
        + rect(46, 112, 168, 6, G, 0)
        + rect(38, 140, 128, 22, D, 4) + keys(43, 142, 118, 16, 14)
        + fill("M166 146 H214 V152 Q214 160 206 160 H166 Z", D)
        + line("M60 164 V206 M196 162 V206 M140 164 V200", D, 8)
        + line("M118 200 H162", D, 5) + dot(60, 208, 5, G) + dot(196, 208, 5, G)
    )


def upright_piano():
    return (
        rect(52, 54, 152, 14, W, 4) + rect(58, 68, 140, 70, S, 2)
        + rect(70, 80, 50, 44, D, 4) + rect(136, 80, 50, 44, D, 4)
        + rect(98, 72, 60, 6, G, 3)
        + rect(46, 134, 164, 26, D, 4) + keys(52, 138, 152, 18, 16)
        + rect(58, 160, 140, 46, S, 2) + rect(82, 168, 92, 28, W, 3)
        + rect(50, 158, 12, 50, W, 3) + rect(194, 158, 12, 50, W, 3)
        + line("M116 204 H124 M132 204 H140", G, 5)
    )


def electric_piano():
    return (
        fill("M44 92 Q44 80 56 78 L200 78 Q212 80 212 92 V118 H44 Z", D)
        + rect(58, 88, 60, 8, G, 4) + dot(156, 94, 6, S) + dot(176, 94, 6, S) + dot(196, 94, 6, G)
        + rect(36, 112, 184, 36, D, 6) + keys(44, 116, 168, 27, 15)
        + line("M66 150 L50 210 M190 150 L206 210 M88 150 L74 210 M168 150 L182 210", S, 6)
        + line("M58 190 H198", S, 4)
    )


def harpsichord():
    return (
        fill("M58 116 L70 40 Q150 58 206 116 Z", G)
        + line("M78 108 L84 58 M98 108 L104 64 M120 108 L126 72 M142 108 L147 82 M164 108 L168 94", "#8a5a1c", 2.4)
        + rect(46, 114, 168, 38, W, 4) + rect(54, 122, 152, 22, "#8a4f22", 2)
        + rect(40, 144, 124, 20, W, 4)
        + "".join(rect(45 + i * 8.2, 147, 7.2, 13, D, 1) for i in range(14))
        + "".join(rect(50.6 + i * 8.2, 147, 4, 7, S, .5) for i in range(13) if i % 7 not in (2, 6))
        + line("M62 166 L70 210 M192 154 L186 210 M144 166 L138 210", W, 7)
        + line("M70 196 H186", W, 4)
    )


def organ():
    heights = [70, 86, 104, 122, 104, 86, 70]
    out = ""
    for i, h in enumerate(heights):
        x = 51 + i * 22
        top = 156 - h
        out += fill(f"M{x} {top} h18 V150 l-5 12 h-8 l-5 -12 Z", W if i % 2 else S)
        out += rect(x + 4, 138, 10, 6, D, 2)
    return (
        out + rect(42, 160, 172, 12, G, 3)
        + rect(56, 172, 144, 40, D, 4) + keys(66, 177, 124, 12, 14) + keys(66, 193, 124, 12, 14)
    )


def mallets():
    out = line("M44 116 L212 92 M44 166 L212 178", D, 6)
    for i in range(8):
        x = 48 + i * 20.5
        top, bottom = 98 - i * .9, 184 - i * 2.2
        out += rect(x, top + i * 2, 16, bottom - top - i * 4, W if i % 2 == 0 else S, 5)
        out += dot(x + 8, top + 12 + i * 2, 2.4, D) + dot(x + 8, bottom - 12 - i * 2, 2.4, D)
    return out + line("M70 208 L128 82", G, 5) + dot(131, 74, 12, D) + line("M196 208 L156 76", G, 5) + dot(153, 68, 12, D)


VIOLIN_BODY = ("M128 92 C150 92 160 102 158 118 C156 130 148 132 150 142 C152 150 168 156 168 178 "
               "C168 202 150 214 128 214 C106 214 88 202 88 178 C88 156 104 150 106 142 C108 132 100 130 98 118 C96 102 106 92 128 92 Z")


def fiddle(neck_top, bow=True):
    body = (
        rect(123, neck_top, 10, 112, D, 3)
        + fill(VIOLIN_BODY, W)
        + fill("M128 96 C146 96 154 104 152 118 C150 130 142 132 144 144 C147 154 161 158 161 178 C161 198 146 207 128 207 Z", S)
        + rect(122, 92, 12, 62, D, 3) + rect(116, 164, 24, 5, G, 2) + fill("M122 178 H134 L131 206 H125 Z", D)
        + line("M108 154 q-6 8 0 20 M148 154 q6 8 0 20", D, 4)
        + line(f"M125 {neck_top + 10} V166 M131 {neck_top + 10} V166", G, 1.4)
        + line(f"M114 {neck_top + 6} H142 M114 {neck_top + 18} H142", W, 5)
        + dot(128, neck_top - 2, 8, W)
    )
    return body + (line("M196 48 L74 224", G, 5) + line("M202 54 L82 226", W, 2) if bow else "")


def violin():
    return turn(28, f'<g transform="translate(0 -8)">{fiddle(38, bow=False)}</g>') + line("M52 190 L200 212", G, 5) + line("M54 198 L198 219", W, 2)


def cello():
    return ('<g transform="translate(-6 -22) scale(1.05)">' + fiddle(36, bow=False) + line("M128 214 V236", G, 5) + "</g>"
            + line("M58 156 L206 132", G, 5) + line("M58 163 L206 139", W, 2))


def harp():
    strings = "".join(
        f'<path d="M{92 + i * 11} {72 + 9 * math.sin(i / 8 * math.pi) + i * 1.5:.1f} V{190 - i * 12.4:.1f}" stroke="{W}" stroke-width="2"/>' for i in range(9))
    return (
        strings
        + line("M80 60 V198", G, 11) + dot(80, 52, 11, G)
        + line("M80 66 C112 88 126 58 152 62 C176 66 190 60 196 80", W, 12)
        + line("M196 82 C196 116 142 160 88 200", W, 14)
        + rect(66, 200, 62, 12, G, 5)
    )


def flute():
    body = rect(30, 117, 196, 20, W, 9) + rect(30, 128, 196, 9, S, 5) + rect(74, 113, 7, 28, G, 2) + rect(180, 113, 7, 28, G, 2)
    body += rect(46, 110, 20, 10, D, 5)
    body += "".join(dot(100 + i * 15, 124, 6.4, D) + dot(100 + i * 15, 124, 3.6, G) for i in range(5))
    body += "".join(dot(196 + i * 13, 124, 5, D) for i in range(2)) + line("M98 142 H168", G, 4)
    return turn(-32, body)


def clarinet():
    body = (
        fill("M117 26 H139 L142 62 H114 Z", D) + rect(112, 60, 32, 9, G, 3)
        + rect(115, 68, 26, 112, D, 4) + rect(112, 108, 32, 8, G, 3) + rect(112, 174, 32, 8, G, 3)
        + fill("M114 182 H142 L156 224 Q128 232 100 224 Z", D) + fill("M100 224 Q128 232 156 224 L157 230 Q128 239 99 230 Z", G)
    )
    body += "".join(dot(128, y, 6, W) + dot(128, y, 3, S) for y in (80, 95, 126, 141, 156))
    body += line("M146 74 V104 M146 122 V166", W, 4) + line("M110 128 V160", W, 4)
    return turn(24, body)


def trumpet():
    return turn(-14, (
        line("M36 112 H172", W, 9) + fill("M164 107 C190 106 204 92 214 74 V150 C204 132 190 118 164 117 Z", W)
        + rect(212, 70, 7, 84, G, 3) + rect(26, 103, 13, 18, G, 4)
        + line("M84 112 C62 112 62 156 84 156 H150 C172 156 172 114 156 112", S, 8)
        + "".join(rect(94 + i * 20, 92, 14, 72, W, 5) + rect(97 + i * 20, 78, 8, 14, G, 2) + rect(92 + i * 20, 74, 18, 6, D, 3) for i in range(3))
        + line("M156 156 q14 10 4 18", G, 4)))


def horn():
    return (
        dot(112, 116, 62, W) + dot(112, 116, 50, TILES["wind"][1]) + line("M112 78 A38 38 0 1 1 78 132", S, 9)
        + line("M112 96 A20 20 0 1 1 94 124", G, 6)
        + fill("M150 150 C166 158 176 164 186 162 L150 218 C140 210 134 184 128 168 Z", W)
        + f'<ellipse cx="172" cy="192" rx="42" ry="17" transform="rotate(-57 172 192)" fill="{G}"/>'
        + f'<ellipse cx="172" cy="192" rx="33" ry="11" transform="rotate(-57 172 192)" fill="{D}"/>'
        + line("M112 54 C140 34 170 36 196 46", W, 7) + rect(192, 38, 16, 14, G, 4)
        + "".join(dot(96 + i * 17, 112 + i * 3, 7, G) for i in range(3))
    )


def saxophone():
    return (
        line("M70 62 C84 42 112 42 118 62", G, 9) + rect(50, 58, 26, 11, D, 4)
        + fill("M108 60 L128 60 L140 168 C142 186 166 186 168 168 L172 112 L150 98 Q178 78 212 92 L200 116 L198 172 "
               "C196 222 116 224 112 174 Z", W)
        + fill("M150 98 Q178 78 212 92 Q190 114 150 98 Z", G)
        + fill("M126 168 C130 204 180 202 184 164 L186 120 L198 118 L197 172 C196 218 124 222 118 178 Z", S)
        + "".join(dot(121 + i * 2.2, 84 + i * 17, 6.6, G) + dot(121 + i * 2.2, 84 + i * 17, 3, D) for i in range(6))
        + line("M136 82 L144 146", G, 4) + dot(182, 140, 7, G) + dot(180, 158, 7, G)
    )


def acoustic_guitar():
    body = (
        rect(119, 30, 18, 100, D, 3) + rect(114, 18, 28, 32, W, 5)
        + "".join(dot(x, y, 3.4, G) for x in (109, 147) for y in (25, 34, 43))
        + fill("M128 108 C154 104 164 116 160 134 C157 146 176 152 176 180 C176 208 154 222 128 222 C102 222 80 208 80 180 "
               "C80 152 99 146 96 134 C92 116 102 104 128 108 Z", G)
        + fill("M128 108 C154 104 164 116 160 134 C157 146 176 152 176 180 C176 208 154 222 128 222 Z", "#e5a93a")
        + dot(128, 150, 19, W) + dot(128, 150, 15, D) + rect(106, 192, 44, 9, D, 3)
        + "".join(line(f"M{122 + i * 4} 40 V194", W, 1.3) for i in range(4))
        + "".join(line(f"M119 {60 + i * 14} H137", S, 1.6) for i in range(4))
    )
    return turn(32, body)


def electric_guitar():
    body = (
        rect(120, 22, 16, 118, D, 3) + fill("M114 8 L146 16 L138 46 H116 Z", W)
        + "".join(dot(111, y, 3.2, G) for y in (14, 23, 32, 41))
        + fill("M118 128 C96 98 78 112 88 140 C92 154 78 164 78 186 C78 212 102 224 128 222 C156 224 178 210 178 186 "
               "C178 164 162 154 168 138 C176 108 158 104 140 128 Z", W)
        + fill("M118 132 C102 118 94 126 100 144 C106 164 92 180 104 200 C122 214 146 208 150 190 L138 132 Z", D)
        + rect(112, 146, 32, 8, S, 3) + rect(112, 166, 32, 8, S, 3) + rect(110, 188, 36, 9, G, 3)
        + "".join(line(f"M{122 + i * 4} 30 V190", G, 1.2) for i in range(4)) + dot(160, 178, 5, G) + dot(156, 194, 5, G)
        + "".join(line(f"M120 {54 + i * 13} H136", S, 1.6) for i in range(6))
    )
    return turn(32, body)


def synth():
    knobs = "".join(dot(62 + i * 20, 94, 7, S) + line(f"M{62 + i * 20} 94 l{4 * math.cos(i):.1f} {-5 * abs(math.sin(i + 1)):.1f}", D, 2.4) for i in range(4))
    faders = "".join(line(f"M{160 + i * 14} 82 V110", S, 3) + rect(155 + i * 14, 86 + (i * 7) % 18, 10, 6, G, 2) for i in range(4))
    wave = line("M56 186 C68 158 80 158 92 186 S116 214 128 186 S152 158 164 186 S188 214 200 186", G, 6)
    return rect(38, 72, 180, 82, D, 10) + knobs + faders + rect(56, 106, 74, 5, G, 2) + keys(46, 118, 164, 30, 14) + wave


def drums():
    return (
        line("M58 84 V204 M198 78 V204", S, 4) + line("M46 206 L58 190 L70 206 M186 206 L198 190 L210 206", S, 4)
        + f'<ellipse cx="58" cy="82" rx="34" ry="7" fill="{G}" transform="rotate(-10 58 82)"/>'
        + f'<ellipse cx="198" cy="76" rx="36" ry="7" fill="{G}" transform="rotate(10 198 76)"/>'
        + rect(82, 84, 40, 34, W, 5) + rect(82, 84, 40, 7, S, 3) + rect(134, 84, 40, 34, W, 5) + rect(134, 84, 40, 7, S, 3)
        + dot(128, 164, 46, W) + dot(128, 164, 38, D) + dot(128, 164, 30, S)
        + rect(56, 140, 34, 26, W, 4) + rect(56, 140, 34, 6, G, 3) + rect(168, 146, 38, 44, W, 5) + rect(168, 146, 38, 7, G, 3)
        + line("M96 200 L86 212 M160 200 L170 212", S, 5)
    )


ILLUSTRATIONS = {
    "grand-piano": ("piano", grand_piano), "upright-piano": ("piano", upright_piano),
    "electric-piano": ("electric", electric_piano), "harpsichord": ("keyboard", harpsichord), "organ": ("keyboard", organ),
    "mallets": ("mallet", mallets), "violin": ("strings", violin), "cello": ("strings", cello), "harp": ("strings", harp),
    "flute": ("wind", flute), "clarinet": ("wind", clarinet), "trumpet": ("wind", trumpet), "horn": ("wind", horn),
    "saxophone": ("wind", saxophone), "acoustic-guitar": ("guitar", acoustic_guitar), "electric-guitar": ("guitar", electric_guitar),
    "synth": ("synth", synth), "drums": ("drums", drums),
}


def tile(palette, body, inset=0):
    top, bottom = TILES[palette]
    size = 256 - inset * 2
    scale = size / 256
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256"><defs>'
        f'<linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient></defs>'
        f'<g transform="translate({inset} {inset}) scale({scale})"><rect width="256" height="256" rx="58" fill="url(#g)"/>{body}</g></svg>'
    )


def app_icon():
    waves = line("M88 88 Q128 52 168 88 M104 104 Q128 82 152 104", G, 9)
    return tile("piano", waves + rect(48, 124, 160, 78, D, 14) + keys(58, 134, 140, 58, 7), inset=25)


def main():
    ICONS.mkdir(parents=True, exist_ok=True)
    jobs = [{"svg": tile(palette, draw()), "path": str(ICONS / f"{name}.png"), "scale": 1.5}
            for name, (palette, draw) in ILLUSTRATIONS.items()]
    jobs.append({"svg": app_icon(), "path": str(ROOT / "Design/AppIcon.png"), "scale": 4})
    subprocess.run(["node", str(ROOT / "Design/render.cjs")], input=json.dumps(jobs), text=True, check=True)


if __name__ == "__main__":
    main()
