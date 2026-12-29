"""Real-engine regression, publication and boundary tests for PDF and plain text."""

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from pdf_fixtures import write_pdf

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
import convert
import pdf_tools


class PDFTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="pdf-test-")
        self.addCleanup(self.temp.cleanup)
        self.work = Path(self.temp.name).resolve()
        self.out = self.work / "exports [1] & 2"
        self.out.mkdir()

    def tearDown(self):
        self.assertFalse(list(self.out.glob(".working-*")))

    def export(self, source, target, *, error=None):
        original = source.read_bytes()
        info = convert.inspect(source)
        result = convert.convert_one(info, target, self.out, 0, here=True)
        self.assertEqual(source.read_bytes(), original)
        if error:
            self.assertFalse(result["success"])
            self.assertEqual(result["error"], error)
            self.assertEqual(list(self.out.iterdir()), [])
            return None
        self.assertTrue(result["success"], result["error"])
        return Path(result["output"])

    def test_pdf_header_beats_a_misleading_suffix(self):
        source = write_pdf(self.work / "wrong.png")
        info = convert.inspect(source)
        self.assertEqual((info["category"], info["format"], info["pages"]), ("pdf", "pdf", 1))
        self.assertEqual(info["targets"], ["png", "jpg", "jpeg", "txt"])
        self.assertNotIn("pdf", info["targets"])

    def test_convert_here_collision_preserved_without_an_extra_folder(self):
        source = write_pdf(self.work / "report.pdf")
        old = self.out / "report.jpg"
        old.write_bytes(b"unchanged")
        jpg = self.export(source, "jpg")
        self.assertEqual(jpg.name, "report (2).jpg")
        self.assertEqual(old.read_bytes(), b"unchanged")
        self.assertEqual(convert.inspect(jpg)["format"], "jpg")

    def test_pages_preserve_order_crop_and_rotation_with_a_jpeg_suffix(self):
        source = write_pdf(
            self.work / "Book.pdf",
            ["North", "South"],
            boxes=["/Rotate 90", "/CropBox [0 0 100 50]"],
        )
        outputs = sorted(self.export(source, "jpeg").iterdir())
        self.assertEqual([p.name for p in outputs], ["Book-001.jpeg", "Book-002.jpeg"])
        metadata = [convert.inspect(path) for path in outputs]
        self.assertEqual([(i["width"], i["height"]) for i in metadata], [(350, 600), (200, 100)])

    def test_ten_pages_have_stable_names(self):
        source = write_pdf(self.work / "A.pdf", ["Example"] * 10)
        self.assertEqual(
            sorted(p.name for p in self.export(source, "png").iterdir()),
            [f"A-{page:03d}.png" for page in range(1, 11)],
        )

    def test_text_keeps_page_breaks_and_warns_on_missing_pages(self):
        source = write_pdf(self.work / "text.pdf", ["One", "", "Three"])
        result = convert.convert_one(convert.inspect(source), "txt", self.out, 0, here=True)
        self.assertTrue(result["success"], result["error"])
        self.assertTrue(any("Some pages" in note for note in result["notes"]))
        text = Path(result["output"]).read_text()
        self.assertEqual([s.strip() for s in text.split("\f")], ["One", "", "Three"])

    def test_scan_does_not_create_empty_text_file(self):
        self.export(write_pdf(self.work / "scan.pdf", [""]), "txt", error=pdf_tools.NO_TEXT)

    def test_corrupt_encrypted_and_truncated_documents_refused(self):
        source = self.work / "broken.pdf"
        for content in (b"bad", b"%PDF-1.7\ntruncated", b"%PDF-1.4\nfoo\n%%EOF"):
            with self.subTest(content=content):
                source.write_bytes(content)
                self.assertEqual(convert.inspect(source)["error"], pdf_tools.INVALID)
        write_pdf(source, encrypted=True)
        self.assertEqual(convert.inspect(source)["error"], pdf_tools.ENCRYPTED)

    def test_repair_warnings_spoofed_headers_and_missing_poppler_refused(self):
        source = write_pdf(self.work / "a.pdf")
        source.write_bytes(source.read_bytes().replace(b"startxref", b"starTxxxx"))
        self.assertEqual(convert.inspect(source)["error"], pdf_tools.INVALID)
        write_pdf(source)
        real = convert.run(["pdfinfo", "-f", "1", "-l", "256", source])
        with patch.object(convert, "run", return_value="Title: foo\nPages: 1\n" + real):
            self.assertEqual(convert.inspect(source)["error"], pdf_tools.INVALID)
        with patch.object(convert, "run", side_effect=FileNotFoundError):
            self.assertEqual(convert.inspect(source)["error"], pdf_tools.MISSING)
        with patch.object(convert, "run", return_value=real.replace("no\nPage", "yes\nPage")):
            self.assertEqual(convert.inspect(source)["error"], pdf_tools.ENCRYPTED)

    def test_too_many_pages_and_oversized_files_stop_before_rendering(self):
        source = write_pdf(self.work / "a.pdf", ["Text"] * (pdf_tools.MAX_PAGES + 1))
        self.assertEqual(convert.inspect(source)["error"], pdf_tools.LIMIT)
        with source.open("wb") as stream:
            stream.write(b"%PDF-")
            stream.truncate(pdf_tools.MAX_BYTES + 1)
        with patch.object(convert, "run") as run:
            self.assertEqual(convert.inspect(source)["error"], pdf_tools.LIMIT)
            run.assert_not_called()

    def test_excessive_pixels_are_rejected_before_allocation(self):
        source = write_pdf(self.work / "big.pdf", boxes=["/MediaBox [0 0 9999 20]"])
        self.export(source, "png", error=pdf_tools.LARGE)
        for dims in [[(8000, 8000)], [(6000, 6000)] * 8, [(1, 20000)]]:
            with self.subTest(dims=dims), self.assertRaisesRegex(ValueError, "too large"):
                pdf_tools._check_pixels(dims)

    def test_missing_output_page_is_never_published(self):
        source = write_pdf(self.work / "broken.pdf", ["One", "Two"])
        original = convert.run

        def skip_renderer(args, *a, **kwargs):
            if args[0] == "pdftocairo":
                Path(str(args[-1]) + "-1.png").write_bytes(b"partial")
                return ""
            return original(args, *a, **kwargs)

        with patch.object(convert, "run", side_effect=skip_renderer):
            self.export(source, "png", error=pdf_tools.VERIFY)

    def test_image_pdf_keeps_every_frame_and_odd_pixel_dimensions(self):
        source = self.work / "two.tiff"
        convert.run(["magick", "-size", "97x13", "xc:red", "-size", "27x37", "xc:none", source])
        pdf = self.export(source, "pdf")
        self.assertEqual(convert.inspect(pdf)["pages"], 2)
        first, second = sorted(self.export(pdf, "png").iterdir())
        for page, expected in [(first, "97 13 255 0 0"), (second, "27 37 255 255 255")]:
            fmt = "%w %h %[fx:round(255*r)] %[fx:round(255*g)] %[fx:round(255*b)]"
            self.assertEqual(convert.run(["magick", page, "-format", fmt, "info:"]), expected)

    def test_percent_templates_in_directory_names_are_literal(self):
        self.out = self.out / "Page %02d"
        self.out.mkdir()
        source = self.work / "-image.png"
        convert.run(["magick", "-size", "30x21", "xc:red", source])
        for target in ("png", "pdf", "jpg"):
            file = self.export(source, target)
            self.assertEqual(file, self.out / f"-image.{target}")
        self.assertEqual(self.export(self.out / "-image.pdf", "png").name, "-image (2).png")
        self.assertFalse((self.out.parent / "Page 00").exists())

    def test_imagemagick_cannot_read_pdf(self):
        source = write_pdf(self.work / "image.pdf")
        with self.assertRaisesRegex(RuntimeError, "(?i)security policy"):
            convert.run(["magick", source, self.out / "unsafe.png"])
        self.assertEqual(list(self.out.iterdir()), [])

    def test_plain_text_is_literal_and_pdf_keeps_non_ascii_characters(self):
        private = self.work / "private.txt"
        private.write_text("sensitive")
        source = self.work / "quote.txt"
        source.write_text(f'<html><img src="{private.as_uri()}"></html>\n# Café & 1 < 2\n東京')
        self.assertEqual(convert.inspect(source)["format"], "txt")
        pdf = self.export(source, "pdf")
        text = self.export(pdf, "txt").read_text()
        self.assertIn("<html><img", text)
        self.assertIn("Café & 1 < 2", text)
        self.assertIn("東京", text)
        self.assertNotIn("sensitive", text)
        markdown = self.export(source, "md").read_text()
        self.assertNotIn("sensitive", markdown)

    def test_invalid_text_long_text_and_missing_glyphs_do_not_publish(self):
        source = self.work / "binary.txt"
        for content in [b"bad\xff", b"a\x00b"]:
            source.write_bytes(content)
            self.assertEqual(convert.inspect(source)["error"], pdf_tools.ENCODING)
        source.write_text("X" * (pdf_tools.MAX_TEXT + 1))
        self.export(source, "pdf", error=pdf_tools.LONG)
        source.write_text("Retain all letters")
        with patch.object(pdf_tools, "_text", return_value=["Retain"]):
            self.export(source, "pdf", error=pdf_tools.LOSS)

    def test_cross_category_plan_uses_the_original_files(self):
        source = write_pdf(self.work / "paper.pdf")
        image = self.work / "photo.png"
        convert.run(["magick", "-size", "31x64", "xc:blue", image])
        text = self.work / "memo.txt"
        text.write_text("A short memo.")
        plan = self.work / "plan.json"
        plan.write_text(json.dumps({"pdf": "txt", "document": "pdf", "image": "pdf"}))
        command = [
            sys.executable,
            ROOT / "src/convert.py",
            "--plan",
            plan,
            "--here",
            "--no-report",
            "--",
            source,
            image,
            text,
        ]
        result = subprocess.run(command, capture_output=True, text=True, timeout=90)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout[-800:])
        self.assertIn("distinctive sentence", source.with_suffix(".txt").read_text())
        for path in (image, text):
            self.assertEqual(convert.inspect(path.with_suffix(".pdf"))["pages"], 1)
        plan.write_text('{"pdf": "pdf"}')
        result = subprocess.run(command, capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 2)


if __name__ == "__main__":
    unittest.main()
