"""Opt-in integration run over every supported pair, with real local engines."""

import argparse
import concurrent.futures
import datetime
import json
import tempfile
from pathlib import Path

from test_conversion import ROOT, convert, make_inputs, sha
from upstream_fixtures import external_inputs


def output_file(result, target):
    if not result["success"]:
        raise ValueError(result["error"])
    extension = "m4a" if target == "alac" else target
    return next(Path(result["output"]).glob(f"*.{extension}"))


def check_output(path, target, audio_expected):
    info = convert.inspect(path)
    if info["error"]:
        raise ValueError(info["error"])
    if info["format"] != {"jpeg": "jpg"}.get(target, target):
        raise ValueError(f"Unexpected detected format {info['format']}")
    if info["category"] in ("audio", "video"):
        maps = ["-map", "0:V:0"] if info["category"] == "video" else []
        if audio_expected or info["category"] == "audio":
            maps += ["-map", "0:a:0"]
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-xerror",
                "-nostdin",
                "-protocol_whitelist",
                "file,pipe",
                "-threads",
                "1",
                "-i",
                path,
                *maps,
                "-f",
                "null",
                "-",
            ],
            timeout=60,
        )
    elif info["category"] == "image" and target != "icns":
        convert.run(["magick", path, "null:"], timeout=60)
    return info


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", nargs="+", choices=list(convert.FORMATS))
    parser.add_argument("--jobs", type=int, choices=range(1, 5), default=3)
    parser.add_argument(
        "--upstream",
        action="store_true",
        help="Download and verify public seed files instead of generating them",
    )
    args = parser.parse_args()
    rows = []
    with tempfile.TemporaryDirectory(prefix="ultraconvert-matrix-") as temporary:
        work = Path(temporary)
        inputs = external_inputs(work) if args.upstream else make_inputs(work)
        originals = {file: sha(file) for file in inputs.values()}
        coordinates = [100.0, 0.0] if args.upstream else [-0.12, 51.5]
        phrase = "pandoc" if args.upstream else "distinctive sentence"
        inputs_by_format = {}
        for category in args.only or convert.FORMATS:
            source = convert.inspect(inputs[category])
            for fmt in convert.FORMATS[category]:
                folder = work / fmt
                folder.mkdir()
                if category == "pdf":
                    fixture = inputs["pdf"]
                else:
                    fixture = output_file(convert.convert_one(source, fmt, folder, 0), fmt)
                info = check_output(fixture, fmt, category == "video" and fmt != "gif")
                inputs_by_format[fmt] = (info, sha(fixture))

        def exercise(pair):
            fmt, target = pair
            source = inputs_by_format[fmt][0]
            row = {"from": fmt, "to": target}
            try:
                with tempfile.TemporaryDirectory(dir=work) as temp:
                    result = convert.convert_one(source, target, Path(temp), 0)
                    output = output_file(result, target)
                    tested = check_output(
                        output,
                        target,
                        source["category"] == "video" and fmt != "gif" and target != "gif",
                    )
                    if (
                        tested["category"] in ("audio", "video")
                        and abs(tested.get("duration", 0) - source.get("duration", 0)) > 0.5
                    ):
                        raise ValueError(f"Unexpected duration {tested.get('duration')}")
                    if target == "icns":
                        convert.run(
                            [
                                "iconutil",
                                "-c",
                                "iconset",
                                output,
                                "-o",
                                Path(temp) / "check.iconset",
                            ]
                        )
                    if target == "geojson":
                        point = json.loads(output.read_text())["features"][0]["geometry"][
                            "coordinates"
                        ]
                        if point[:2] != coordinates:
                            raise ValueError("Point location changed")
                    if target in ("md", "txt"):
                        expected = "Dummy PDF file" if args.upstream and fmt == "pdf" else phrase
                        if expected not in output.read_text():
                            raise ValueError("Document lost its sentence")
                    row["bytes"] = output.stat().st_size
            except Exception as error:
                row["error"] = str(error).replace(str(work), "<test>")[:400] or type(error).__name__
                print("FAIL", fmt, target, row["error"], flush=True)
            return row

        pairs = []
        for fmt, (info, _) in inputs_by_format.items():
            # Construct the expected routes independently of the inspector so
            # a missing target cannot silently reduce matrix coverage.
            category = info["category"]
            expected = list(convert.FORMATS[category])
            if category == "pdf":
                expected = ["png", "jpg", "jpeg", "txt"]
            elif category == "image" or fmt == "txt":
                expected.append("pdf")
            elif category == "video" and fmt != "gif":
                expected += convert.FORMATS["audio"]
            if set(expected) != set(info["targets"]):
                raise RuntimeError(f"{fmt} targets changed: {info['targets']}")
            pairs.extend((fmt, target) for target in expected)
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
            for row in pool.map(exercise, pairs):
                rows.append(row)
                if len(rows) % 50 == 0:
                    print(len(rows), "/", len(pairs), flush=True)
        if any(sha(file) != digest for file, digest in originals.items()):
            raise RuntimeError("Seed file changed")
        for info, original in inputs_by_format.values():
            if sha(Path(info["path"])) != original:
                raise RuntimeError("Source file changed")
    report = (
        ROOT
        / "evidence/local"
        / (
            "matrix"
            + ("-upstream" if args.upstream else "")
            + ("-" + "-".join(args.only) if args.only else "")
            + ".json"
        )
    )
    report.parent.mkdir(parents=True, exist_ok=True)
    failed = sum("error" in row for row in rows)
    report.write_text(
        json.dumps(
            {
                "date": datetime.datetime.now().astimezone().isoformat(),
                "failed": failed,
                "results": rows,
            },
            indent=2,
        )
        + "\n"
    )
    print(f"{len(rows)} pairs, {failed} failed")
    return int(bool(failed))


if __name__ == "__main__":
    raise SystemExit(main())
