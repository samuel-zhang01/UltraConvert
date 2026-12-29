"""Local PDF tools. Poppler reads PDFs. Only trusted templates or image pixels go to writers."""

import html
import math
import re
import tempfile
import unicodedata
from collections import Counter
from pathlib import Path

import guards

TARGETS = ["png", "jpg", "jpeg", "txt"]
MAX_BYTES = 256 * 1024 * 1024
MAX_PAGES = 256
MAX_TEXT = 1024 * 1024
DPI = 144
INVALID = "This PDF is damaged or incomplete. Export a fresh copy."
ENCRYPTED = "This PDF is encrypted. Choose an unprotected copy."
LIMIT = "This PDF exceeds the page or file size limit."
LARGE = "These pages are too large to export as images."
NO_TEXT = "No selectable text was found. Try PNG or JPEG for scanned pages."
ENCODING = "Choose a UTF-8 text file."
LONG = "This text is too long for PDF export."
LOSS = "The PDF could not preserve all the text."
VERIFY = "The PDF output could not be verified."
MISSING = "Install Poppler to convert PDFs."
PLAIN = "Text only. Layout, images and links may change."


def _poppler(execute, args, timeout):
    try:
        # Poppler sometimes reports stream errors on stderr while returning success.
        return execute(args, timeout=timeout, strict=True)
    except FileNotFoundError as exc:
        raise ValueError(MISSING) from exc
    except RuntimeError as exc:
        if "incorrect password" in str(exc).lower():
            raise ValueError(ENCRYPTED) from exc
        raise ValueError(INVALID) from exc


def _check_pixels(dimensions):
    total = 0
    for w, h in dimensions:
        total += w * h
        if min(w, h) < 1 or max(w, h) > 16384 or w * h > 36_000_000 or total > 256_000_000:
            raise ValueError(LARGE)


def pages(source, execute):
    """Parse every page, rejecting duplicated or spoofed fields in PDF metadata."""
    size = source.stat().st_size
    if size > MAX_BYTES:
        raise ValueError(LIMIT)
    with source.open("rb") as stream:
        if stream.read(5) != b"%PDF-":
            raise ValueError(INVALID)
        stream.seek(max(0, size - 4096))
        # Poppler may silently recover a missing cross-reference table. Reject
        # ambiguous trailers before opening the document in any export engine.
        trailer = stream.read(4096).rpartition(b"startxref")
        match = re.fullmatch(rb"\s+([0-9]{1,12})\s+%%EOF\s*", trailer[2])
        if not trailer[1] or not match or not 0 < int(match[1]) < size:
            raise ValueError(INVALID)
        stream.seek(int(match[1]))
        if not re.match(rb"\s*(?:xref\b|[0-9]+\s+[0-9]+\s+obj\b)", stream.read(64)):
            raise ValueError(INVALID)
    info = _poppler(execute, ["pdfinfo", "-f", "1", "-l", str(MAX_PAGES), source], 20)
    if re.findall(r"^Encrypted:[ \t]*(.*)$", info, re.M) != ["no"]:
        raise ValueError(ENCRYPTED)
    counts = re.findall(r"^Pages:[ \t]*([0-9]{1,10})$", info, re.M)
    if len(counts) != 1:
        raise ValueError(INVALID)
    count = int(counts[0])
    if not 1 <= count <= MAX_PAGES:
        raise ValueError(LIMIT)
    sizes = re.findall(r"^Page +([0-9]+) size: +([0-9.]+) x ([0-9.]+) pts(?: .*|)$", info, re.M)
    rotations = re.findall(r"^Page +([0-9]+) rot: +([0-9]+)$", info, re.M)
    indices = [str(i + 1) for i in range(count)]
    if [i for i, *_ in sizes] != indices or [i for i, _ in rotations] != indices:
        raise ValueError(INVALID)
    dims = []
    for (_, w, h), (_, angle) in zip(sizes, rotations, strict=True):
        if angle not in ("0", "90", "180", "270"):
            raise ValueError(INVALID)
        width, height = (float(p) * DPI / 72 for p in (w, h))
        if not all(math.isfinite(p) and p > 0 for p in (width, height)):
            raise ValueError(INVALID)
        pair = (math.ceil(width), math.ceil(height))
        dims.append(pair[::-1] if angle in ("90", "270") else pair)
    return dims


def _text(source, count, execute):
    text = _poppler(execute, ["pdftotext", "-layout", "-enc", "UTF-8", source, "-"], 90)
    parts = text.split("\f")
    if len(parts) != count + 1 or parts[-1] or "\ufffd" in text or "\x00" in text:
        raise ValueError(INVALID)
    return parts[:-1]


