#!/usr/bin/env python3
"""Local batch conversion engine. No shell interpolation; originals are read only."""

import argparse
import base64
import concurrent.futures
import datetime
import errno
import functools
import json
import math
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
import uuid
import zipfile
from dataclasses import asdict
from pathlib import Path
from urllib.parse import unquote, urlsplit

from defusedxml import ElementTree

import compression_profiles as compression
import guards
import pdf_tools
import structured
from runtime_tools import engine_environment, runtime_environment, tool

FORMATS = {
    "geo": "geojson gpkg shp kml kmz gpx gml wkt".split(),
    "image": "png jpg jpeg heic webp tiff bmp ico icns avif".split(),
    "document": "docx odt rtf md html tex epub mobi azw3 txt".split(),
    "pdf": ["pdf"],
    "video": "mp4 mov webm mkv avi gif m4v 3gp flv ts mts m2ts wmv ogv mpg mpeg mxf vob".split(),
    "audio": "mp3 wav flac aac m4a ogg wma aiff alac opus ape wv".split(),
    "config": "json yaml yml plist toml".split(),
}
# Plans describe groups. Each input still gets its own narrower target list.
PLAN_TARGETS = {
    **FORMATS,
    "video": FORMATS["video"] + FORMATS["audio"],
    "image": FORMATS["image"] + ["pdf"],
    "document": FORMATS["document"] + ["pdf"],
    "pdf": pdf_tools.TARGETS,
}
ALIASES = {
    "tif": "tiff",
    "heif": "heic",
    "markdown": "md",
    "htm": "html",
    "aif": "aiff",
    "azw": "azw3",
}
PANDOC = {
    "md": "markdown",
    "html": "html",
    "tex": "latex",
    "epub": "epub",
    "docx": "docx",
    "odt": "odt",
    "rtf": "rtf",
}
AUDIO = {
    "mp3": ["-c:a", "libmp3lame", "-q:a", "2"],
    "wav": ["-c:a", "pcm_s24le"],
    "flac": ["-c:a", "flac"],
    "aac": ["-c:a", "aac", "-b:a", "192k", "-f", "adts"],
    "m4a": ["-c:a", "aac", "-b:a", "192k", "-f", "ipod"],
    "ogg": ["-c:a", "libvorbis", "-q:a", "6"],
    "wma": ["-c:a", "wmav2", "-b:a", "192k", "-f", "asf"],
    "aiff": ["-c:a", "pcm_s24be"],
    "alac": ["-c:a", "alac", "-f", "ipod"],
    "opus": ["-c:a", "libopus", "-b:a", "128k"],
    # Gapless MP3 decoding can start with fewer than the minimum 128 samples.
    "wv": ["-af", "asetnsamples=n=4096:p=0", "-c:a", "wavpack"],
}
CANCEL = threading.Event()
PROCESSES = set()
LOCK = threading.Lock()
EVENT_LOCK = threading.Lock()
ENGINE_ENV = {
    "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
    "PYTHONDONTWRITEBYTECODE": "1",
    "MAGICK_CONFIGURE_PATH": str(Path(__file__).resolve().parent),
    "MAGICK_THREAD_LIMIT": "2",
    "PROJ_NETWORK": "OFF",
    "LIBKML_EXTERNAL_STYLE": "NO",
    "LIBKML_RESOLVE_STYLE": "NO",
    "GML_SKIP_RESOLVE_ELEMS": "ALL",
    "GML_DOWNLOAD_SCHEMA": "NO",
    "GDAL_HTTP_TIMEOUT": "10",
}
ENGINE_ENV.update(runtime_environment())
for key in ("GDAL_DATA", "PROJ_DATA", "GDAL_DRIVER_PATH"):
    if key in ENGINE_ENV:
        os.environ[key] = ENGINE_ENV[key]
for key in (
    "PROJ_NETWORK",
    "LIBKML_EXTERNAL_STYLE",
    "LIBKML_RESOLVE_STYLE",
    "GML_SKIP_RESOLVE_ELEMS",
    "GML_DOWNLOAD_SCHEMA",
):
    os.environ[key] = ENGINE_ENV[key]


