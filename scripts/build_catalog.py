#!/usr/bin/env python3
"""Catalog/instruments.json から、アプリに入れるカタログとダウンロード用のファイル一覧を作る。

各楽器の SFZ をたどって必要なファイルだけを選び、一覧のファイルだけで鳴ることを
rp-audit で確かめたうえで、音量の補正値を決める。

使い方: build_catalog.py --sources <音源を置いた場所> --audit <rp-audit> [--only id ...]
  <音源を置いた場所>/<source 名>/ に、instruments.json の commit を展開しておく。
"""
import argparse
import concurrent.futures
import hashlib
import json
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

from widen import silent_strikes, widen

ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "Sources/ResidentPiano/Resources/Catalog"
TARGET_LOUDNESS = -23.0  # 強さ 80 の和音の音量 (dBFS)
PEAK_CEILING = -4.0  # 強さ 115 の和音の山 (dBFS)
BUILD_ONLY = ("kit", "keep", "fill", "patch")  # widen.py だけが使い、アプリには渡さない項目
TOKEN = re.compile(
    r'#include\s+"(?P<include>[^"]+)"'
    r"|#define\s+(?P<name>\$\w+)\s+(?P<value>\S+)"
    r"|(?P<key>[\w$]+)=(?P<opcode>.*?)(?=\s+[\w$]+=|\s*<|\s*#include|\s*$)")


def referenced_files(root: Path, sfz: Path) -> set[Path]:
    """SFZ が読むファイルを、#include・#define・default_path をたどって集める。"""
    defines: dict[str, str] = {}
    default_path = ""
    files: set[Path] = set()
    base = sfz.parent

    def expand(text: str) -> str:
        for name in sorted(defines, key=len, reverse=True):
            text = text.replace(name, defines[name])
        return text

    def read(path: Path) -> None:
        nonlocal default_path
        if path.is_relative_to(root):
            files.add(path)
        text = re.sub(r"/\*.*?\*/", "", path.read_text(encoding="utf-8", errors="replace"), flags=re.S)
        for raw in text.splitlines():
            for token in TOKEN.finditer(re.sub(r"//.*", "", raw)):
                if token["include"]:
                    read(resolve(base, expand(token["include"])))
                elif token["name"]:
                    defines[token["name"]] = token["value"]
                elif token["key"] == "default_path":
                    default_path = expand(token["opcode"]).strip().replace("\\", "/")
                elif token["key"] == "sample" and not token["opcode"].startswith("*"):
                    sample = expand(token["opcode"]).strip().replace("\\", "/")
                    files.add(resolve(base, default_path + sample))

    read(sfz)
    return files


def resolve(base: Path, relative: str) -> Path:
    """大文字小文字の違いを吸収して、実際のファイル名を返す（macOS と同じ見つけ方）。"""
    current = base
    for part in Path(relative.replace("\\", "/")).parts:
        if part == "..":
            current = current.parent
            continue
        candidate = current / part
        if not candidate.exists() and current.is_dir():
            candidate = next((c for c in current.iterdir() if c.name.lower() == part.lower()), candidate)
        current = candidate
    return current