def export(source, dest, target, count, execute):
    dims = pages(source, execute)
    if len(dims) != count:
        raise ValueError(INVALID)
    if target == "txt":
        parts = _text(source, count, execute)
        if not any(part.strip() for part in parts):
            raise ValueError(NO_TEXT)
        notes = [PLAIN]
        if not all(part.strip() for part in parts):
            notes.append(
                "Some pages have no selectable text. Export images to keep their appearance."
            )
        dest.write_text("\f".join(parts), encoding="utf-8")
        return notes

    _check_pixels(dims)
    jpeg = target in ("jpg", "jpeg")
    suffix = "jpg" if jpeg else "png"
    options = ["-jpeg", "-jpegopt", "quality=92"] if jpeg else ["-png"]
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        rendered = Path(tmp)
        _poppler(
            execute,
            ["pdftocairo", "-r", str(DPI), "-cropbox", *options, source, rendered / "page"],
            180,
        )
        paths = sorted(rendered.iterdir())
        if len(paths) != count:
            raise ValueError(VERIFY)
        for i, path in enumerate(paths, 1):
            if (
                path.name != f"page-{i:0{len(str(count))}d}.{suffix}"
                or path.is_symlink()
                or not path.is_file()
                or not path.stat().st_size
            ):
                raise ValueError(VERIFY)
        # Decode all outputs in a single process, with user-independent names.
        relative = [p.relative_to(dest.parent) for p in paths]
        result = execute(
            ["magick", "identify", "+ping", "-format", "%m %w %h\n", *relative],
            timeout=120,
            strict=True,
        )
        lines = result.splitlines()
        if len(lines) != count:
            raise ValueError(VERIFY)
        for line, (width, height) in zip(lines, dims, strict=True):
            fmt, w, h = line.split()
            # pdfinfo rounds points. Allow at most one pixel of rounding.
            if (
                fmt != ("JPEG" if jpeg else "PNG")
                or abs(int(w) - width) > 1
                or abs(int(h) - height) > 1
            ):
                raise ValueError(VERIFY)
        for i, path in enumerate(paths, 1):
            output = dest if count == 1 else dest.with_name(f"{dest.stem}-{i:03d}.{target}")
            path.rename(output)
    return ["Each PDF page is exported as a separate image at 144 dpi."]


def image_to_pdf(actual, dest, execute):
    actual = "./" + actual.name
    metadata = execute(["magick", "identify", "-ping", "-format", "%w %h\n", actual], timeout=30)
    frames = [tuple(map(int, line.split())) for line in metadata.splitlines()]
    if not 1 <= len(frames) <= MAX_PAGES:
        raise ValueError(LIMIT)
    _check_pixels(frames)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        pdf = Path(tmp) / "image.pdf"
        execute(
            [
                "magick",
                actual,
                "-auto-orient",
                "+repage",
                "-colorspace",
                "sRGB",
                "-background",
                "white",
                "-alpha",
                "remove",
                "-alpha",
                "off",
                "-strip",
                "-compress",
                "Zip",
                "-units",
                "PixelsPerInch",
                "-density",
                str(DPI),
                pdf.relative_to(dest.parent),
            ],
            timeout=120,
        )
        dims = pages(pdf, execute)
        if [sorted(p) for p in dims] != [sorted(p) for p in frames]:
            raise ValueError(VERIFY)
        pdf.rename(dest)


def read_text(path):
    try:
        text = guards.bounded_read(path).decode("utf-8-sig")
    except UnicodeDecodeError as exc:
        raise ValueError(ENCODING) from exc
    if "\x00" in text:
        raise ValueError(ENCODING)
    return text


def text_template(text, path, *, preformatted=True):
    # Escape every character that could introduce markup, links or external resources.
    escaped = html.escape(text, quote=False)
    if preformatted:
        body = "<pre>\n" + escaped + "</pre>"
    else:
        normalized = escaped.replace("\r\n", "\n").replace("\r", "\n")
        body = "<p>" + normalized.replace("\n", "<br>") + "</p>"
    path.write_text(
        '<!DOCTYPE html><html><head><meta charset="utf-8"><title>Document</title>'
        "<style>pre { white-space: pre-wrap; overflow-wrap: anywhere; }</style>"
        "</head><body>" + body + "</body></html>",
        encoding="utf-8",
    )


def _glyphs(text):
    return Counter(
        ch
        for ch in unicodedata.normalize("NFKC", text)
        if not ch.isspace() and unicodedata.category(ch) != "Cf"
    )


def text_to_pdf(source, dest, execute):
    if source.stat().st_size > MAX_TEXT:
        raise ValueError(LONG)
    text = read_text(source)
    if len(text) > 250_000 or len(text.splitlines()) > 8_000:
        raise ValueError(LONG)
    if not text.strip():
        raise ValueError(LOSS)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        template = Path(tmp) / "text.html"
        text_template(text, template)
        pdf = Path(tmp) / "text.pdf"
        execute(
            [
                "ebook-convert",
                template,
                pdf,
                "--paper-size",
                "a4",
                "--pdf-default-font-size",
                "12",
                "--disable-font-rescaling",
            ],
            timeout=120,
        )
        count = len(pages(pdf, execute))
        if _glyphs(text) != _glyphs("".join(_text(pdf, count, execute))):
            raise ValueError(LOSS)
        pdf.rename(dest)