def run(args, cwd=None, log=None, timeout=21600, progress=None, strict=False):
    if CANCEL.is_set():
        raise InterruptedError("Conversion cancelled")
    args = [tool(args[0]), *map(str, args[1:])]
    env = engine_environment(ENGINE_ENV)
    # File-backed streams prevent verbose/malicious engines exhausting memory or
    # deadlocking the caller's pipe readers. Only a bounded result/tail is read.
    with tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err:
        process = subprocess.Popen(
            args,
            cwd=cwd,
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=out,
            stderr=err,
            start_new_session=True,
        )
        with LOCK:
            PROCESSES.add(process)
        started = time.monotonic()
        stopping = None
        timed_out = False
        offset = 0
        pending = b""
        try:
            while process.poll() is None:
                now = time.monotonic()
                if CANCEL.is_set() or now - started > timeout:
                    timed_out = timed_out or now - started > timeout
                    if stopping is None:
                        stopping = now
                        try:
                            os.killpg(process.pid, signal.SIGTERM)
                        except ProcessLookupError:
                            pass
                    elif now - stopping > 2:
                        try:
                            os.killpg(process.pid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                if (
                    os.fstat(out.fileno()).st_size > 32 * 1024 * 1024
                    or os.fstat(err.fileno()).st_size > 8 * 1024 * 1024
                ):
                    try:
                        os.killpg(process.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    process.wait()
                    raise ValueError("Engine output exceeded the safety limit")
                if progress is not None and stopping is None:
                    chunk = os.pread(out.fileno(), 4096, offset)
                    offset += len(chunk)
                    *lines, pending = (pending + chunk).split(b"\n")
                    if len(pending) > 1024:
                        pending = b""
                    for line in lines:
                        key, _, value = line.partition(b"=")
                        if key == b"out_time_us" and len(value) <= 16 and value.isdigit():
                            progress(int(value) / 1_000_000)
                try:
                    process.wait(timeout=0.1)
                except subprocess.TimeoutExpired:
                    pass
            process.wait()
            if os.fstat(err.fileno()).st_size > 8 * 1024 * 1024:
                raise ValueError("Engine output exceeded the safety limit")
            out.seek(0)
            raw = out.read(32 * 1024 * 1024 + 1)
            if len(raw) > 32 * 1024 * 1024:
                raise ValueError("Engine output exceeded the safety limit")
            stdout = raw.decode("utf-8", errors="replace")
            err.seek(0, os.SEEK_END)
            err.seek(max(0, err.tell() - 2000))
            stderr = err.read().decode("utf-8", errors="replace")
        finally:
            if process.poll() is None:
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                process.wait()
            with LOCK:
                PROCESSES.discard(process)
    if log is not None:
        log.append({"command": args, "stderr": stderr, "returncode": process.returncode})
    if CANCEL.is_set():
        raise InterruptedError("Conversion cancelled")
    if timed_out:
        raise TimeoutError(f"{Path(args[0]).name} exceeded the conversion time limit")
    if process.returncode or (strict and stderr.strip()):
        detail = stderr.strip() or stdout.strip() or "conversion failed"
        raise RuntimeError(f"{Path(args[0]).name}: {detail[:2000]}")
    return stdout


def probe(path, *, measure_aac=False):
    # Raw ADTS has no duration index. A bitrate guess can be far off for short
    # variable-rate recordings. Bound the packet walk and reuse this probe.
    limit = 8192
    packet_args = (
        ["-show_entries", "packet=duration_time", "-read_intervals", f"%+#{limit + 1}"]
        if measure_aac
        else []
    )
    result = json.loads(
        run(
            [
                "ffprobe",
                "-v",
                "error",
                "-protocol_whitelist",
                "file,pipe",
                *packet_args,
                "-show_format",
                "-show_streams",
                "-of",
                "json",
                path,
            ],
            timeout=60,
        )
    )
    packets = result.pop("packets", [])
    if result.get("format", {}).get("format_name") == "aac" and 0 < len(packets) <= limit:
        durations = [
            float(packet.get("duration_time") or 0) if packet.get("duration_time") != "N/A" else 0
            for packet in packets
        ]
        if all(0 < value < 1 for value in durations):
            result["format"]["duration"] = math.fsum(durations)
    return result


_ESTIMATE_CHANGED = "The source changed. Add it again and retry the estimate."
_REVIEW_CHANGED = "Source changed after recognition; select it again"
_COMPANION_CHANGED = "A companion file changed. Select the source again."
_REVIEW_REJECTED = "This file was not ready for conversion. Review it again."
_REVIEW_INVALID = "The reviewed file list does not match this selection. Add the files again."
_SHP_SIDECARS = (".shx", ".dbf", ".prj", ".cpg", ".sbn", ".sbx", ".qix")
_COMPANIONS = {
    "wkt": (".attributes.json", ".prj"),
    "gml": (".xsd",),
    # The Shapefile driver also recognizes uppercase extensions on
    # case-sensitive filesystems. Include metadata from GDAL/Esri exports.
    "shp": (*_SHP_SIDECARS, *(s.upper() for s in _SHP_SIDECARS), ".shp.xml", ".SHP.XML"),
    # SQLite data may still reside in a journal or a write-ahead log.
    # The shared-memory index is transient and is not part of the data.
    "gpkg": ("-journal", "-wal"),
}


def _diagnostic(message):
    """Keep even an unusually long decoder error inside the UI's response budget."""
    raw = message[:4097].encode("utf-8", errors="replace")
    if len(raw) > 4096:
        return raw[:4093].decode("utf-8", errors="ignore") + "…"
    return raw.decode("utf-8")


def _fingerprint(metadata):
    return [metadata.st_dev, metadata.st_ino, metadata.st_size, metadata.st_mtime_ns]


def _valid_version(value):
    return isinstance(value, list) and len(value) == 4 and all(type(v) is int for v in value)


def _companion_versions(path, fmt, *, reviewed=False):
    """Record present and absent sidecars. No path comes from the review file."""
    versions = {}
    for suffix in _COMPANIONS[fmt]:
        companion = (
            path.with_name(path.name + suffix) if fmt == "gpkg" else path.with_suffix(suffix)
        )
        try:
            metadata = companion.lstat()
        except OSError as exc:
            if exc.errno not in (errno.ENOENT, errno.ENAMETOOLONG):
                raise
            versions[suffix] = None
            continue
        if reviewed and not stat.S_ISREG(metadata.st_mode):
            raise ValueError("A companion must be a regular file beside the source.")
        versions[suffix] = _fingerprint(metadata)
    return versions


def _check_companions(path, info):
    fmt = info["format"]
    if fmt in _COMPANIONS:
        try:
            if info.get("companions") != _companion_versions(path, fmt, reviewed=True):
                raise ValueError(_COMPANION_CHANGED)
        except OSError as exc:
            raise ValueError(_COMPANION_CHANGED) from exc


def _file_info(path, error=None):
    return {
        "path": str(path),
        "name": path.name,
        "format": "",
        "category": "",
        "targets": [],
        "error": error,
    }


def inspect(path, *, expected_fingerprint=None):
    path = Path(path).expanduser().absolute()
    if CANCEL.is_set():
        return _file_info(path, "Conversion cancelled")
    info = _file_info(path)
    try:
        if path.is_symlink():
            path = path.resolve(strict=True)
            info["path"] = str(path)
        if not path.is_file():
            raise ValueError("Select files; folders are not converted recursively")
        metadata = path.stat()
        fingerprint = _fingerprint(metadata)
        if expected_fingerprint is not None and expected_fingerprint != ":".join(
            map(str, fingerprint)
        ):
            # A stale estimate request must not decode the replacement file.
            raise ValueError(_ESTIMATE_CHANGED)
        info["size_bytes"] = metadata.st_size
        info["fingerprint"] = fingerprint
        ext = ALIASES.get(path.suffix[1:].lower(), path.suffix[1:].lower())
        with path.open("rb") as stream:
            head = stream.read(8192)
        fmt, category, media = None, None, None
        parsed_json = False
        data = None
        if head.startswith(b"%PDF-"):
            fmt, category = "pdf", "pdf"
            info["pages"] = len(pdf_tools.pages(path, run))
        elif head.startswith(b"PK") and zipfile.is_zipfile(path):
            guards.validate_archive(path)
            with zipfile.ZipFile(path) as archive:
                names = archive.namelist()
                if "word/document.xml" in names:
                    fmt, category = "docx", "document"
                elif "mimetype" in names and archive.getinfo("mimetype").file_size < 256:
                    mime = archive.read("mimetype").strip()
                    if mime == b"application/epub+zip":
                        fmt, category = "epub", "document"
                    elif mime == b"application/vnd.oasis.opendocument.text":
                        fmt, category = "odt", "document"
                if fmt is None and any(n.lower().endswith(".kml") for n in names):
                    fmt, category = "kmz", "geo"
        elif head.startswith(b"bplist00"):
            fmt, category = "plist", "config"
        elif head.removeprefix(b"\xef\xbb\xbf").lstrip().startswith(b"{\\rtf"):
            fmt, category = "rtf", "document"
        elif head.startswith(b"icns"):
            fmt, category = "icns", "image"
        elif head[60:68] == b"BOOKMOBI":
            fmt, category = ("azw3" if ext == "azw3" else "mobi"), "document"
        elif head.startswith(b"SQLite format 3\0"):
            # OGC GeoPackage application_id, including 1.0 and 1.1. Opening
            # SQLite here can deadlock against a concurrent fork on macOS.
            if head[68:72] not in (b"GPKG", b"GP10", b"GP11"):
                raise ValueError("This SQLite database is not a GeoPackage")
            fmt, category = "gpkg", "geo"
        if not fmt and ext == "txt" and b"\0" not in head:
            # Treat printable markup in plain text as literal, never linked content.
            pdf_tools.read_text(path)
            fmt, category = "txt", "document"
        if not fmt and (head.lstrip().startswith(b"<") or b"<plist" in head):
            try:
                with path.open("rb") as stream:
                    root = next(ElementTree.iterparse(stream, events=("start",)))[1].tag
                local = root.split("}")[-1].lower()
                if local in ("kml", "gpx", "plist"):
                    fmt, category = local, ("config" if local == "plist" else "geo")
                elif "opengis.net/gml" in root or ext == "gml":
                    fmt, category = "gml", "geo"
                elif local == "html":
                    fmt, category = "html", "document"
            except ElementTree.ParseError:
                pass
        if not fmt and (
            head.lstrip().startswith((b"{", b"["))
            or (ext in ("json", "geojson") and b"\0" not in head)
        ):
            try:
                if metadata.st_size > guards.MAX_CONFIG_BYTES and ext == "geojson":
                    fmt, category = "geojson", "geo"
                    data = None
                else:
                    data = structured.load(path, "json")
                    parsed_json = True
                geotypes = {
                    "Feature",
                    "FeatureCollection",
                    "Point",
                    "LineString",
                    "Polygon",
                    "MultiPoint",
                    "MultiLineString",
                    "MultiPolygon",
                    "GeometryCollection",
                }
                geo = (
                    isinstance(data, dict)
                    and isinstance(data.get("type"), str)
                    and data.get("type") in geotypes
                    and any(
                        k in data for k in ("geometry", "coordinates", "features", "geometries")
                    )
                )
                if not fmt:
                    fmt, category = ("geojson", "geo") if geo else ("json", "config")
            except ValueError, UnicodeDecodeError:
                if ext in ("json", "geojson"):
                    raise
        # Bypass the separate MIME subprocess only on strong signatures.
        # The decoder still validates the actual file, including dimensions.
        image = (
            head.startswith(
                (b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff", b"GIF87a", b"GIF89a", b"II*\0", b"MM\0*")
            )
            or (head[:4] == b"RIFF" and head[8:12] == b"WEBP")
            or head[4:12] in (b"ftypavif", b"ftypheic", b"ftypmif1")
        )
        av = (
            head.startswith((b"fLaC", b"OggS", b"ID3", b"wvpk", b"\x1aE\xdf\xa3"))
            or (head[:4] == b"RIFF" and head[8:12] in (b"WAVE", b"AVI "))
            or head[4:12] in (b"ftypisom", b"ftypmp42", b"ftypmp41", b"ftypM4A ", b"ftypqt  ")
        )
        if not fmt and not av and not image and ext not in FORMATS["image"]:
            image = run(["file", "-b", "--mime-type", str(path)], timeout=30).startswith("image/")
        if not fmt and not av and (image or ext in FORMATS["image"]):
            with tempfile.TemporaryDirectory(prefix="ultraconvert-identify-") as temp:
                safe_input = Path(temp) / ("input." + (ext if ext in FORMATS["image"] else "img"))
                safe_input.symlink_to(path)
                identified = run(
                    ["magick", "identify", "-ping", "-format", "%m\t%w\t%h\n", safe_input],
                    timeout=60,
                ).splitlines()
            image_metadata = identified[0].split("\t")
            image_fmt = image_metadata[0].lower()
            if len(image_metadata) == 3:
                for key, raw in zip(("width", "height"), image_metadata[1:], strict=True):
                    if raw.isdecimal() and 0 < int(raw) <= 1_000_000:
                        info[key] = int(raw)
            image_fmt = {"jpeg": "jpg", "heif": "heic", "icon": "ico"}.get(image_fmt, image_fmt)
            if image_fmt == "gif":
                fmt, category = "gif", "video"
            elif image_fmt in FORMATS["image"]:
                fmt, category = image_fmt, "image"
            else:
                raise ValueError(f"Image format {image_fmt} is outside the configured set")
        if not fmt and not av and ext in FORMATS["geo"]:
            fmt, category = ext, "geo"
        if not fmt and not av and ext in FORMATS["config"]:
            fmt, category = ext, "config"
        if not fmt and not av and ext in FORMATS["document"]:
            if ext == "txt":
                raise ValueError(pdf_tools.ENCODING)
            if ext not in ("md", "html", "tex"):
                raise ValueError(f"Missing or invalid {ext.upper()} file header")
            fmt, category = ext, "document"
        if not fmt and not av and ext == "pdf":
            raise ValueError(pdf_tools.INVALID)
        if not fmt:
            short_aac = ext == "aac" and metadata.st_size <= 4 * 1024 * 1024
            media = probe(path, measure_aac=short_aac)
            streams = media.get("streams", [])
            video = any(
                s["codec_type"] == "video" and not s.get("disposition", {}).get("attached_pic")
                for s in streams
            )
            audio = any(s["codec_type"] == "audio" for s in streams)
            category = "video" if video else "audio" if audio else None
            if not category:
                raise ValueError("Could not recognise a supported file format")
            container = media.get("format", {}).get("format_name", "").split(",")[0]
            mapped = {
                "matroska": "mkv",
                "asf": "wmv" if video else "wma",
                "mpegts": "ts",
                "mpeg": "mpg",
                "mpegvideo": "mpg",
                "wavpack": "wv",
                "mov": "mp4" if video else "m4a",
            }
            compatible = {
                "mov": ["mp4", "mov", "m4v", "3gp", "m4a", "alac"],
                "matroska": ["mkv", "webm"],
                "asf": ["wmv", "wma"],
                "mpegts": ["ts", "mts", "m2ts"],
                "mpeg": ["mpg", "mpeg", "vob"],
                "mpegvideo": ["mpg", "mpeg"],
                "ogg": ["ogg", "ogv", "opus"],
                "wavpack": ["wv"],
            }
            fmt = (
                ext
                if ext in compatible.get(container, [container]) and ext in FORMATS[category]
                else mapped.get(container, container)
            )
            if container == "ogg" and video:
                fmt = "ogv"
            if container == "ogg" and not video:
                fmt = "opus" if any(s.get("codec_name") == "opus" for s in streams) else "ogg"
            if container == "mov" and category == "audio":
                fmt = "m4a"
            if category == "audio" and any(s.get("codec_name") == "alac" for s in streams):
                fmt = "alac"
            if fmt not in FORMATS[category]:
                raise ValueError(
                    f"Recognised {container}; no configured conversion profile for this format"
                )
        targets = list(FORMATS[category])
        if category in ("pdf", "image") or fmt == "txt":
            targets = list(PLAN_TARGETS[category])
        if category == "video":
            media = media or probe(path)
            if any(s["codec_type"] == "audio" for s in media.get("streams", [])):
                targets += FORMATS["audio"]
        if media:
            info.update(compression.media_metadata(media))
            if info.get("channels", 0) > 2 and "ape" in targets:
                # Our local APE verifier accepts mono and stereo only.
                targets.remove("ape")
            if category == "video":
                # Distinguish unavailable audio timing from the duration of
                # the container. The slider uses the first mapped audio track.
                info["audio_duration"] = compression.primary_audio_seconds(media)
                video_seconds = primary_video_seconds(media)
                if video_seconds:
                    info["video_duration"] = video_seconds
        if category == "config":
            structured.signature(data if parsed_json else structured.load(path, fmt))
        if fmt in _COMPANIONS:
            info["companions"] = _companion_versions(path, fmt)
        if (
            category == "document"
            and fmt in ("md", "html", "tex", "rtf")
            and metadata.st_size > guards.MAX_TEXT_BYTES
        ):
            raise ValueError("Text document exceeds the 64 MiB safety limit")
        info.update(format=fmt, category=category, targets=targets)
    except Exception as exc:
        info["error"] = _diagnostic(str(exc))
    return info


def _read_review(manifest, files):
    """Bind the GUI review to its original absolute paths before resolving any links."""
    try:
        rows = json.loads(
            guards.bounded_read(manifest, 32 * 1024 * 1024),
            object_pairs_hook=structured.unique_pairs,
        )
    except (ValueError, RecursionError, OSError) as exc:
        raise ValueError(_REVIEW_INVALID) from exc
    if not isinstance(rows, list) or not 1 <= len(rows) <= guards.MAX_FILES:
        raise ValueError(_REVIEW_INVALID)
    reviewed = {}
    for row in rows:
        if not isinstance(row, dict) or "fingerprint" not in row:
            raise ValueError(_REVIEW_INVALID)
        path, version, error = row.get("path"), row["fingerprint"], row.get("error")
        if (
            not isinstance(path, str)
            or not os.path.isabs(path)
            or "\x00" in path
            or str(Path(path)) != path
            or ".." in Path(path).parts
        ):
            raise ValueError(_REVIEW_INVALID)
        if version is not None and (not _valid_version(version) or error is not None):
            raise ValueError(_REVIEW_INVALID)
        if "companions" in row:
            companions = row["companions"]
            if (
                version is None
                or not isinstance(companions, dict)
                or not any(companions.keys() == set(keys) for keys in _COMPANIONS.values())
                or any(v is not None and not _valid_version(v) for v in companions.values())
            ):
                raise ValueError(_REVIEW_INVALID)
        if error is not None and not isinstance(error, str):
            raise ValueError(_REVIEW_INVALID)
        if path in reviewed and reviewed[path] != row:
            raise ValueError(_REVIEW_INVALID)
        reviewed[path] = row
    if list(reviewed) != files:
        raise ValueError(_REVIEW_INVALID)
    return reviewed


def _matches_source(path, fingerprint, *, reviewed):
    # The first inspection returned canonical paths. A link introduced since
    # then can redirect Convert Here even if the file itself has the same inode.
    try:
        if reviewed and path.resolve(strict=True) != path:
            return False
        return _fingerprint(path.stat()) == fingerprint
    except OSError:
        return False


def _inspect_reviewed(row):
    path = Path(row["path"])
    if CANCEL.is_set():
        return _file_info(path, "Conversion cancelled")
    version = row["fingerprint"]
    if version is None:
        return _file_info(path, _diagnostic(row.get("error") or _REVIEW_REJECTED))
    if not _matches_source(path, version, reviewed=True):
        return _file_info(path, _REVIEW_CHANGED)
    info = inspect(path, expected_fingerprint=":".join(map(str, version)))
    if (
        info["path"] != row["path"]
        or info.get("fingerprint") != version
        or not _matches_source(path, version, reviewed=True)
    ):
        return _file_info(path, _REVIEW_CHANGED)
    if info.get("companions") != row.get("companions"):
        return _file_info(path, _COMPANION_CHANGED)
    return info


def _redirected_review_folder(folder, review):
    """Refuse an output/report root reached via a replaced reviewed folder."""
    if not review:
        return False
    # Compare filesystem identities instead of path spellings. macOS can
    # resolve case variants, Unicode normalization variants and other links
    # to the very same directory. Include the nearest existing ancestors if
    # the destination itself has not been created yet.
    parents = {parent for path in review for parent in Path(path).parents}
    links = [parent for parent in parents if parent.is_symlink()]
    if not links:
        return False
    actual = folder.resolve()
    identities = set()
    for parent in (actual, *actual.parents):
        try:
            st = parent.stat()
        except FileNotFoundError:
            continue
        identities.add((st.st_dev, st.st_ino))
    for parent in links:
        try:
            st = parent.stat()
        except FileNotFoundError:
            continue
        if (st.st_dev, st.st_ino) in identities:
            return True
    return False


def image_convert(source, fmt, dest, target, stage, execute, quality=None):
    notes = []
    # ImageMagick expands %d even inside a destination directory. Use paths
    # relative to the private working directory and prefix option-like names.
    link = stage / f".uc-input.{fmt}"
    link.symlink_to(source)
    try:
        actual = link
        if fmt == "icns":
            actual = stage / ".uc-icns.png"
            execute(["sips", "-s", "format", "png", str(link), "--out", str(actual)])
            notes.append(
                "ICNS input uses the native macOS image representation; original icon size variants may be collapsed."
            )
        if target == "pdf":
            pdf_tools.image_to_pdf(actual, dest, execute)
            notes.append("Destination flattens transparency onto white.")
        elif target == "icns":
            iconset = stage / "_icon.iconset"
            iconset.mkdir()
            for size in (16, 32, 128, 256, 512):
                for scale in (1, 2):
                    px = size * scale
                    name = f"icon_{size}x{size}{'@2x' if scale == 2 else ''}.png"
                    execute(
                        [
                            "magick",
                            "./" + actual.name + "[0]",
                            "-auto-orient",
                            "-resize",
                            f"{px}x{px}",
                            "-background",
                            "none",
                            "-gravity",
                            "center",
                            "-extent",
                            f"{px}x{px}",
                            "./" + iconset.name + "/" + name,
                        ]
                    )
            execute(["iconutil", "-c", "icns", str(iconset), "-o", str(dest)])
            shutil.rmtree(iconset)
            notes.append("ICNS generated at standard macOS icon sizes; first source image is used.")
        else:
            args = ["magick", "./" + actual.name, "-auto-orient"]
            if target in ("jpg", "jpeg", "bmp"):
                args += ["-background", "white", "-alpha", "remove", "-alpha", "off"]
                notes.append("Destination flattens transparency onto white.")
            if target == "ico":
                args += ["-resize", "256x256", "-define", "icon:auto-resize=256,128,64,48,32,16"]
            execute([*args, *compression.image_options(target, quality), "./" + dest.name])
            outputs = [p for p in stage.glob(f"*.{target}") if p not in (actual, link)]
            for path in outputs:
                execute(["magick", "identify", "-ping", "./" + path.name])
            if len(outputs) > 1:
                notes.append(
                    "Multi-image source exported as numbered image files; keep the bundle together."
                )
    finally:
        link.unlink(missing_ok=True)
        (stage / ".uc-icns.png").unlink(missing_ok=True)
    return notes


def primary_video_seconds(media):
    # A container may outlast its picture stream (audio tails, subtitles).
    # Use only the first real video stream for truncation checks.
    for stream in media.get("streams", []):
        if stream.get("codec_type") == "video" and not stream.get("disposition", {}).get(
            "attached_pic"
        ):
            return compression.stream_seconds(media, stream)
    return None


def media_convert(
    source, dest, target, stage, execute, quality=None, sample=None, info=None, video_settings=None
):
    if video_settings and target not in compression.ADVANCED_CONTAINERS:
        raise ValueError(compression.VIDEO_TARGET_ERROR)
    start = sample[0] if sample else 0
    # Unindexed transport streams can seek *after* the previous keyframe,
    # leaving all or part of a four-second sample audio-only. Decode a
    # bounded lead-in before encoding the requested scene in these files.
    transport = (info or {}).get("format") in ("ts", "mts", "m2ts")
    lead_in = min(start, 15) if transport else 0
    seek = start - lead_in
    base = [
        "ffmpeg",
        "-nostdin",
        "-hide_banner",
        "-loglevel",
        "warning",
        "-n",
        "-threads",
        "2",
        "-filter_threads",
        "2",
        "-filter_complex_threads",
        "2",
        "-protocol_whitelist",
        "file,pipe",
        # A zero seek can jump past the only keyframe in short AVI/FLV
        # clips. Read the beginning exactly as the actual conversion does.
        *(["-ss", f"{seek:.6f}"] if seek > 0 else []),
        "-i",
        str(source),
        *(["-ss", f"{lead_in:.6f}"] if lead_in > 0 else []),
    ]
    notes = [
        "Media export uses the first video/audio stream; subtitles, attachments and extra tracks are not retained. Lossy formats re-encode."
    ]
    channels = (info or {}).get("channels", 0)
    if video_settings:
        if video_settings.muted and channels:
            notes = ["Sound was removed. Only the first video track was exported."]
        if video_settings.codec == "hevc":
            notes.append("HEVC video may require a compatible player.")
    channel_options = []
    if channels > 2 and target in ("mp3", "wma", "wmv", "mpg", "mpeg", "vob", "3gp"):
        channel_options = ["-ac", "2"]
        notes.append(f"{target.upper()} uses a stereo mix of the {channels}-channel source.")
    elif channels == 6 and target in ("opus", "webm"):
        # libopus requires the standard 5.1 layout rather than 5.1(side).
        channel_options = ["-af", "aformat=channel_layouts=5.1"]
    if target in FORMATS["audio"]:
        if target == "ape":
            wav = stage / "_audio.wav"
            execute([*base, "-map", "0:a:0", "-vn", "-c:a", "pcm_s24le", str(wav)])
            execute(["mac", str(wav), str(dest), "-c2000"])
            wav.unlink()
        else:
            audio = compression.audio_options(target, quality)
            execute(
                [
                    *base,
                    "-map",
                    "0:a:0",
                    "-vn",
                    *(audio if audio is not None else AUDIO[target]),
                    *channel_options,
                    str(dest),
                ]
            )
        if target == "alac":
            notes.append(
                "ALAC is Apple Lossless audio in an M4A container; the saved extension is .m4a."
            )
    elif target == "gif":
        execute(
            [
                *base,
                "-an",
                "-filter_complex",
                "[0:V:0]fps=12,scale=640:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse",
                "-loop",
                "0",
                str(dest),
            ]
        )
        notes.append("GIF uses 12 fps and 640-pixel width, with no audio.")
    else:
        args = ["-map", "0:V:0", "-map", "0:a:0?", "-threads", "2"]
        if target == "webm":
            args += [
                "-vf",
                "format=yuv420p|yuva420p",
                "-c:v",
                "libvpx-vp9",
                "-crf",
                "30",
                "-b:v",
                "0",
                "-c:a",
                "libopus",
            ]
        elif target == "ogv":
            args += ["-c:v", "libtheora", "-q:v", "7", "-c:a", "libvorbis"]
        elif target == "wmv":
            args += ["-c:v", "wmv2", "-b:v", "4M", "-c:a", "wmav2", "-f", "asf"]
        elif target in ("mpg", "mpeg", "vob"):
            args += [
                "-c:v",
                "mpeg2video",
                "-q:v",
                "3",
                "-c:a",
                "mp2",
                "-ar",
                "48000",
                "-f",
                "vob" if target == "vob" else "mpeg",
            ]
        elif target == "mxf":
            args += [
                "-vf",
                "scale=1920:1080,fps=25,format=yuv422p",
                "-c:v",
                "mpeg2video",
                "-b:v",
                "50M",
                "-c:a",
                "pcm_s16le",
                "-ar",
                "48000",
                "-f",
                "mxf",
            ]
            notes.append(
                "MXF uses 1080p25 MPEG-2 4:2:2 and 48 kHz PCM; check broadcast specifications separately."
            )
        else:
            args += [
                "-vf",
                "scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p",
                "-c:v",
                "libx264",
                "-preset",
                "fast",
                "-crf",
                "20",
                "-c:a",
                "aac",
                "-b:a",
                "192k",
            ]
            if target in ("mp4", "m4v", "mov"):
                args += ["-movflags", "+faststart", "-f", "mov" if target == "mov" else "mp4"]
            elif target in ("ts", "mts", "m2ts"):
                args += ["-f", "mpegts"]
                if target == "m2ts":
                    args += ["-mpegts_m2ts_mode", "1"]
            elif target == "3gp":
                args += ["-ar", "44100", "-f", "3gp"]
            elif target == "flv":
                args += ["-f", "flv"]
        args = compression.override_options(args, compression.video_options(target, quality))
        if video_settings:
            args = video_settings.options(target, args)
        try:
            execute(
                base
                + args
                + channel_options
                + (["-t", f"{sample[1]:.6f}"] if sample else [])
                + [str(dest)]
            )
        except RuntimeError as exc:
            if (
                video_settings
                and video_settings.codec == "hevc"
                and "Unknown encoder 'libx265'" in str(exc)
            ):
                raise ValueError(
                    "HEVC encoding is unavailable. Choose H.264 or install FFmpeg with libx265."
                ) from exc
            raise
    data = probe(dest)
    if video_settings:
        video_settings.verify(data)
    required = "audio" if target in FORMATS["audio"] else "video"
    if not any(s["codec_type"] == required for s in data.get("streams", [])):
        raise ValueError(f"Output has no {required} stream")
    return notes, data


def _estimate_source(info):
    if CANCEL.is_set():
        raise InterruptedError("Size estimate cancelled")
    source = Path(info["path"])
    try:
        current = source.stat()
    except FileNotFoundError as exc:
        raise ValueError(_ESTIMATE_CHANGED) from exc
    if _fingerprint(current) != info.get("fingerprint"):
        raise ValueError(_ESTIMATE_CHANGED)
    return source


def estimate_image(info, target, quality):
    """Use the normal image encoder in a private, disposable directory."""
    if info["error"] or info["category"] != "image" or target not in compression.IMAGE_TARGETS:
        raise ValueError("Choose one supported image and a lossy image format.")
    compression.validate_quality(quality)
    source = _estimate_source(info)
    deadline = time.monotonic() + 30

    def execute(args):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("Image size estimate timed out.")
        try:
            run(args, cwd=stage, timeout=remaining)
        except TimeoutError as exc:
            raise TimeoutError("Image size estimate timed out.") from exc

    with tempfile.TemporaryDirectory(prefix="ultraconvert-size-") as temporary:
        stage = Path(temporary)
        dest = stage / f"sample.{target}"
        image_convert(source, info["format"], dest, target, stage, execute, quality)
        # A multi-page TIFF or icon may produce a numbered set of images.
        # Include every verified output and never count the source symlink.
        sizes = [
            path.stat().st_size
            for path in stage.glob(f"*.{target}")
            if not path.is_symlink() and path.is_file()
        ]
        if not sizes or not all(sizes):
            raise ValueError("The image estimate produced no readable output.")
    _estimate_source(info)
    return {"estimated_bytes": sum(sizes), "output_count": len(sizes)}


def estimate_video(info, target, quality, progress=None, video_settings=None):
    if info["error"] or info["category"] != "video" or target not in compression.VIDEO_TARGETS:
        raise ValueError("Choose one supported video and a lossy video format.")
    compression.validate_quality(quality)
    duration = info.get("duration")
    muted = video_settings is not None and video_settings.muted
    if muted:
        duration = info.get("video_duration") or duration
    if (
        type(duration) not in (int, float)
        or not math.isfinite(duration)
        or not 0 < duration <= 1e12
    ):
        raise ValueError("The video duration could not be read.")
    source = _estimate_source(info)
    # Encode at most twelve seconds, with the same output profile used by
    # Convert. Short clips are sampled once; longer clips sample three scenes.
    samples = (
        [(0, duration)]
        if duration <= 12
        else [((duration - 4) * fraction, 4) for fraction in (0.15, 0.5, 0.85)]
    )
    total_bytes = 0
    total_seconds = 0
    with tempfile.TemporaryDirectory(prefix="ultraconvert-size-") as temporary:
        stage = Path(temporary)
        for index, sample in enumerate(samples):
            if progress:
                progress(index, len(samples))
            dest = stage / f"sample-{index}.{target}"
            _, sample_probe = media_convert(
                source,
                dest,
                target,
                stage,
                lambda args: run(args, timeout=30),
                quality,
                sample,
                info=info,
                video_settings=video_settings,
            )
            seconds = compression.media_metadata(sample_probe).get("duration", 0)
            # A muted full clip may end before its container when the audio
            # runs longer and the source omits picture timing (e.g. WebM).
            # We measured every encoded byte in this case. Keep all duration
            # checks for partial samples, which are extrapolated.
            audio_tail = (
                muted
                and len(samples) == 1
                and info.get("channels")
                and not info.get("video_duration")
            )
            if not 0 < seconds <= sample[1] + 1 or (not audio_tail and seconds < sample[1] * 0.8):
                raise ValueError("A sample could not be read near its requested position.")
            # A full-length audio track can mask missing picture frames
            # after a seek, making a partial sample look complete.
            picture = primary_video_seconds(sample_probe)
            if sample[0] and picture and picture < sample[1] * 0.8:
                raise ValueError("A sample could not be read near its requested position.")
            total_seconds += seconds
            total_bytes += dest.stat().st_size
            dest.unlink()
            _estimate_source(info)
    return {
        # Full short clips already include all header bytes and encoder
        # padding. Rescaling by the padded duration undercounts these files.
        "estimated_bytes": total_bytes
        if len(samples) == 1
        else round(total_bytes * duration / total_seconds),
        "sample_seconds": total_seconds,
    }


def document_convert(source, fmt, dest, target, stage, execute):
    notes = [
        "Document conversion preserves content structure where supported; exact pagination, fonts and complex layouts may change. DRM-protected ebooks are unsupported."
    ]
    actual, actual_fmt = source, fmt
    if fmt == "txt":
        if target == "pdf":
            pdf_tools.text_to_pdf(source, dest, execute)
            return notes
        if target == "txt":
            pdf_tools.read_text(source)
            shutil.copyfile(source, dest)
            return []
        actual, actual_fmt = stage / ".uc-text.html", "html"
        pdf_tools.text_template(pdf_tools.read_text(source), actual, preformatted=False)
    if fmt in ("mobi", "azw3"):
        actual, actual_fmt = stage / ".uc-input.epub", "epub"
        execute(["ebook-convert", str(source), str(actual)])
    # Read the document once, retaining packaged media. Embed local linked images
    # explicitly so the writer's sandbox need not access arbitrary paths or URLs.
    ast = json.loads(
        execute(
            [
                "pandoc",
                str(actual),
                "--sandbox",
                "--fail-if-warnings",
                "-f",
                PANDOC[actual_fmt],
                "-t",
                "json",
                "--extract-media",
                "_embedded",
            ]
        )
    )
    media = stage / "media"

    def images(node):
        if isinstance(node, dict):
            if node.get("t") == "Image":
                link = node["c"][2][0]
                parsed = urlsplit(link)
                if parsed.netloc and parsed.scheme not in ("http", "https"):
                    raise ValueError("Document image uses an unsupported remote resource")
                if parsed.scheme in ("http", "https"):
                    if target in ("md", "html", "tex"):
                        notes.append(
                            "External image references remain links; they were not downloaded."
                        )
                        return
                    raise ValueError(
                        "A linked image uses the internet. Save it locally and update the document link before creating a self-contained document."
                    )
                if parsed.scheme == "data":
                    header, encoded = link.split(",", 1)
                    if ";base64" not in header:
                        raise ValueError("Non-base64 image data URI is unsupported")
                    if len(encoded) > guards.MAX_RESOURCE_BYTES * 4 // 3 + 4:
                        raise ValueError("Document image exceeds the 64 MiB safety limit")
                    raw = base64.b64decode(encoded, validate=True)
                    mime = header[5:].split(";", 1)[0]
                else:
                    if parsed.scheme and parsed.scheme != "file":
                        raise ValueError(f"Unsupported image resource scheme: {parsed.scheme}")
                    relative = Path(unquote(parsed.path))
                    candidates = (
                        [relative]
                        if relative.is_absolute()
                        else [stage / relative, source.parent / relative]
                    )
                    resource = guards.local_resource(candidates, [stage, source.parent])
                    mime = run(["file", "-b", "--mime-type", resource], timeout=30).strip()
                    raw = guards.bounded_read(resource, guards.MAX_RESOURCE_BYTES)
                if not mime.startswith("image/"):
                    raise ValueError(f"Document image reference is not an image: {link}")
                if target in ("md", "html", "tex"):
                    import hashlib

                    media.mkdir(exist_ok=True)
                    ext = {
                        "image/jpeg": "jpg",
                        "image/svg+xml": "svg",
                        "image/vnd.microsoft.icon": "ico",
                    }.get(mime, mime.split("/")[-1])
                    name = hashlib.sha256(raw).hexdigest()[:16] + "." + ext
                    (media / name).write_bytes(raw)
                    node["c"][2][0] = "media/" + name
                else:
                    node["c"][2][0] = f"data:{mime};base64," + base64.b64encode(raw).decode("ascii")
            for value in node.values():
                images(value)
        elif isinstance(node, list):
            for value in node:
                images(value)

    if target != "txt":
        images(ast)
    ast_path = stage / ".uc-document.json"
    ast_path.write_text(json.dumps(ast))
    if target == "txt":
        execute(
            [
                "pandoc",
                str(ast_path),
                "--sandbox",
                "--fail-if-warnings",
                "-f",
                "json",
                "-t",
                "plain",
                "--wrap=none",
                "-o",
                str(dest),
            ]
        )
        if not pdf_tools.read_text(dest).strip():
            raise ValueError(pdf_tools.NO_TEXT)
        notes = [pdf_tools.PLAIN]
    elif target in ("mobi", "azw3"):
        intermediate = stage / ".uc-output.epub"
        execute(
            [
                "pandoc",
                str(ast_path),
                "--sandbox",
                "--fail-if-warnings",
                "-f",
                "json",
                "-t",
                "epub",
                "-o",
                str(intermediate),
            ]
        )
        execute(["ebook-convert", str(intermediate), str(dest)])
        with dest.open("rb") as stream:
            stream.seek(60)
            if stream.read(8) != b"BOOKMOBI":
                raise ValueError("Ebook output is not a real MOBI/AZW3 container")
    else:
        args = [
            "pandoc",
            str(ast_path),
            "--sandbox",
            "--fail-if-warnings",
            "-f",
            "json",
            "-t",
            PANDOC[target],
            "--standalone",
            "-o",
            str(dest),
        ]
        if target == "html":
            args += ["--metadata", "pagetitle=" + source.stem]
        execute(args)
        # Ask the reader to parse the result, catching malformed or wrongly named containers.
        execute(
            [
                "pandoc",
                str(dest),
                "--sandbox",
                "-f",
                PANDOC[target],
                "-t",
                "plain",
                "-o",
                os.devnull,
            ]
        )
    for path in (
        stage / ".uc-input.epub",
        stage / ".uc-output.epub",
        stage / ".uc-text.html",
        ast_path,
    ):
        path.unlink(missing_ok=True)
    if (stage / "_embedded").exists():
        shutil.rmtree(stage / "_embedded")
    return notes


@functools.cache
def _exclusive_rename():
    """Resolve Darwin's no-replace rename lazily for volumes without hard links."""
    import ctypes

    rename = getattr(ctypes.CDLL(None, use_errno=True), "renamex_np", None)
    if rename is None:
        return None
    rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
    rename.restype = ctypes.c_int
    return rename


def _copy_exclusive(source, final):
    """Last resort on volumes supporting neither hard links nor exclusive rename."""
    with source.open("rb") as stream, final.open("xb") as output:
        try:
            while chunk := stream.read(1024 * 1024):
                if CANCEL.is_set():
                    raise InterruptedError("Conversion cancelled")
                output.write(chunk)
            output.flush()
        except BaseException:
            # A sync client may already have replaced the incomplete file.
            # Keep the handle open so its inode cannot be reused during the check.
            try:
                if os.path.samestat(os.fstat(output.fileno()), final.lstat()):
                    final.unlink()
            except OSError:
                pass
            raise
        if not os.path.samestat(os.fstat(output.fileno()), final.lstat()):
            raise OSError("Output changed during publication. Check the destination folder.")


def _publish_staged(source, final, *, single):
    # The stage is a child of the destination, so even a directory of companion
    # files can appear in one operation. Never recursively delete a public name.
    import ctypes

    rename = _exclusive_rename()
    if CANCEL.is_set():
        raise InterruptedError("Conversion cancelled")
    # RENAME_EXCL from the macOS SDK's sys/stdio.h.
    if rename is not None and rename(os.fsencode(source), os.fsencode(final), 0x00000004) == 0:
        return
    code = ctypes.get_errno() if rename is not None else errno.ENOSYS
    if code in (errno.ENOTSUP, errno.EOPNOTSUPP, errno.ENOSYS, errno.EINVAL, errno.EXDEV):
        if single:
            return _copy_exclusive(source, final)
        raise OSError(
            code,
            "This volume cannot safely save companion files here. Choose a destination folder.",
        )
    raise OSError(code, os.strerror(code), final)


def publish_here(stage, parent, label, target):
    """Publish beside sources with exclusive names; bundle only linked/multipart outputs."""
    entries = list(stage.iterdir())
    if not entries or any(p.is_symlink() for p in stage.rglob("*")):
        raise ValueError("Output is empty or contains unexpected symbolic links")
    single = len(entries) == 1 and entries[0].is_file() and not entries[0].is_symlink()
    for number in range(1, 10001):
        if CANCEL.is_set():
            raise InterruptedError("Conversion cancelled")
        suffix = "" if number == 1 else f" ({number})"
        name = (
            f"{entries[0].stem}{suffix}{entries[0].suffix}"
            if single
            else f"{label}-{target}{suffix}"
        )
        final = parent / name
        try:
            if single:
                # Atomic, exclusive publication on APFS and other hard-link filesystems.
                # EEXIST includes directories and dangling symlinks: none are overwritten.
                try:
                    os.link(entries[0], final, follow_symlinks=False)
                except OSError as exc:
                    if exc.errno not in (
                        errno.EPERM,
                        errno.ENOTSUP,
                        errno.EOPNOTSUPP,
                        errno.EXDEV,
                        errno.ENOSYS,
                    ):
                        raise
                    _publish_staged(entries[0], final, single=True)
            else:
                _publish_staged(stage, final, single=False)
            return final
        except FileExistsError:
            continue
    raise ValueError("Too many existing output names; choose another destination")


def convert_one(
    info,
    target,
    batch,
    index,
    source_crs=None,
    skip_same=False,
    here=False,
    quality=None,
    progress=False,
    omit_report=False,
    reviewed=False,
    video_settings=None,
):
    source = Path(info["path"])
    label = guards.output_name(source.stem)
    final = batch / f"{index + 1:03d}-{label}-{target}"
    result = {
        **info,
        "target": target,
        "success": False,
        "output": None,
        "notes": [],
        "commands": [],
    }
    if info["error"]:
        return result
    if target not in info["targets"]:
        result["error"] = f"Cannot convert {info['category']} to {target.upper()}"
        return result
    equivalent = {"jpeg": "jpg", "yml": "yaml", "mpeg": "mpg"}
    try:
        if CANCEL.is_set():
            raise InterruptedError("Conversion cancelled")
        compression.validate_quality(quality)
        if video_settings and target not in compression.ADVANCED_CONTAINERS:
            raise ValueError(compression.VIDEO_TARGET_ERROR)
        if quality is not None:
            result["quality"] = quality
            result["quality_applied"] = False
        if not _matches_source(source, info.get("fingerprint"), reviewed=reviewed):
            raise ValueError(_REVIEW_CHANGED)
        if reviewed:
            _check_companions(source, info)
        if skip_same and equivalent.get(info["format"], info["format"]) == equivalent.get(
            target, target
        ):
            result.update(
                success=True,
                skipped=True,
                error=None,
                notes=["Already in the selected format; source retained without re-encoding."],
            )
            return result
        with tempfile.TemporaryDirectory(prefix=".working-", dir=batch) as tmp:
            stage = Path(tmp)
            extension = "m4a" if target == "alac" else target
            dest = stage / f"{label}.{extension}"
            progress_duration = info.get("duration")
            muted = video_settings is not None and video_settings.muted
            if muted:
                progress_duration = info.get("video_duration") or progress_duration
            if target in FORMATS["audio"]:
                progress_duration = info.get("audio_duration") or progress_duration

            def execute(args, *, timeout=21600, strict=False):
                if progress and args[0] == "ffmpeg" and progress_duration:
                    return run(
                        [
                            args[0],
                            "-progress",
                            "pipe:1",
                            "-nostats",
                            "-stats_period",
                            "1",
                            *args[1:],
                        ],
                        cwd=stage,
                        log=result["commands"],
                        progress=lambda seconds: emit(
                            {
                                "event": "encoding",
                                "fraction": min(0.99, seconds / progress_duration),
                            }
                        ),
                    )
                return run(args, cwd=stage, log=result["commands"], timeout=timeout, strict=strict)

            cat = info["category"]
            if cat == "config":
                structured.convert(source, info["format"], dest, target)
                result["notes"] = [
                    "Configuration values and types were verified by a round trip. Comments, whitespace and key presentation are not retained."
                ]
            elif cat == "geo":
                import geospatial

                result["notes"] = geospatial.convert(
                    source, info["format"], dest, target, stage, execute, source_crs
                )
                if info["format"] in ("gml", "wkt"):
                    shutil.rmtree(stage / ".uc-input")
            elif cat == "image":
                result["notes"] = image_convert(
                    source, info["format"], dest, target, stage, execute, quality
                )
            elif cat in ("audio", "video"):
                result["notes"], encoded = media_convert(
                    source,
                    dest,
                    target,
                    stage,
                    execute,
                    quality,
                    info=info,
                    video_settings=video_settings,
                )
                if video_settings:
                    result["video_settings"] = asdict(video_settings)
                if target in FORMATS["video"] and target != "gif":
                    if (
                        not muted
                        and info.get("channels")
                        and not any(s.get("codec_type") == "audio" for s in encoded["streams"])
                    ):
                        raise ValueError("The video lost its audio track. No output was saved.")
                    expected = info.get("video_duration")
                    actual = primary_video_seconds(encoded) or compression.media_metadata(
                        encoded
                    ).get("duration")
                    if expected and actual and expected > 2 and actual < expected * 0.5:
                        raise ValueError(
                            "The encoded video is less than half its original length. Check the source timestamps. No output was saved."
                        )
            elif cat == "pdf":
                result["notes"] = pdf_tools.export(source, dest, target, info["pages"], execute)
            elif cat == "document":
                result["notes"] = document_convert(
                    source, info["format"], dest, target, stage, execute
                )
            if quality is not None:
                result["quality_applied"] = compression.supported(cat, target)
                result["notes"].append(compression.note(cat, target, quality, muted=muted))
            outputs = [
                p for p in stage.rglob("*") if p.is_file() and p.suffix.lower() == f".{extension}"
            ]
            if not outputs or not all(p.stat().st_size for p in outputs):
                raise ValueError("Conversion produced no readable output")
            if not _matches_source(source, info["fingerprint"], reviewed=reviewed):
                raise ValueError("Source changed during conversion. Select the file again.")
            if reviewed:
                _check_companions(source, info)
            if CANCEL.is_set():
                raise InterruptedError("Conversion cancelled")
            if here or omit_report:
                # Keep optional layer diagnostics out of report-free exports.
                layers = stage / "layers.json"
                if cat == "geo" and layers.is_file():
                    result["layers"] = json.loads(guards.bounded_read(layers, 1024 * 1024))
                    layers.unlink()
            if here:
                final = publish_here(stage, batch, label, target)
            else:
                # Destination batches retain their per-job bundles and resource references.
                stage.rename(final)
            result.update(success=True, output=str(final), error=None)
    except Exception as exc:
        result["error"] = str(exc)
    return result


def cancel(signum=None, frame=None):
    # Signal handlers must not take LOCK: the interrupted thread may own it.
    # Each engine monitor observes this flag and escalates TERM to KILL.
    CANCEL.set()


def emit(data):
    with EVENT_LOCK:
        print(json.dumps(data, ensure_ascii=False), flush=True)


def save_report(path, report):
    # Exclusive creation preserves any existing report. Clean up a partial
    # write on failure without touching a file we didn't create.
    with path.open("x", encoding="utf-8") as stream:
        try:
            os.fchmod(stream.fileno(), 0o600)
            json.dump(report, stream, indent=2, ensure_ascii=False)
            stream.write("\n")
            stream.flush()
        except OSError:
            path.unlink(missing_ok=True)
            raise


def main():
    CANCEL.clear()
    signal.signal(signal.SIGTERM, cancel)
    signal.signal(signal.SIGINT, cancel)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="*")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--inspect", action="store_true")
    mode.add_argument("--estimate-video-size", action="store_true")
    mode.add_argument("--estimate-image-size", action="store_true")
    parser.add_argument(
        "--source-fingerprint",
        metavar="DEV:INO:SIZE:MTIME_NS",
        help="Require a match with the previously inspected file before estimating size",
    )
    parser.add_argument(
        "--progress", action="store_true", help="Report encoding progress for a single file"
    )
    parser.add_argument("--to", choices=[fmt for group in FORMATS.values() for fmt in group])
    parser.add_argument("--plan", type=Path, help="JSON mapping category names to output formats")
    parser.add_argument("--review", type=Path, help="Bind conversion to a reviewed file list")
    parser.add_argument(
        "--compact-progress",
        action="store_true",
        help="Send reviewed results in file events without repeating them in the final summary",
    )
    parser.add_argument("--output", type=Path)
    parser.add_argument(
        "--here", action="store_true", help="Save converted files directly beside their sources"
    )
    parser.add_argument("--no-report", action="store_true", help="Return results in memory only")
    parser.add_argument(
        "--reports-dir",
        type=Path,
        help="Convert Here report storage; defaults to app support/Reports",
    )
    parser.add_argument(
        "--skip-same", action="store_true", help="Skip files already in their selected format"
    )
    parser.add_argument(
        "--source-crs", help="Assign CRS only when it is known to be correct, e.g. EPSG:4326"
    )
    parser.add_argument("--jobs", type=int, choices=range(1, 5), default=2)

    def quality_argument(raw):
        try:
            return compression.validate_quality(int(raw))
        except ValueError as exc:
            raise argparse.ArgumentTypeError(str(exc)) from exc

    parser.add_argument(
        "--quality",
        type=quality_argument,
        help="Optional lossy quality, 1 (smaller) to 100 (higher quality); omitted uses the standard profile",
    )
    for category in ("image", "audio", "video"):
        parser.add_argument(
            f"--quality-{category}",
            type=quality_argument,
            help=f"Override --quality for {category} source files",
        )
    video_group = parser.add_argument_group("Video settings for MP4, MOV, MKV and M4V")
    video_help = {
        "codec": "Video encoder (default H.264)",
        "size": "Maximum resolution, e.g. 720 for 1280x720. Adapts to portrait without upscaling.",
        "speed": "Encoder preset (default fast). Slower presets spend more time on compression.",
        "fps": "Frame rate ceiling. Slower sources keep their frame rate.",
        "audio": "Convert the first audio track to AAC if present (default), or remove all sound.",
    }
    for key, choices in compression.VIDEO_CHOICES.items():
        video_group.add_argument(f"--video-{key}", choices=choices, help=video_help[key])
    args = parser.parse_args()
    overrides = {
        key: value
        for key in compression.VIDEO_CHOICES
        if (value := getattr(args, f"video_{key}")) is not None
    }
    video_settings = compression.VideoSettings(**overrides) if overrides else None
    if video_settings and (
        args.inspect
        or args.estimate_image_size
        or (args.to and args.to not in compression.ADVANCED_CONTAINERS)
    ):
        parser.error(compression.VIDEO_TARGET_ERROR)
    if not args.files:
        parser.error("Select at least one file")
    if len(args.files) > guards.MAX_FILES:
        parser.error("Select at most 1000 files per batch")
    if args.here and args.output:
        parser.error("Choose either --here or --output")
    estimating = args.estimate_video_size or args.estimate_image_size
    if estimating and (len(args.files) != 1 or not args.to):
        parser.error("Size estimation needs one file and --to FORMAT")
    if args.source_fingerprint is not None and not estimating:
        parser.error("--source-fingerprint requires a size estimate")
    if args.review and (estimating or args.inspect):
        parser.error("--review requires a conversion")
    if args.compact_progress and not args.review:
        parser.error("--compact-progress requires --review")
    # The reviewed list already contains paths resolved by --inspect. Do not
    # follow newly introduced links before checking against that list.
    files = list(
        dict.fromkeys(
            args.files if args.review else (str(Path(p).expanduser().resolve()) for p in args.files)
        )
    )
    # Finder selections often include all Shapefile components: don't convert those separately.
    shp_stems = {
        (str(Path(p).parent), Path(p).stem.lower())
        for p in files
        if Path(p).suffix.lower() == ".shp"
    }
    files = [
        p
        for p in files
        if not (
            Path(p).suffix.lower() in _SHP_SIDECARS
            and (str(Path(p).parent), Path(p).stem.lower()) in shp_stems
        )
    ]
    if estimating:
        try:
            info = inspect(files[0], expected_fingerprint=args.source_fingerprint)
            if args.source_fingerprint is not None and "fingerprint" not in info:
                raise ValueError(_ESTIMATE_CHANGED)
            if args.estimate_image_size:
                emit(estimate_image(info, args.to, args.quality))
                return 0
            emit(
                estimate_video(
                    info,
                    args.to,
                    args.quality,
                    video_settings=video_settings,
                    progress=(
                        lambda index, total: emit(
                            {"event": "estimating", "sample": index + 1, "total": total}
                        )
                    )
                    if args.progress
                    else None,
                )
            )
            return 0
        except (ValueError, RuntimeError, OSError, TimeoutError, InterruptedError) as exc:
            emit({"error": str(exc)})
            return 130 if CANCEL.is_set() else 1
    review = _read_review(args.review, files) if args.review else None
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        if review:
            infos = list(pool.map(_inspect_reviewed, review.values()))
        else:
            infos = list(pool.map(inspect, files))
    if args.inspect:
        emit({"files": infos, "formats": FORMATS})
        return 130 if CANCEL.is_set() else 0
    if not args.to and not args.plan:
        parser.error("Use --to FORMAT or --plan PLAN.json")
    if args.plan:
        try:
            plan = json.loads(guards.bounded_read(args.plan, 64 * 1024))
            if not isinstance(plan, dict) or any(
                k not in PLAN_TARGETS or not isinstance(v, str) or v not in PLAN_TARGETS[k]
                for k, v in plan.items()
            ):
                raise ValueError("Plan must map known categories to supported format names")
        except (OSError, ValueError) as exc:
            parser.error(str(exc))
    else:
        plan = {}
    if video_settings and (args.to or plan.get("video")) not in compression.ADVANCED_CONTAINERS:
        parser.error(compression.VIDEO_TARGET_ERROR)
    destination = (args.output or Path(files[0]).parent).expanduser().absolute()
    stamp = datetime.datetime.now().strftime("%Y-%m-%d %H-%M-%S")
    batches = {}
    report_paths = {}
    created = []
    parents = list(
        dict.fromkeys(Path(info["path"]).parent if args.here else destination for info in infos)
    )
    if not review and args.here and any(not p.is_dir() for p in parents):
        raise ValueError("A source folder is unavailable; choose a destination folder instead")
    # A failed review should still produce file events, without creating a
    # destination or report alongside a file that was moved or replaced.
    if review and not args.here and all(info["error"] for info in infos):
        parents = []
    if parents and not args.here and _redirected_review_folder(destination, review):
        raise ValueError("A source folder is unavailable; choose a destination folder instead")
    unavailable_reports = 0
    try:
        report_folder = None
        if args.here and not args.no_report:
            report_root = (
                (
                    args.reports_dir
                    or Path.home() / "Library/Application Support/UltraConvert/Reports"
                )
                .expanduser()
                .absolute()
            )
            if _redirected_review_folder(report_root, review):
                unavailable_reports = len(parents)
            else:
                report_root.mkdir(mode=0o700, parents=True, exist_ok=True)
                report_folder = report_root / f"Converted {stamp} {uuid.uuid4().hex[:8]}"
                report_folder.mkdir(mode=0o700, exist_ok=False)
                created.append(report_folder)
        for parent in parents:
            if args.here:
                batches[parent] = parent
                if report_folder is None:
                    continue
                name = (
                    "conversion-report.json"
                    if len(parents) == 1
                    else f"conversion-report-{len(report_paths) + 1:03d}.json"
                )
                report_paths[parent] = report_folder / name
            else:
                parent.mkdir(parents=True, exist_ok=True)
                batch = parent / f"Converted {stamp} {uuid.uuid4().hex[:8]}"
                batch.mkdir(mode=0o700, exist_ok=False)
                created.append(batch)
                batches[parent] = batch
                if not args.no_report:
                    report_paths[parent] = batch / "conversion-report.json"
    except OSError:
        for batch in created:
            batch.rmdir()
        raise
    first_batch = next(iter(batches.values()), "")
    emit(
        {
            "event": "start",
            "total": len(infos),
            "output": str(first_batch),
            "outputs": list(map(str, batches.values())),
        }
    )
    # Initialise PROJ/SQLite on the main thread, before other workers can fork
    # media encoders. macOS may otherwise deadlock during first database use.
    if any(info["category"] == "geo" for info in infos):
        try:
            import geospatial

            geospatial.osr.SpatialReference().ImportFromEPSG(4326)
        except ImportError, RuntimeError, OSError:
            # A missing GIS engine must not prevent unrelated jobs from running.
            # The per-file conversion below reports its own diagnostic.
            pass
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = {
            pool.submit(
                convert_one,
                info,
                args.to or plan.get(info["category"], ""),
                batches.get(Path(info["path"]).parent if args.here else destination, destination),
                i,
                args.source_crs,
                args.skip_same,
                args.here,
                getattr(args, "quality_" + info["category"], None) or args.quality,
                args.progress and len(infos) == 1,
                args.no_report,
                bool(review),
                video_settings if info["category"] == "video" else None,
            ): i
            for i, info in enumerate(infos)
        }
        for future in concurrent.futures.as_completed(futures):
            result = future.result()
            # Command logs contain private paths and are not part of the
            # progress protocol or saved reports. Release them immediately.
            result.pop("commands", None)
            result.pop("targets", None)
            result.pop("companions", None)
            results.append(result)
            event_result = result
            if args.compact_progress and result.get("error"):
                event_result = {**result, "error": _diagnostic(result["error"])}
            emit(
                {
                    "event": "file",
                    "completed": len(results),
                    "total": len(infos),
                    "result": event_result,
                }
            )
    report = {
        "date": datetime.datetime.now().astimezone().isoformat(),
        "output": str(first_batch),
        "outputs": list(map(str, batches.values())),
        "reports": [],
        "report_failures": unavailable_reports,
        "result_files": [r["output"] for r in results if r["output"]],
        "placement": "here" if args.here else "destination",
        "success": sum(r["success"] and not r.get("skipped") for r in results),
        "skipped": sum(bool(r.get("skipped")) for r in results),
        "failed": sum(not r["success"] for r in results),
        "cancelled": CANCEL.is_set(),
        "results": sorted(results, key=lambda r: r["path"]),
    }
    # Each folder's report refers only to that folder, even when names repeat.
    grouped = {parent: [] for parent in report_paths}
    if grouped:
        for result in report["results"]:
            grouped[Path(result["path"]).parent if args.here else destination].append(result)
    for parent, path in report_paths.items():
        subset = grouped[parent]
        batch = str(batches[parent])
        saved = {
            "date": report["date"],
            "placement": report["placement"],
            "output": batch,
            "outputs": [batch],
            "reports": [str(path)],
            "result_files": [r["output"] for r in subset if r["output"]],
            "success": sum(r["success"] and not r.get("skipped") for r in subset),
            "skipped": sum(bool(r.get("skipped")) for r in subset),
            "failed": sum(not r["success"] for r in subset),
            "cancelled": report["cancelled"],
            "results": subset,
        }
        try:
            save_report(path, saved)
        except OSError:
            # Exports are already committed. A reporting failure must never
            # prompt automatic retries of successful files.
            report["report_failures"] += 1
        else:
            report["reports"].append(str(path))
    if args.compact_progress:
        del report["results"]
    emit({"event": "complete", **report})
    return 130 if CANCEL.is_set() else 1 if report["failed"] else 0


if __name__ == "__main__":
    try:
        os.umask(0o077)
        sys.exit(main())
    except (OSError, ValueError) as exc:
        print(f"UltraConvert: {exc}", file=sys.stderr)
        sys.exit(2)
