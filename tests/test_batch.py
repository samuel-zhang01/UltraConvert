"""Real batch UX regressions for placement, skip, collisions and reports."""

import errno
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
import convert


class BatchTests(unittest.TestCase):
    def setUp(self):
        convert.CANCEL.clear()
        self.temp = tempfile.TemporaryDirectory(prefix="ultraconvert-batch-")
        self.work = Path(self.temp.name).resolve()
        self.sources = []
        for folder in ("first", "second"):
            parent = self.work / folder
            parent.mkdir()
            source = parent / "same-name.json"
            source.write_text('{"label":"' + folder + '"}')
            self.sources.append(source)

    def tearDown(self):
        convert.CANCEL.clear()
        self.temp.cleanup()

    def run_batch(self, *options):
        result = subprocess.run(
            [
                sys.executable,
                str(ROOT / "src/convert.py"),
                "--reports-dir",
                str(self.work / "reports"),
                *options,
                "--",
                *map(str, self.sources),
            ],
            text=True,
            capture_output=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout.splitlines()[-1])

    def review(self):
        plan = self.work / "plan.json"
        plan.write_text('{"config": "yaml", "geo": "geojson"}')
        manifest = self.work / "review.json"
        rows = []
        for path in self.sources:
            info = convert.inspect(path)
            row = {
                "path": str(path),
                "fingerprint": info["fingerprint"] if not info["error"] else None,
            }
            if info["error"]:
                row["error"] = info["error"]
            elif "companions" in info:
                row["companions"] = info["companions"]
            rows.append(row)
        manifest.write_text(json.dumps(rows))
        return [
            "--plan",
            str(plan),
            "--review",
            str(manifest),
            "--progress",
            "--reports-dir",
            str(self.work / "reports"),
        ]

    def reviewed_events(self, *args, code=0):
        proc = subprocess.run(
            [sys.executable, ROOT / "src/convert.py", *args, "--", *self.sources],
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, code, proc.stderr)
        events = [json.loads(line) for line in proc.stdout.split("\n") if line]
        self.assertEqual((events[0]["event"], events[-1]["event"]), ("start", "complete"))
        rows = [event for event in events if event["event"] == "file"]
        self.assertEqual([item["completed"] for item in rows], list(range(1, len(rows) + 1)))
        self.assertEqual(len(rows), events[0]["total"])
        return {row["result"]["path"]: row["result"] for row in rows}, events[-1]

    def test_review_rejects_replacement_while_converting_unchanged_neighbors(self):
        review = self.review()
        changed, ready = self.sources
        original_size = changed.stat().st_size
        replacement = changed.parent / "replacement.json"
        replacement.write_text('{"label":"third"}')
        self.assertEqual(replacement.stat().st_size, original_size)
        replacement.replace(changed)
        rows, result = self.reviewed_events(*review, "--here", "--compact-progress", code=1)
        self.assertEqual((result["success"], result["failed"]), (1, 1))
        self.assertNotIn("results", result)
        self.assertEqual(result["result_files"], [str(ready.with_suffix(".yaml"))])
        self.assertIn("Source changed", rows[str(changed)]["error"])
        self.assertFalse(changed.with_suffix(".yaml").exists())
        self.assertTrue(ready.with_suffix(".yaml").is_file())
        self.assertEqual(len(result["reports"]), 2)
        for path in result["reports"]:
            saved = json.loads(Path(path).read_text())
            self.assertEqual(len(saved["results"]), 1)
            self.assertEqual(saved["results"][0], rows[saved["results"][0]["path"]])

    def test_review_rejects_a_source_that_now_links_to_another_folder(self):
        review = self.review()
        changed, ready = self.sources
        elsewhere = self.work / "elsewhere"
        elsewhere.mkdir()
        new_path = elsewhere / "other.json"
        changed.rename(new_path)
        changed.symlink_to(new_path)  # Same inode and timestamps, different resolved path.
        rows, result = self.reviewed_events(*review, "--here", code=1)
        self.assertEqual((result["success"], result["failed"]), (1, 1))
        self.assertIn("Source changed", rows[str(changed)]["error"])
        self.assertEqual(result["result_files"], [str(ready.with_suffix(".yaml"))])
        self.assertEqual(list(elsewhere.iterdir()), [new_path])
        self.assertNotIn(str(elsewhere), json.dumps(result))
        for report in result["reports"]:
            self.assertNotIn(str(elsewhere), Path(report).read_text())

    def test_review_rejects_redirected_parent_and_report_folder(self):
        review = self.review()
        changed, ready = self.sources
        redirected = self.work / "redirected"
        changed.parent.rename(redirected)
        changed.parent.symlink_to(redirected, target_is_directory=True)
        rows, result = self.reviewed_events(
            *review, "--here", "--reports-dir", str(changed.parent / "reports"), code=1
        )
        self.assertIn("Source changed", rows[str(changed)]["error"])
        self.assertEqual(result["result_files"], [str(ready.with_suffix(".yaml"))])
        self.assertEqual(result["reports"], [])
        self.assertEqual(result["report_failures"], 2)
        self.assertEqual(list(redirected.iterdir()), [redirected / changed.name])
        refused = subprocess.run(
            [
                sys.executable,
                ROOT / "src/convert.py",
                *review,
                "--output",
                changed.parent,
                "--",
                *self.sources,
            ],
            capture_output=True,
            text=True,
        )
        self.assertEqual(refused.returncode, 2)
        self.assertIn("source folder is unavailable", refused.stderr)
        self.assertEqual(list(redirected.iterdir()), [redirected / changed.name])

    def test_review_keeps_rejected_diagnostics_and_never_promotes_an_input(self):
        rejected, ready = self.sources
        rejected.write_text('{"pending":')
        review = self.review()
        old_error = convert.inspect(rejected)["error"]
        rejected.write_text('{"ready":true}')
        rows, result = self.reviewed_events(*review, "--here", "--no-report", code=1)
        self.assertEqual(rows[str(rejected)]["error"], old_error)
        self.assertFalse(rejected.with_suffix(".yaml").exists())
        self.assertEqual(result["result_files"], [str(ready.with_suffix(".yaml"))])

    def test_redirected_folder_identity_blocks_case_unicode_and_indirect_aliases(self):
        moved = self.work / "moved"
        source = self.work / "Café Source"
        source.mkdir()
        first = source / "A.json"
        first.write_text('{"name":"Ada"}')
        self.sources[0] = first
        review = self.review()
        source.rename(moved)
        source.symlink_to(moved, target_is_directory=True)
        alternate = self.work / "alternate"
        alternate.symlink_to(moved, target_is_directory=True)
        for folder in (
            alternate,
            moved,
            self.work / "café source",
            self.work / "Cafe\u0301 Source",
        ):
            if not folder.exists():
                continue  # Case-sensitive and normalization-sensitive volumes.
            with self.subTest(alias=folder):
                self.assertTrue(folder.samefile(moved))
                proc = subprocess.run(
                    [
                        sys.executable,
                        ROOT / "src/convert.py",
                        *review,
                        "--output",
                        folder / "new folder",
                        "--",
                        *self.sources,
                    ],
                    text=True,
                    capture_output=True,
                )
                self.assertEqual(proc.returncode, 2, proc.stderr)
                self.assertIn("source folder is unavailable", proc.stderr)
                self.assertEqual(list(moved.iterdir()), [moved / first.name])
        _, report = self.reviewed_events(
            *review, "--here", "--reports-dir", alternate / "reports", code=1
        )
        self.assertEqual((report["success"], report["failed"]), (1, 1))
        self.assertEqual(report["report_failures"], 2)
        self.assertEqual(list(moved.iterdir()), [moved / first.name])

    def test_reviewed_wkt_tracks_companion_creation_replacement_and_removal(self):
        source = self.work / "Place.wkt"
        source.write_text("SRID=4326;POINT(0 0)\n")
        self.sources[0] = source
        attributes = source.with_suffix(".attributes.json")
        for action in ("add", "replace", "delete", "prj"):
            with self.subTest(action=action):
                review = self.review()
                if action == "add":
                    attributes.write_text('[{"label":"Paris"}]')
                elif action == "replace":
                    replacement = self.work / "new.json"
                    replacement.write_text('[{"label":"Milan"}]')
                    replacement.replace(attributes)
                elif action == "delete":
                    attributes.unlink()
                else:
                    source.with_suffix(".prj").write_text("EPSG:4326")
                rows, report = self.reviewed_events(*review, "--here", "--no-report", code=1)
                self.assertIn("companion file changed", rows[str(source)]["error"])
                self.assertTrue(rows[str(self.sources[1])]["success"])
                self.assertEqual((report["success"], report["failed"]), (1, 1))
                self.assertFalse(source.with_suffix(".geojson").exists())
        # Fresh recognition can approve the new state.
        self.sources = [source]
        attributes.write_text('[{"label":"Oslo"}]')
        _, report = self.reviewed_events(*self.review(), "--here", "--no-report")
        feature = json.loads(Path(report["result_files"][0]).read_text())["features"][0]
        self.assertEqual(feature["properties"]["label"], "Oslo")

    def test_reviewed_sidecars_must_be_regular_and_match_at_publication(self):
        import geospatial

        source = self.work / "Names.wkt"
        source.write_text("SRID=4326;POINT(1 2)\n")
        attributes = source.with_suffix(".attributes.json")
        linked = self.work / "other.json"
        linked.write_text('[{"label":"Paris"}]')
        attributes.symlink_to(linked)
        self.sources = [source]
        rows, _ = self.reviewed_events(*self.review(), "--here", "--no-report", code=1)
        self.assertIn("regular file", rows[str(source)]["error"])
        attributes.unlink()
        attributes.write_text(linked.read_text())
        original = geospatial.convert

        def edit_during_export(*args, **kwargs):
            result = original(*args, **kwargs)
            attributes.write_text('[{"label":"New York"}]')
            return result

        with patch.object(geospatial, "convert", side_effect=edit_during_export):
            result = convert.convert_one(
                convert.inspect(source), "geojson", self.work, 0, here=True, reviewed=True
            )
        self.assertFalse(result["success"])
        self.assertIn("companion file changed", result["error"])
        self.assertFalse(source.with_suffix(".geojson").exists())
        self.assertFalse(list(self.work.glob(".working-*")))

    def test_reviewed_gis_sidecars_cover_shapefile_gml_and_geopackage(self):
        origin = self.work / "Places.geojson"
        shutil.copy2(ROOT / "examples/Places.geojson", origin)
        info = convert.inspect(origin)
        for target, suffix in (("shp", ".dbf"), ("gml", ".xsd"), ("gpkg", "-wal")):
            with self.subTest(target=target):
                result = convert.convert_one(info, target, self.work, 0)
                self.assertTrue(result["success"], result["error"])
                source = next(Path(result["output"]).glob("*." + target))
                self.sources = [source]
                review = self.review()
                versions = convert.inspect(source)["companions"]
                self.assertIn(suffix, versions)
                if target == "shp":
                    self.assertIsNotNone(versions[".shx"])
                    self.assertIsNotNone(versions[".prj"])
                rows, _ = self.reviewed_events(*review, "--here", "--no-report")
                self.assertTrue(rows[str(source)]["success"])
                source.with_suffix(".geojson").unlink()
                if target == "gpkg":
                    source.with_name(source.name + suffix).write_bytes(b"pending changes")
                else:
                    source.with_suffix(suffix).unlink()
                rows, _ = self.reviewed_events(*review, "--here", "--no-report", code=1)
                self.assertIn("companion file changed", rows[str(source)]["error"])
                self.assertFalse(source.with_suffix(".geojson").exists())

    def test_reviewed_gis_cannot_omit_the_companion_snapshot(self):
        source = self.work / "Main.wkt"
        source.write_text("SRID=4326;POINT(1 2)\n")
        self.sources = [source]
        review = self.review()
        manifest = self.work / "review.json"
        rows = json.loads(manifest.read_bytes())
        self.assertEqual(rows[0].pop("companions"), {".attributes.json": None, ".prj": None})
        manifest.write_text(json.dumps(rows))
        events, _ = self.reviewed_events(*review, "--here", "--no-report", code=1)
        self.assertIn("companion file changed", events[str(source)]["error"])
        self.assertFalse(source.with_suffix(".geojson").exists())

    def test_review_missing_sources_leave_no_destination(self):
        review = self.review()
        for source in self.sources:
            source.unlink()
            source.parent.rmdir()
        destination = self.work / "destination"
        rows, report = self.reviewed_events(
            *review, "--output", str(destination), "--compact-progress", code=1
        )
        self.assertEqual(report["failed"], 2)
        self.assertEqual(report["outputs"], [])
        self.assertFalse(destination.exists())
        self.assertTrue(all("Source changed" in row["error"] for row in rows.values()))
        self.assertFalse((self.work / "reports").exists())

    def test_review_detects_changes_during_reinspection(self):
        original = self.sources[0]
        info = convert.inspect(original)
        row = {"path": str(original), "fingerprint": info["fingerprint"]}

        def change(*args, **kwargs):
            original.write_text('{"newContent":true}')
            return info

        with patch.object(convert, "inspect", side_effect=change):
            result = convert._inspect_reviewed(row)
        self.assertIn("Source changed", result["error"])
        with patch.object(convert, "inspect") as probe:
            convert._inspect_reviewed(row)
            convert._inspect_reviewed({"path": row["path"], "fingerprint": None})
            probe.assert_not_called()

    def test_duplicate_reviewed_paths_collapse_once_and_conflicts_fail_closed(self):
        self.sources.append(self.sources[0])
        review = self.review()
        rows, report = self.reviewed_events(*review, "--here", "--compact-progress")
        self.assertEqual((len(rows), report["success"]), (2, 2))
        self.assertNotIn("results", report)
        self.assertEqual(len(report["result_files"]), 2)
        manifest = self.work / "review.json"
        records = json.loads(manifest.read_bytes())
        files = list(dict.fromkeys(map(str, self.sources)))
        for invalid in (
            [],
            records[:1],
            list(reversed(records[:2])),
            [*records[:2], {**records[2], "fingerprint": None}],
            [{**records[0], "fingerprint": [1, 2, 3, True]}, records[1]],
            [{**records[0], "fingerprint": [1, 2, 3]}, records[1]],
            [{**records[0], "error": "unavailable"}, records[1]],
            [{"path": files[0]}, records[1]],
        ):
            with (
                self.subTest(invalid=invalid),
                self.assertRaisesRegex(ValueError, "reviewed file list"),
            ):
                manifest.write_text(json.dumps(invalid))
                convert._read_review(manifest, files)

    def test_inspected_aliases_do_not_duplicate_the_reviewed_file_or_export(self):
        first = self.sources[0]
        alias = self.work / "alias.json"
        alias.symlink_to(first)
        inspected = json.loads(
            subprocess.check_output(
                [sys.executable, ROOT / "src/convert.py", "--inspect", "--", alias, first]
            )
        )
        self.assertEqual([info["path"] for info in inspected["files"]], [str(first)])
        self.sources = [first]
        _, report = self.reviewed_events(*self.review(), "--here", "--compact-progress")
        self.assertEqual(report["result_files"], [str(first.with_suffix(".yaml"))])
        self.assertFalse(alias.with_suffix(".yaml").exists())

    def test_compact_mode_requires_review_and_does_not_change_ordinary_plan_results(self):
        args = self.review()
        plan = args[:2]
        rejected = subprocess.run(
            [
                sys.executable,
                ROOT / "src/convert.py",
                *plan,
                "--compact-progress",
                "--here",
                "--",
                *self.sources,
            ],
            capture_output=True,
            text=True,
        )
        self.assertEqual(rejected.returncode, 2)
        self.assertIn("--compact-progress requires --review", rejected.stderr)
        self.assertFalse(list(self.work.rglob("*.yaml")))
        summary = self.run_batch(*plan, "--here", "--no-report")
        self.assertEqual(summary["success"], 2)
        self.assertEqual(len(summary["results"]), 2)
        self.assertTrue(
            all("commands" not in row and "targets" not in row for row in summary["results"])
        )

    def test_compact_progress_bounds_diagnostics_without_truncating_saved_reports(self):
        message = "Bad row 🔍" * 2000
        events = []
        argv = [
            "convert.py",
            *self.review(),
            "--compact-progress",
            "--here",
            "--",
            *map(str, self.sources),
        ]
        with (
            patch.object(sys, "argv", argv),
            patch.object(convert.signal, "signal"),
            patch.object(convert.structured, "convert", side_effect=ValueError(message)),
            patch.object(convert, "emit", events.append),
        ):
            self.assertEqual(convert.main(), 1)
        self.assertEqual(events[-1]["failed"], 2)
        for event in events[1:-1]:
            detail = event["result"]["error"]
            self.assertLessEqual(len(detail.encode("utf-8")), 4096)
            self.assertTrue(detail.endswith("…"))
        for url in events[-1]["reports"]:
            report = json.loads(Path(url).read_text())
            self.assertEqual(report["results"][0]["error"], message)

    def test_large_unicode_errors_fit_the_communication_budget(self):
        key = "🔎" * 5000
        invalid = self.sources[0]
        invalid.write_text('{"' + key + '":1,"' + key + '":2}')
        review = self.review()
        inspection = convert.inspect(invalid)
        self.assertLessEqual(len(inspection["error"].encode("utf-8")), 4096)
        self.assertTrue(inspection["error"].endswith("…"))
        self.assertNotIn("�", inspection["error"])
        rows, summary = self.reviewed_events(*review, "--here", "--compact-progress", code=1)
        self.assertEqual(inspection["error"], rows[str(invalid)]["error"])
        self.assertNotIn("results", summary)

    def test_compact_cancellation_emits_every_file_and_keeps_full_reports(self):
        argv = [
            "convert.py",
            *self.review(),
            "--compact-progress",
            "--here",
            "--jobs",
            "1",
            "--",
            *map(str, self.sources),
        ]
        events = []

        def stop_at_start(event):
            events.append(event)
            if event["event"] == "start":
                convert.cancel()

        with (
            patch.object(sys, "argv", argv),
            patch.object(convert.signal, "signal"),
            patch.object(convert, "emit", stop_at_start),
        ):
            self.assertEqual(convert.main(), 130)
        self.assertEqual([e["event"] for e in events], ["start", "file", "file", "complete"])
        self.assertEqual({e["result"]["path"] for e in events[1:-1]}, set(map(str, self.sources)))
        final = events[-1]
        self.assertTrue(final["cancelled"])
        self.assertEqual((final["success"], final["failed"], final["result_files"]), (0, 2, []))
        self.assertNotIn("results", final)
        self.assertEqual(len(final["reports"]), 2)
        for path in final["reports"]:
            report = json.loads(Path(path).read_text())
            self.assertTrue(report["cancelled"])
            self.assertEqual(report["results"][0]["error"], "Conversion cancelled")

    def test_queued_inspection_and_review_stop_without_reading_after_cancellation(self):
        args = self.review()
        argv = [
            "convert.py",
            *args,
            "--compact-progress",
            "--here",
            "--jobs",
            "1",
            "--",
            *map(str, self.sources),
        ]
        events = []
        inspect = convert.inspect
        calls = []

        def cancel_first(path, **kwargs):
            calls.append(path)
            convert.cancel()
            return inspect(path, **kwargs)

        with (
            patch.object(sys, "argv", argv),
            patch.object(convert.signal, "signal"),
            patch.object(convert, "inspect", side_effect=cancel_first),
            patch.object(convert.structured, "load") as load,
            patch.object(convert, "emit", events.append),
        ):
            self.assertEqual(convert.main(), 130)
            load.assert_not_called()
        self.assertEqual(len(calls), 1)
        self.assertEqual([e["event"] for e in events], ["start", "file", "file", "complete"])
        self.assertEqual(events[-1]["failed"], 2)
        self.assertTrue(events[-1]["cancelled"])
        self.assertFalse(list(self.work.rglob("*.yaml")))
        with patch.object(Path, "open") as read, patch.object(Path, "stat") as metadata:
            self.assertEqual(inspect(self.sources[0])["error"], "Conversion cancelled")
            read.assert_not_called()
            metadata.assert_not_called()

    def test_here_places_each_result_beside_its_source(self):
        report = self.run_batch("--here", "--to", "yaml")
        self.assertEqual(report["success"], 2)
        self.assertEqual(len(report["outputs"]), 2)
        for result in report["results"]:
            output = Path(result["output"])
            self.assertEqual(output, Path(result["path"]).with_suffix(".yaml"))
            self.assertTrue(output.is_file())
            self.assertFalse(any(p.is_dir() for p in output.parent.iterdir()))
        self.assertEqual(len(report["reports"]), 2)
        for path in report["reports"]:
            saved = json.loads(Path(path).read_text())
            self.assertEqual(saved["success"], 1)
            self.assertEqual(len(saved["results"]), 1)
            folder = Path(saved["output"])
            self.assertEqual(saved["outputs"], [str(folder)])
            self.assertEqual(saved["reports"], [path])
            self.assertEqual(saved["result_files"], [saved["results"][0]["output"]])
            self.assertNotIn("commands", saved["results"][0])
            self.assertNotIn("targets", saved["results"][0])
            self.assertEqual(Path(path).stat().st_mode & 0o777, 0o600)
            self.assertEqual(Path(path).parent.stat().st_mode & 0o777, 0o700)
            for source in self.sources:
                if source.parent != folder:
                    self.assertNotIn(str(source.parent), json.dumps(saved))

    def test_report_free_outputs_retain_status_and_originals(self):
        for options in (["--here"], ["--output", str(self.work / "destination")]):
            result = self.run_batch("--no-report", "--to", "yaml", *options)
            self.assertEqual(result["success"], 2)
            self.assertEqual(result["reports"], [])
            self.assertEqual(result["report_failures"], 0)
            self.assertTrue(all(Path(p).exists() for p in result["result_files"]))
            self.assertTrue(all(p.is_file() for p in self.sources))
            self.assertFalse((self.work / "reports").exists())
            self.assertFalse(list(self.work.rglob("conversion-report*.json")))

    def test_report_free_destination_omits_layer_diagnostics(self):
        source = self.work / "Places.geojson"
        shutil.copy2(ROOT / "examples/Places.geojson", source)
        self.sources = [source]
        result = self.run_batch("--no-report", "--output", str(self.work / "maps"), "--to", "gpkg")
        self.assertEqual(result["success"], 1)
        self.assertEqual([p.suffix for p in Path(result["result_files"][0]).iterdir()], [".gpkg"])
        self.assertFalse(list(self.work.rglob("conversion-report*.json")))

    def test_report_storage_failure_preserves_success(self):
        argv = [
            "convert.py",
            "--output",
            str(self.work),
            "--to",
            "yaml",
            "--",
            *map(str, self.sources),
        ]
        events = []
        with (
            patch.object(sys, "argv", argv),
            patch.object(convert.signal, "signal"),
            patch.object(convert, "emit", events.append),
            patch.object(convert, "save_report", side_effect=OSError(errno.ENOSPC, "Full")),
        ):
            self.assertEqual(convert.main(), 0)
        self.assertEqual(events[-1]["event"], "complete")
        self.assertEqual(events[-1]["success"], 2)
        self.assertEqual(events[-1]["reports"], [])
        self.assertEqual(events[-1]["report_failures"], 1)
        self.assertTrue(all(Path(p).exists() for p in events[-1]["result_files"]))

    def test_report_write_cleanup_and_exclusive_creation(self):
        path = self.work / "report.json"
        with patch.object(convert.json, "dump", side_effect=OSError(errno.ENOSPC, "Full")):
            with self.assertRaises(OSError):
                convert.save_report(path, {})
        self.assertFalse(path.exists())
        path.write_text("existing")
        with self.assertRaises(FileExistsError):
            convert.save_report(path, {})
        self.assertEqual(path.read_text(), "existing")

    def test_chosen_destination_and_name_collisions(self):
        destination = self.work / "chosen"
        report = self.run_batch("--output", str(destination), "--to", "yaml")
        self.assertEqual(len(report["outputs"]), 1)
        self.assertNotEqual(report["results"][0]["output"], report["results"][1]["output"])
        self.assertEqual(Path(report["output"]).parent, destination)

    def test_same_format_skip_is_explicit(self):
        report = self.run_batch("--here", "--to", "json", "--skip-same")
        self.assertEqual(report["success"], 0)
        self.assertEqual(report["skipped"], 2)
        self.assertTrue(all(r["output"] is None for r in report["results"]))
        self.assertTrue(all(s.read_text().startswith('{"label":') for s in self.sources))
        self.assertTrue(all(list(s.parent.iterdir()) == [s] for s in self.sources))

    def test_repeat_batches_do_not_overwrite(self):
        first = self.run_batch("--here", "--to", "yaml")
        second = self.run_batch("--here", "--to", "yaml")
        self.assertTrue(set(first["result_files"]).isdisjoint(second["result_files"]))
        self.assertTrue(all(Path(p).exists() for p in first["result_files"]))
        self.assertTrue(all(Path(p).name == "same-name (2).yaml" for p in second["result_files"]))
        self.assertTrue(set(first["reports"]).isdisjoint(second["reports"]))

    def test_opus_to_mp3_is_one_file_beside_original(self):
        source = self.work / "Voice note 01.opus"
        convert.run(
            ["ffmpeg", "-v", "error", "-i", ROOT / "examples/Tone.wav", "-c:a", "libopus", source]
        )
        original = source.read_bytes()
        self.sources = [source]
        report = self.run_batch("--here", "--to", "mp3")
        output = Path(report["results"][0]["output"])
        self.assertEqual(output, source.with_suffix(".mp3"))
        self.assertEqual(convert.inspect(output)["format"], "mp3")
        self.assertEqual(source.read_bytes(), original)
        self.assertFalse(list(self.work.glob("Converted*")))
        self.assertFalse(list(self.work.glob(".working-*")))
        self.assertFalse((self.work / "conversion-report.json").exists())

    def test_existing_symlink_and_original_are_never_overwritten(self):
        protected = self.work / "protected.txt"
        protected.write_bytes(b"keep this")
        for source in self.sources:
            source.with_suffix(".yaml").symlink_to(protected)
        originals = [s.read_bytes() for s in self.sources]
        report = self.run_batch("--here", "--to", "yaml")
        self.assertTrue(all(Path(p).name == "same-name (2).yaml" for p in report["result_files"]))
        self.assertEqual(protected.read_bytes(), b"keep this")
        self.assertEqual([s.read_bytes() for s in self.sources], originals)
        self.assertTrue(all(s.with_suffix(".yaml").is_symlink() for s in self.sources))

    def test_parallel_same_stems_get_distinct_complete_files(self):
        parent = self.sources[0].parent
        second = parent / "same-name.yml"
        second.write_text("label: yaml\n")
        self.sources = [self.sources[0], second]
        report = self.run_batch("--here", "--to", "yaml", "--jobs", "4")
        self.assertEqual(
            {Path(p).name for p in report["result_files"]}, {"same-name.yaml", "same-name (2).yaml"}
        )
        self.assertEqual(
            {convert.structured.load(Path(p), "yaml")["label"] for p in report["result_files"]},
            {"first", "yaml"},
        )

    def test_json_schema_type_array_is_not_a_geojson_type(self):
        source = self.sources[0]
        data = {"type": ["string", "null"], "properties": {"type": "string"}}
        source.write_text(json.dumps(data))
        info = convert.inspect(source)
        self.assertIsNone(info["error"])
        self.assertEqual(info["category"], "config")
        result = convert.convert_one(info, "yaml", source.parent, 0, here=True)
        self.assertTrue(result["success"], result["error"])
        self.assertEqual(convert.structured.load(Path(result["output"]), "yaml"), data)

    def test_no_hardlink_volume_uses_exclusive_rename(self):
        source = self.sources[0]
        occupied = source.with_suffix(".yaml")
        occupied.write_bytes(b"existing")
        with (
            patch.object(convert.os, "link", side_effect=OSError(errno.EOPNOTSUPP, "unsupported")),
            patch.object(convert, "_copy_exclusive", side_effect=AssertionError("unexpected copy")),
        ):
            result = convert.convert_one(
                convert.inspect(source), "yaml", source.parent, 0, here=True
            )
        self.assertTrue(result["success"], result["error"])
        self.assertEqual(Path(result["output"]).name, "same-name (2).yaml")
        self.assertEqual(occupied.read_bytes(), b"existing")
        self.assertEqual(convert.structured.load(Path(result["output"]), "yaml")["label"], "first")

    def test_cancelled_copy_removes_only_new_partial_file(self):
        stage = self.work / "stage"
        stage.mkdir()
        (stage / "audio.mp3").write_bytes(b"new audio")
        occupied = self.work / "audio.mp3"
        occupied.write_bytes(b"original audio")
        partial = self.work / "audio (2).mp3"
        with (
            patch.object(convert.os, "link", side_effect=OSError(errno.EOPNOTSUPP, "unsupported")),
            patch.object(convert, "_exclusive_rename", return_value=None),
            patch.object(convert.CANCEL, "is_set", side_effect=partial.exists),
        ):
            with self.assertRaises(InterruptedError):
                convert.publish_here(stage, self.work, "audio", "mp3")
        self.assertEqual(occupied.read_bytes(), b"original audio")
        self.assertFalse(partial.exists())

    def test_exclusive_copy_when_both_links_and_exclusive_rename_are_unavailable(self):
        stage = self.work / "stage"
        stage.mkdir()
        (stage / "audio.mp3").write_bytes(b"new audio")
        occupied = self.work / "audio.mp3"
        occupied.write_bytes(b"original audio")
        with (
            patch.object(convert.os, "link", side_effect=OSError(errno.EOPNOTSUPP, "unsupported")),
            patch.object(convert, "_exclusive_rename", return_value=None),
        ):
            result = convert.publish_here(stage, self.work, "audio", "mp3")
        self.assertEqual(occupied.read_bytes(), b"original audio")
        self.assertEqual(result, self.work / "audio (2).mp3")
        self.assertEqual(result.read_bytes(), b"new audio")

    def test_interrupted_copy_preserves_replacement(self):
        source = self.sources[0]
        final = self.work / "result.json"

        def replaced():
            final.rename(self.work / "moved")
            final.write_text("another file")
            return True

        with (
            patch.object(convert.CANCEL, "is_set", side_effect=replaced),
            self.assertRaises(InterruptedError),
        ):
            convert._copy_exclusive(source, final)
        self.assertEqual(final.read_text(), "another file")

    def test_copy_replaced_during_write_is_not_reported_as_successful(self):
        final = self.work / "result.json"

        def replaced():
            final.rename(self.work / "moved")
            final.write_text("another file")
            return False

        with (
            patch.object(convert.CANCEL, "is_set", side_effect=replaced),
            self.assertRaisesRegex(OSError, "Output changed"),
        ):
            convert._copy_exclusive(self.sources[0], final)
        self.assertEqual(final.read_text(), "another file")

    def test_companions_are_published_together_preserving_empty_folder_and_link(self):
        stage = self.work / ".working-test"
        stage.mkdir()
        (stage / "note.html").write_text("document")
        (stage / "media").mkdir()
        (stage / "media/image.png").write_bytes(b"media")
        original_inode = stage.stat().st_ino
        occupied = self.work / "note-html"
        occupied.mkdir()
        link = self.work / "note-html (2)"
        link.symlink_to(self.work / "absent")
        result = convert.publish_here(stage, self.work, "note", "html")
        self.assertEqual(result, self.work / "note-html (3)")
        self.assertEqual(result.stat().st_ino, original_inode)
        self.assertFalse(list(occupied.iterdir()))
        self.assertTrue(link.is_symlink())
        self.assertEqual((result / "media/image.png").read_bytes(), b"media")

    def test_unsupported_multipart_rename_leaves_no_partial_folder(self):
        stage = self.work / ".working-test"
        stage.mkdir()
        (stage / "map.shp").write_text("geometry")
        (stage / "map.dbf").write_text("data")
        with (
            patch.object(convert, "_exclusive_rename", return_value=None),
            self.assertRaisesRegex(OSError, "Choose a destination"),
        ):
            convert.publish_here(stage, self.work, "map", "shp")
        self.assertFalse((self.work / "map-shp").exists())
        self.assertEqual(len(list(stage.iterdir())), 2)

    def test_html_companion_images_use_one_folder_and_keep_relative_links(self):
        source = self.work / "note.md"
        source.write_text("![Image](image.png)\n")
        shutil.copy2(ROOT / "examples/Colour.png", self.work / "image.png")
        doc = convert.convert_one(convert.inspect(source), "docx", self.work, 0)
        self.assertTrue(doc["success"], doc["error"])
        docx = next(Path(doc["output"]).glob("*.docx"))
        here = convert.convert_one(convert.inspect(docx), "html", docx.parent, 0, here=True)
        self.assertTrue(here["success"], here["error"])
        folder = Path(here["output"])
        self.assertEqual(folder.parent, docx.parent)
        self.assertEqual(folder.name, "note-html")
        self.assertIn("media/", next(folder.glob("*.html")).read_text())
        self.assertEqual(
            next((folder / "media").glob("*.png")).read_bytes(),
            (self.work / "image.png").read_bytes(),
        )

    def test_gpkg_is_direct_and_layer_metadata_moves_to_report(self):
        source = self.work / "Places.geojson"
        shutil.copy2(ROOT / "examples/Places.geojson", source)
        self.sources = [source]
        report = self.run_batch("--here", "--to", "gpkg")
        self.assertEqual(Path(report["result_files"][0]), source.with_suffix(".gpkg"))
        self.assertTrue(Path(report["result_files"][0]).is_file())
        saved = json.loads(Path(report["reports"][0]).read_text())
        self.assertTrue(saved["results"][0]["layers"]["source_layers"])
        self.assertFalse((source.parent / "layers.json").exists())

    def test_shapefile_companions_stay_together_without_an_outer_batch(self):
        source = self.work / "Places.geojson"
        shutil.copy2(ROOT / "examples/Places.geojson", source)
        self.sources = [source]
        report = self.run_batch("--here", "--to", "shp")
        folder = Path(report["result_files"][0])
        self.assertEqual(folder, self.work / "Places-shp")
        for extension in ("shp", "dbf", "shx", "prj"):
            self.assertTrue((folder / f"Places.{extension}").is_file())
        self.assertEqual(convert.inspect(folder / "Places.shp")["format"], "shp")
        self.assertFalse(list(self.work.glob("Converted*")))

    def test_case_insensitive_collision_preserves_existing_file(self):
        for source in self.sources:
            source.with_name("SAME-NAME.yaml").write_bytes(b"keep existing")
        if not self.sources[0].with_suffix(".yaml").exists():
            self.skipTest("Volume is case-sensitive")
        report = self.run_batch("--here", "--to", "yaml")
        self.assertTrue(all(Path(p).name == "same-name (2).yaml" for p in report["result_files"]))
        self.assertTrue(
            all(
                s.with_name("SAME-NAME.yaml").read_bytes() == b"keep existing" for s in self.sources
            )
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
