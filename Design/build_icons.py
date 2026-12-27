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
    "folk": ("#c2567f", "#6f2350"),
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


def accordion():
    bellows = "".join(fill(f"M{88 + i * 12} {82 - i % 2 * 5} H{100 + i * 12} V{186 + i % 2 * 5} H{88 + i * 12} Z", W if i % 2 else S) for i in range(8))
    buttons = "".join(dot(196 + c * 11, y + c * 7, 3.6, W) for c in range(2) for y in range(88, 176, 15))
    white = rect(44, 70, 20, 128, W, 3) + "".join(line(f"M44 {70 + i * 16} H64", "#9aa3b8", 1.6) for i in range(1, 8))
    white += "".join(rect(44, 70 + i * 16 - 4, 12, 8, D, 1.5) for i in (1, 2, 4, 5, 6))
    return turn(-6, bellows + rect(60, 66, 32, 136, D, 8) + white + rect(68, 78, 5, 112, G, 2)
                + "".join(line(f"M80 {y} H86", G, 3) for y in range(88, 190, 14)) + rect(184, 72, 34, 124, D, 8) + buttons)


def tubular_bells():
    tubes = "".join(rect(64 + i * 17, 62, 10, 130 - i * 9, W if i % 2 == 0 else S, 5) + rect(64 + i * 17, 62, 10, 8, G, 3) for i in range(8))
    return (line("M50 50 V210 M206 50 V210", D, 8) + line("M34 212 H66 M190 212 H222", D, 8) + rect(44, 44, 168, 12, D, 5) + tubes
            + turn(38, rect(176, 116, 7, 74, G, 3) + rect(164, 100, 31, 22, D, 5), 180, 140))


def steel_drum():
    dents = "".join(f'<ellipse cx="{128 + 54 * math.cos(a):.1f}" cy="{102 + 18 * math.sin(a):.1f}" rx="15" ry="7" fill="{W}"/>'
                    for a in (i * math.pi / 3 + .3 for i in range(6)))
    return (line("M70 124 L58 214 M186 124 L198 214 M64 178 H192", S, 5)
            + fill("M46 102 V136 C52 178 204 178 210 136 V102 Z", W) + fill("M150 166 C186 162 208 150 210 136 V102 H150 Z", S)
            + f'<ellipse cx="128" cy="102" rx="82" ry="32" fill="{G}"/><ellipse cx="128" cy="103" rx="75" ry="27" fill="{D}"/>'
            + dents + f'<ellipse cx="128" cy="102" rx="19" ry="8" fill="{S}"/>'
            + line("M150 86 L196 40", W, 5) + dot(148, 88, 7, G) + line("M108 84 L74 38", W, 5) + dot(110, 87, 7, G))


def oboe():
    body = (line("M128 14 V36", G, 5) + rect(122, 34, 12, 18, D, 3) + rect(119, 50, 18, 7, G, 2)
            + rect(118, 56, 20, 128, D, 4) + rect(115, 112, 26, 7, G, 2)
            + fill("M118 180 H138 C140 196 150 206 148 222 Q128 232 108 222 C106 206 116 196 118 180 Z", D)
            + fill("M108 220 Q128 230 148 220 L149 227 Q128 238 107 227 Z", G))
    body += "".join(dot(128, y, 5, W) + dot(128, y, 2.4, S) for y in (68, 82, 96, 130, 144, 158, 172))
    return turn(24, body + line("M143 64 V104 M143 124 V176 M113 84 V104 M113 132 V166", W, 3.6))


def bassoon():
    body = (rect(106, 58, 20, 158, D, 5) + rect(130, 26, 18, 190, D, 5) + rect(102, 206, 50, 16, G, 6)
            + rect(127, 18, 24, 12, W, 4) + rect(103, 96, 26, 8, G, 2) + rect(127, 120, 24, 8, G, 2) + rect(127, 62, 24, 8, G, 2)
            + line("M112 60 C108 26 82 26 74 50 L66 70", W, 5) + line("M66 70 L60 84", G, 6))
    body += "".join(dot(116, y, 5, W) for y in (78, 118, 134, 150, 184)) + "".join(dot(139, y, 5, W) for y in (46, 88, 104, 146, 164, 184))
    return turn(18, body + line("M154 80 V112 M154 136 V190 M100 112 V170", W, 3.6))