def blob_sha1(path: Path) -> str:
    data = path.read_bytes()
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def build(instrument: dict, sources: Path, audit: str) -> dict:
    root = sources / instrument["source"]
    overlay = instrument.get("overlay", False)
    with tempfile.TemporaryDirectory(dir=sources) as temporary:
        stage = Path(temporary) / instrument["id"]
        if overlay:
            # 重ねる SFZ は、音源の一番上に置いたものとしてたどる。
            text = ROOT / "Catalog/overlays" / instrument["sfz"]
            placed = root / instrument["sfz"]
            shutil.copy(text, placed)
            files = referenced_files(root, placed) - {placed}
        else:
            files = referenced_files(root, root / instrument["sfz"])
        missing = [f for f in files if not f.is_file() or f.stat().st_size == 0]
        if missing:
            raise SystemExit(f"{instrument['id']}: 見つからないか空のファイル {missing[:5]}")
        rows = []
        for file in sorted(files):
            relative = file.relative_to(root)
            (stage / relative).parent.mkdir(parents=True, exist_ok=True)
            (stage / relative).hardlink_to(file)
            rows.append(f"{file.stat().st_size}\t{blob_sha1(file)}\t{relative.as_posix()}")
        if overlay:
            shutil.copy(text, stage / instrument["sfz"])
            shutil.copy(text, OUTPUT / instrument["sfz"])
        export = [audit, "--export", str(stage / instrument["sfz"])]
        exported = subprocess.run(export, capture_output=True, text=True, check=True).stdout
        wide, play_low, play_high = widen(instrument, exported)
        command = [audit, str(stage / instrument["sfz"]), str(instrument["low"]), str(instrument["high"]),
                   "--play", str(play_low), str(play_high)]
        wide_path = OUTPUT / f"{instrument['id']}.wide.sfz"
        wide_path.unlink(missing_ok=True)
        if wide:
            wide_path.write_text(wide, encoding="utf-8")
            command += ["--wide", str(wide_path)]
            exported = subprocess.run([*export, str(wide_path)], capture_output=True, text=True, check=True).stdout
        if silent := silent_strikes(exported, play_low, play_high):
            raise SystemExit(f"{instrument['id']}: 音が出ない弾き方がある {silent[:5]}")
        output = subprocess.run(command, capture_output=True, text=True).stdout.strip().splitlines()
        report = json.loads(output[-1])
    # 音域の外も含めて、128 鍵のすべてが鳴ること。
    if not report["loaded"] or report["missing"] or report["silent_keys"]:
        raise SystemExit(f"{instrument['id']}: 一覧のファイルだけでは鳴らない {report}")
    gain = min(TARGET_LOUDNESS - report["loudness_db"][1], PEAK_CEILING - report["peak_db"])
    (OUTPUT / f"{instrument['id']}.tsv").write_text("\n".join(rows) + "\n", encoding="utf-8")
    entry = {k: v for k, v in instrument.items() if k not in BUILD_ONLY}
    entry |= {"wide": True} if wide else {}
    entry |= {"playLow": play_low, "playHigh": play_high}
    entry |= {"gainDb": round(gain, 1), "bytes": sum(int(r.split("\t")[0]) for r in rows), "files": len(rows)}
    print(f"{entry['id']:18} {entry['files']:5} files {entry['bytes'] / 1e6:7.0f} MB gain {gain:+5.1f} dB "
          f"loaded {report['loaded_mb']} MB busy {report['busy_mb']} MB cpu {report['cpu_percent']}%", flush=True)
    return entry


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--sources", type=Path, required=True)
    parser.add_argument("--audit", required=True)
    parser.add_argument("--only", nargs="*")
    options = parser.parse_args()
    definition = json.loads((ROOT / "Catalog/instruments.json").read_text(encoding="utf-8"))
    OUTPUT.mkdir(parents=True, exist_ok=True)
    catalog_path = OUTPUT / "catalog.json"
    previous = {}
    if options.only and catalog_path.exists():
        previous = {i["id"]: i for i in json.loads(catalog_path.read_text(encoding="utf-8"))["instruments"]}
    targets = [i for i in definition["instruments"] if not options.only or i["id"] in options.only]
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        built = {e["id"]: e for e in pool.map(lambda i: build(i, options.sources.resolve(), options.audit), targets)}
    # 作り直さなかった楽器も、名前や分類は instruments.json に合わせる。
    entries = [built.get(i["id"]) or {**previous[i["id"]], **{k: v for k, v in i.items() if k not in BUILD_ONLY}}
               for i in definition["instruments"]]
    catalog = {"sources": definition["sources"], "instruments": entries}
    catalog_path.write_text(json.dumps(catalog, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
