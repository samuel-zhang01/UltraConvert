"""Opt-in public fixtures for the local format integration suites."""

import json
import subprocess
from pathlib import Path
from urllib.parse import urlsplit

from test_conversion import sha

MANIFEST = Path(__file__).with_name("upstream-fixtures.json")
HOSTS = {"raw.githubusercontent.com", "samples.ffmpeg.org", "www.gutenberg.org", "www.w3.org"}


def fetch(row, work):
    url = row["url"]
    location = urlsplit(url)
    path = work / row["name"]
    if (
        location.scheme != "https"
        or location.netloc not in HOSTS
        or not path.resolve().is_relative_to(work)
    ):
        raise ValueError("Invalid fixture location")
    path.parent.mkdir(exist_ok=True)
    subprocess.run(
        [
            "/usr/bin/curl",
            "-q",
            "--proto",
            "=https",
            "--fail",
            "--silent",
            "--show-error",
            "--max-time",
            "60",
            "--retry",
            "2",
            "--max-filesize",
            "16000000",
            "--output",
            path,
            url,
        ],
        check=True,
        timeout=200,
    )
    if sha(path) != row["sha256"]:
        raise ValueError(
            f"Upstream content changed for {row['name']}. Review the file before updating its digest."
        )
    return path


def external_inputs(work):
    """Create another route matrix from independent public samples."""

    names = {
        "geo": "gdal/point.geojson",
        "config": "cpython/boolean.toml",
        "image": "Pillow/hopper.png",
        "pdf": "w3c/dummy.pdf",
        "document": "pandoc/README.md",
        "video": "tika/testVideo_3s.mp4",
        "audio": "file-type/fixture.wav",
    }
    rows = {row["name"]: row for row in json.loads(MANIFEST.read_text())}
    return {group: fetch(rows[name], work.resolve()) for group, name in names.items()}