def recorder():
    body = (fill("M116 28 Q128 20 140 28 L144 78 H112 Z", G) + rect(119, 46, 18, 14, D, 2) + rect(110, 76, 36, 12, W, 4)
            + fill("M114 88 H142 L139 180 H117 Z", G) + rect(112, 178, 32, 11, W, 4) + fill("M117 189 H139 L145 222 Q128 230 111 222 Z", G))
    return turn(24, body + "".join(dot(128, y, 5, D) for y in (100, 114, 128, 142, 156, 170)) + dot(128, 205, 4.4, D))


def ocarina():
    return turn(-16, (
        fill("M56 134 C56 92 98 84 142 92 C184 98 214 116 214 138 C214 164 176 184 132 184 C86 184 56 172 56 134 Z", W)
        + fill("M60 152 C76 172 140 172 212 146 C204 170 172 184 132 184 C92 184 66 174 60 152 Z", S)
        + fill("M96 92 L82 48 Q100 38 116 46 L128 90 Z", G) + rect(92, 64, 24, 7, D, 3)
        + "".join(dot(x, y, r, D) for x, y, r in ((90, 126, 8), (116, 120, 8), (142, 122, 8), (168, 128, 7), (104, 148, 6), (134, 148, 6)))
        + dot(192, 138, 4, G)))


def trombone():
    return turn(-20, (
        line("M34 118 H206 Q222 118 222 132 Q222 146 206 146 H74", W, 8) + rect(24, 108, 14, 20, G, 4)
        + line("M74 146 C52 146 52 96 74 96 H140", S, 8)
        + fill("M136 91 C166 90 178 78 188 60 V132 C178 114 166 102 136 101 Z", W) + rect(186, 56, 7, 80, G, 3)
        + line("M96 118 V146 M150 118 V146", G, 6) + line("M110 96 V118", G, 5)))


def tuba():
    return (fill("M84 40 H172 C166 66 154 74 152 100 H104 C102 74 90 66 84 40 Z", W) + rect(78, 34, 100, 9, G, 4)
            + line("M128 96 V168 C128 214 62 208 66 160 V120 C66 98 100 98 100 120 V152", W, 20)
            + line("M128 168 C128 214 192 208 188 160 V126 Q188 112 172 112 H150", S, 14)
            + "".join(rect(142 + i * 15, 124, 11, 48, W, 4) + rect(144 + i * 15, 112, 7, 12, G, 2) + rect(141 + i * 15, 108, 13, 6, D, 2) for i in range(3))
            + line("M66 128 H44", G, 7) + rect(34, 120, 12, 16, G, 4))


def bass_guitar():
    body = (rect(121, 14, 14, 126, D, 3) + fill("M115 -2 L142 4 L137 34 H118 Z", W)
            + "".join(dot(112, y, 3.6, G) for y in (6, 18)) + "".join(dot(143, y, 3.6, G) for y in (10, 22))
            + fill("M119 132 C100 92 80 104 88 138 C92 154 80 164 80 188 C80 214 104 226 130 222 C158 226 180 208 178 184 "
                   "C176 164 162 156 168 142 C178 120 164 110 138 134 Z", G)
            + fill("M118 146 C104 140 100 152 104 166 C110 186 104 196 116 206 C134 212 150 200 146 180 L138 146 Z", W)
            + rect(110, 158, 36, 10, D, 3) + rect(110, 176, 36, 10, D, 3) + rect(108, 198, 40, 9, S, 3)
            + "".join(line(f"M{122 + i * 4} 16 V200", S, 1.6) for i in range(4)) + dot(160, 180, 5, D) + dot(158, 196, 5, D)
            + "".join(line(f"M121 {42 + i * 15} H135", S, 1.6) for i in range(6)))
    return turn(32, body)


