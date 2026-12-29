"""Opt-in integration test using checksum-pinned, publicly hosted inputs."""

import concurrent.futures
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from test_conversion import ROOT, convert, sha
from test_format_matrix import check_output, output_file
from upstream_fixtures import MANIFEST, fetch

SIDECARS = {"shx", "dbf", "prj"}
DEFAULTS = {
    "image": "png",
    "pdf": "txt",
    "video": "mp4",
    "audio": "wav",
    "config": "json",
    "geo": "geojson",
    "document": "md",
}
ALTERNATIVES = {
    "png": "webp",
    "mp4": "mkv",
    "wav": "flac",
    "json": "yaml",
    "geojson": "gpkg",
    "md": "html",
}


def exercise(info, expected, refusal, output):
    if info["error"] or info["format"] != expected:
        raise ValueError(info["error"] or f"expected {expected}, found {info['format']}")
    target = DEFAULTS[info["category"]]
    if target == expected:
        target = ALTERNATIVES[target]
    with tempfile.TemporaryDirectory(dir=output) as dest:
        result = convert.convert_one(
            info, target, Path(dest), 0, source_crs="EPSG:4326" if expected == "wkt" else None
        )
        if refusal:
            if (
                result["success"]
                or refusal not in str(result["error"])
                or list(Path(dest).iterdir())
            ):
                raise ValueError(f"Expected safe refusal for {refusal!r}, got {result['error']}")
            return
        output_file(result, target)
        outputs = sorted(Path(result["output"]).glob(f"*.{target}"))
        for path in outputs:
            encoded = check_output(
                path, target, info["category"] == "video" and "wav" in info["targets"]
            )
            seconds = info.get("duration", 0)
            if seconds >= 1 and encoded.get("duration", 0) < seconds * 0.8:
                raise ValueError("Output duration is unexpectedly short")
            if expected == "pdf" and "Dummy PDF file" not in path.read_text():
                raise ValueError("The PDF lost its text")
            if expected == "azw3" and "Alice" not in path.read_text():
                raise ValueError("The converted book lost its text")


def check_surround(info, output):
    if info.get("channels") != 6 or "ape" in info["targets"]:
        raise ValueError("Unexpected surround detection or unsafe APE target")
    for target in convert.FORMATS["audio"]:
        if target == "ape":
            continue
        with tempfile.TemporaryDirectory(dir=output) as dest:
            result = convert.convert_one(info, target, Path(dest), 0, quality=64)
            path = output_file(result, target)
            audio = check_output(path, target, True)
            stereo = target in ("mp3", "wma")
            if audio.get("channels") != (2 if stereo else 6):
                raise ValueError(f"Unexpected channel count in {target}")
            if stereo and "stereo" not in str(result["notes"]):
                raise ValueError("Missing downmix notice")
            print("SURROUND", target, audio["channels"], flush=True)


def main():
    rows = json.loads(MANIFEST.read_text())
    with tempfile.TemporaryDirectory(prefix="ultraconvert-public-") as temporary:
        work = Path(temporary).resolve()
        with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
            sources = list(pool.map(fetch, rows, [work] * len(rows)))
        # Exercise the second spelling of the JPEG extension on the same bytes.
        jpeg = work / "hopper.jpeg"
        shutil.copyfile(work / "Pillow/hopper.jpg", jpeg)
        sources.append(jpeg)
        original = {path: sha(path) for path in sources}
        expected_refusal = {work / row["name"]: row["refusal"] for row in rows if "refusal" in row}
        # Exercise Finder selection grouping, including all Shapefile companions.
        response = subprocess.check_output(
            [sys.executable, ROOT / "src/convert.py", "--jobs", "4", "--inspect", "--", *sources],
            timeout=90,
        )
        infos = json.loads(response)["files"]
        paths = {Path(info["path"]) for info in infos}
        if paths != {p for p in sources if p.suffix[1:].lower() not in SIDECARS}:
            raise RuntimeError("Incorrect grouping of selected sources")
        covered = set()
        failures = 0
        for info in infos:
            path = Path(info["path"])
            label = path.suffix[1:].lower()
            if path.name == "alac.m4a":
                label = "alac"
            refusal = expected_refusal.get(path)
            try:
                exercise(info, "jpg" if label == "jpeg" else label, refusal, work)
                if path.name == "remux.m2ts":
                    check_surround(info, work)
                if not refusal:
                    covered.add(label)
                print("REFUSED" if refusal else "PASS", path.name, flush=True)
            except Exception as error:
                print("FAIL", path.name, str(error).replace(str(work), "<test>")[:320], flush=True)
                failures += 1
        if any(sha(path) != digest for path, digest in original.items()):
            raise RuntimeError("A sample or companion was modified")
        missing = set().union(*convert.FORMATS.values()) - covered
        print(
            f"{len(rows)} upstream files, {len(infos)} cases, {len(covered)} formats, {failures} failed, missing {sorted(missing)}"
        )
        return int(bool(failures or missing))


if __name__ == "__main__":
    raise SystemExit(main())