def timpani():
    def drum(x, y, r):
        return (line(f"M{x - r * .6:.0f} {y + r * .5:.0f} L{x - r * .8:.0f} {y + r * 1.5:.0f} M{x + r * .6:.0f} {y + r * .5:.0f} L{x + r * .8:.0f} {y + r * 1.5:.0f} M{x} {y + r:.0f} V{y + r * 1.5:.0f}", D, 6)
                + fill(f"M{x - r} {y} C{x - r} {y + r * 1.45:.0f} {x + r} {y + r * 1.45:.0f} {x + r} {y} Z", G)
                + fill(f"M{x + r * .2:.0f} {y} H{x + r} C{x + r} {y + r * .8:.0f} {x + r * .5:.0f} {y + r * 1.1:.0f} {x} {y + r * 1.09:.0f} Z", "#d9a236")
                + f'<ellipse cx="{x}" cy="{y}" rx="{r + 3}" ry="{r * .3:.0f}" fill="{D}"/><ellipse cx="{x}" cy="{y - 2}" rx="{r - 2}" ry="{r * .24:.0f}" fill="{W}"/>')
    return (drum(90, 118, 50) + drum(176, 130, 42) + line("M100 108 L136 42", S, 5) + dot(99, 109, 9, W)
            + line("M170 122 L206 60", S, 5) + dot(169, 123, 9, W))


def percussion():
    def drum(x, y, w, h):
        return (fill(f"M{x - w} {y} C{x - w * 1.18:.0f} {y + h * .4:.0f} {x - w * .8:.0f} {y + h * .8:.0f} {x - w * .7:.0f} {y + h} H{x + w * .7:.0f} C{x + w * .8:.0f} {y + h * .8:.0f} {x + w * 1.18:.0f} {y + h * .4:.0f} {x + w} {y} Z", G)
                + line(f"M{x - w * .4:.0f} {y + 14} L{x - w * .3:.0f} {y + h - 4} M{x + w * .4:.0f} {y + 14} L{x + w * .3:.0f} {y + h - 4}", "#d9a236", 3)
                + line(f"M{x - w * 1.05:.0f} {y + 22} Q{x} {y + 36} {x + w * 1.05:.0f} {y + 22}", D, 7)
                + "".join(line(f"M{x + w * k:.0f} {y + 8} V{y + 32}", S, 4) for k in (-.7, 0, .7))
                + f'<ellipse cx="{x}" cy="{y}" rx="{w + 3}" ry="13" fill="{D}"/><ellipse cx="{x}" cy="{y - 2}" rx="{w - 3}" ry="9" fill="{W}"/>')
    return drum(92, 62, 38, 146) + drum(172, 92, 32, 116)


def harmonica():
    holes = "".join(rect(52 + i * 15.6, 122, 11, 20, W, 2) for i in range(10))
    return turn(-14, (rect(34, 88, 188, 80, S, 12) + rect(34, 88, 188, 34, W, 12) + rect(42, 116, 172, 32, D, 4) + holes
                      + line("M78 102 H178", G, 5) + dot(48, 102, 4, G) + dot(208, 102, 4, G) + dot(48, 158, 3.6, G) + dot(208, 158, 3.6, G)))


def bagpipe():
    def pipe(x1, y1, x2, y2):
        mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        return line(f"M{x1} {y1} L{x2} {y2}", D, 11) + dot(mx, my, 8, G) + dot(x2, y2, 9, G)
    return (pipe(120, 120, 78, 26) + pipe(140, 114, 128, 20) + pipe(160, 116, 180, 28)
            + fill("M62 142 C66 106 116 98 158 104 C200 110 214 140 196 166 C178 192 114 198 84 182 C68 172 60 160 62 142 Z", W)
            + fill("M66 158 C96 180 160 178 202 152 C196 184 150 196 112 192 C84 188 70 176 66 158 Z", S)
            + line("M84 118 L112 188 M118 104 L142 190 M154 104 L172 182", G, 3.4) + line("M72 142 C110 156 160 154 202 134", G, 3.4)
            + line("M196 142 L224 118", D, 9) + dot(226, 116, 6, G) + line("M92 180 L76 226", D, 11) + dot(74, 230, 8, G)
            + "".join(dot(x, y, 2.6, W) for x, y in ((88, 192), (85, 201), (82, 210))))


def zither():
    strings = "".join(line(f"M{58 + i * 3} {101 + i * 9} L{204 - i * 2} {93 + i * 11.4:.0f}", W, 1.8) for i in range(6))
    bridges = "".join(fill(f"M{84 + i * 20} {111 + i * 8} l5 -11 l5 11 Z", W) for i in range(6))
    return turn(-12, (fill("M38 92 Q128 70 218 84 V160 Q128 170 38 152 Z", D) + fill("M44 97 Q128 76 212 90 V153 Q128 163 44 147 Z", G)
                      + rect(50, 94, 6, 56, D, 2) + rect(204, 88, 6, 66, D, 2) + strings + bridges
                      + line("M56 158 V176 M200 164 V182", D, 8)))


def lyre():
    return (line("M84 176 C40 128 84 100 62 44 M172 176 C216 128 172 100 194 44", W, 13) + dot(62, 42, 9, G) + dot(194, 42, 9, G)
            + rect(58, 62, 140, 12, G, 5) + "".join(line(f"M{101 + i * 9} 70 V188", S, 2.4) for i in range(7))
            + "".join(rect(98 + i * 9, 56, 6, 12, D, 2) for i in range(7))
            + fill("M76 168 C96 158 160 158 180 168 C192 200 166 218 128 218 C90 218 64 200 76 168 Z", W)
            + fill("M128 161 C150 161 168 163 180 168 C192 200 166 218 128 218 Z", S) + rect(96, 186, 64, 9, D, 3) + dot(128, 206, 5, G))


def strumstick():
    body = (rect(120, 24, 16, 134, G, 3) + fill("M116 6 H140 L137 32 H119 Z", D) + "".join(dot(111, y, 3.4, W) for y in (12, 24)) + dot(145, 18, 3.4, W)
            + fill("M120 140 H136 L160 206 Q162 224 146 224 H110 Q94 224 96 206 Z", W) + fill("M128 140 H136 L160 206 Q162 224 146 224 H128 Z", S)
            + dot(128, 180, 11, D) + rect(112, 204, 32, 7, D, 3) + "".join(line(f"M{123.5 + i * 4.5} 20 V206", D, 1.4) for i in range(3))
            + "".join(line(f"M120 {46 + i * 15} H136", D, 1.8) for i in range(7)))
    return turn(32, body)


ILLUSTRATIONS = {
    "grand-piano": ("piano", grand_piano), "upright-piano": ("piano", upright_piano),
    "electric-piano": ("electric", electric_piano), "harpsichord": ("keyboard", harpsichord), "organ": ("keyboard", organ),
    "mallets": ("mallet", mallets), "violin": ("strings", violin), "cello": ("strings", cello), "harp": ("strings", harp),
    "flute": ("wind", flute), "clarinet": ("wind", clarinet), "trumpet": ("wind", trumpet), "horn": ("wind", horn),
    "saxophone": ("wind", saxophone), "acoustic-guitar": ("guitar", acoustic_guitar), "electric-guitar": ("guitar", electric_guitar),
    "synth": ("synth", synth), "drums": ("drums", drums),
    "accordion": ("keyboard", accordion), "tubular-bells": ("mallet", tubular_bells),
    "steel-drum": ("mallet", steel_drum), "oboe": ("wind", oboe), "bassoon": ("wind", bassoon), "recorder": ("wind", recorder),
    "trombone": ("wind", trombone), "tuba": ("wind", tuba), "bass-guitar": ("guitar", bass_guitar),
    "timpani": ("drums", timpani), "percussion": ("drums", percussion), "harmonica": ("folk", harmonica),
    "bagpipe": ("folk", bagpipe), "ocarina": ("folk", ocarina), "zither": ("folk", zither),
    "lyre": ("folk", lyre), "strumstick": ("folk", strumstick),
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
