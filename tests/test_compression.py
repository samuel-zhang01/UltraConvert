"""Custom quality must affect real encoders without changing default profiles."""

import concurrent.futures
import copy
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
import compression_profiles as compression
import convert


class CompressionPolicyTests(unittest.TestCase):
    def test_advanced_video_controls_are_closed_choices(self):
        for key in compression.VIDEO_CHOICES:
            for invalid in (True, 480, [], "path/file", "fast -f null", "480,scale=2:2"):
                with self.subTest(key=key, invalid=invalid):
                    with self.assertRaises(ValueError):
                        compression.VideoSettings(**{key: invalid})
        for target in compression.VIDEO_TARGETS - compression.ADVANCED_CONTAINERS:
            with self.assertRaisesRegex(ValueError, "Video settings require"):
                compression.VideoSettings(codec="hevc").options(target, [])

    def test_verify_advanced_output_rejects_wrong_codec_size_fps_and_sound(self):
        settings = compression.VideoSettings(codec="hevc", size="480", fps="24", audio="mute")
        portrait = {
            "codec_type": "video",
            "codec_name": "hevc",
            "width": 480,
            "height": 854,
            "avg_frame_rate": "24000/1001",
        }
        audio = {"codec_type": "audio", "codec_name": "aac"}
        settings.verify({"streams": [portrait]})
        for invalid in (
            [],
            [portrait, audio],
            [portrait | {"codec_name": "h264"}],
            [portrait | {"height": 856}],
            [portrait | {"width": 482}],
            [portrait | {"width": 479}],
            [portrait | {"avg_frame_rate": "30/1"}],
        ):
            with self.subTest(invalid=invalid):
                with self.assertRaisesRegex(ValueError, "No file was saved"):
                    settings.verify({"streams": invalid})
        keep = compression.VideoSettings(codec="hevc")
        keep.verify({"streams": [portrait, audio]})
        with self.assertRaisesRegex(ValueError, "No file was saved"):
            keep.verify({"streams": [portrait, audio | {"codec_name": "opus"}]})

    def test_missing_hevc_encoder_provides_recovery_without_downgrading(self):
        with self.assertRaisesRegex(ValueError, "Choose H.264"):
            convert.media_convert(
                "source.mov",
                "dest.mp4",
                "mp4",
                None,
                unittest.mock.Mock(side_effect=RuntimeError("Unknown encoder 'libx265'")),
                video_settings=compression.VideoSettings(codec="hevc"),
            )

    def test_invalid_values_cannot_reach_encoder_options(self):
        for quality in (0, 101, -1, True, False, 50.5, "50", float("nan"), float("inf")):
            for function, target in (
                (compression.image_options, "jpg"),
                (compression.audio_options, "mp3"),
                (compression.video_options, "mp4"),
            ):
                with self.subTest(quality=quality, function=function.__name__):
                    with self.assertRaises(ValueError):
                        function(target, quality)

    def test_all_audio_ladders_are_monotonic_and_reach_their_endpoints(self):
        for target, rates in compression.AUDIO_KBPS.items():
            values = [compression.audio_bitrate(target, quality) for quality in range(1, 101)]
            self.assertEqual(values, sorted(values))
            self.assertEqual((values[0], values[-1]), (rates[0], rates[-1]))
            self.assertEqual(set(values), set(rates))
            for quality in (1, 35, 75, 100):
                options = compression.audio_options(target, quality)
                self.assertIn(f"{rates[((quality - 1) * (len(rates) - 1) + 49) // 99]}k", options)
                self.assertNotIn("-q:a", options)

    def test_quality_100_does_not_change_webp_to_lossless(self):
        self.assertEqual(compression.image_options("jpg", 1), ["-quality", "1"])
        self.assertEqual(compression.image_options("avif", 100), ["-quality", "100"])
        self.assertEqual(
            compression.image_options("webp", 100),
            ["-quality", "100", "-define", "webp:lossless=false"],
        )

    def test_video_controls_follow_encoder_direction_and_preserve_muxer(self):
        expected = {
            "mp4": ("-crf", "36", "16"),
            "webm": ("-crf", "48", "20"),
            "ogv": ("-q:v", "2", "10"),
            "wmv": ("-b:v", "500k", "8000k"),
            "mpg": ("-q:v", "15", "2"),
        }
        for target, (key, low, high) in expected.items():
            for quality, value in ((1, low), (100, high)):
                options = compression.video_options(target, quality)
                self.assertEqual(options[options.index(key) + 1], value)
        original = [
            "-map",
            "0:v:0",
            "-map",
            "0:a:0?",
            "-crf",
            "20",
            "-c:v",
            "libx264",
            "-b:a",
            "192k",
            "-f",
            "mp4",
        ]
        revised = compression.override_options(original, compression.video_options("mp4", 1))
        self.assertEqual(revised.count("-map"), 2)
        self.assertEqual(revised.count("-crf"), 1)
        self.assertEqual(revised.count("-b:a"), 1)
        self.assertEqual(revised[revised.index("-f") + 1], "mp4")
        self.assertEqual(original[original.index("-crf") + 1], "20")

    def test_unsupported_and_lossless_targets_keep_their_profile(self):
        for category, targets in (
            ("image", ("png", "tiff", "bmp", "ico", "icns")),
            ("audio", ("wav", "flac", "aiff", "alac", "ape", "wv")),
            ("video", ("gif", "mxf")),
            ("document", ("docx", "epub")),
            ("config", ("json", "yaml")),
            ("geo", ("gpkg", "shp")),
        ):
            for target in targets:
                self.assertFalse(compression.supported(category, target))
                self.assertIn("does not apply", compression.note(category, target, 20))
        for target in compression.IMAGE_TARGETS:
            self.assertEqual(compression.image_options(target, None), [])
        for target in compression.AUDIO_KBPS:
            self.assertIsNone(compression.audio_options(target, None))
        for target in compression.VIDEO_TARGETS:
            self.assertEqual(compression.video_options(target, None), [])
        self.assertIsNone(compression.note("audio", "mp3", None))

    def test_metadata_rejects_nonfinite_negative_and_malformed_values(self):
        for bad in ("nan", "inf", "-inf", 0, -2, None, "N/A", [], True, False, 1e100):
            result = compression.media_metadata(
                {
                    "format": {"duration": bad},
                    "streams": [{"codec_type": "audio", "duration": "4.25", "channels": 2}],
                }
            )
            self.assertEqual(result["duration"], 4.25)
            self.assertEqual(result["channels"], 2)
        self.assertEqual(
            compression.media_metadata({"format": {"duration": "nan"}, "streams": []}), {}
        )
        result = compression.media_metadata(
            {
                "format": {"duration": "8"},
                "streams": [
                    {
                        "codec_type": "video",
                        "width": 900,
                        "height": 900,
                        "disposition": {"attached_pic": 1},
                    },
                    {"codec_type": "video", "width": 320, "height": 240},
                    {"codec_type": "audio", "channels": 2},
                ],
            }
        )
        self.assertEqual(result, {"duration": 8.0, "width": 320, "height": 240, "channels": 2})
        self.assertEqual(
            compression.media_metadata(
                {
                    "streams": [
                        {"codec_type": "video", "width": True, "height": -2},
                        {"codec_type": "audio", "channels": 10**20},
                    ]
                }
            ),
            {},
        )

    def test_default_encoder_profiles_are_unchanged(self):
        audio_before = copy.deepcopy(convert.AUDIO)
        with tempfile.TemporaryDirectory(prefix="ultraconvert-quality-default-") as temporary:
            stage = Path(temporary)
            for target in convert.AUDIO:
                commands = []
                with patch.object(
                    convert, "probe", return_value={"streams": [{"codec_type": "audio"}]}
                ):
                    convert.media_convert(
                        stage / "input.wav",
                        stage / ("output." + target),
                        target,
                        stage,
                        commands.append,
                    )
                output_options = commands[0][commands[0].index("-vn") + 1 : -1]
                self.assertEqual(output_options, audio_before[target])
            for target, expected in (
                ("mp4", ("-crf", "20")),
                ("webm", ("-crf", "30")),
                ("ogv", ("-q:v", "7")),
                ("wmv", ("-b:v", "4M")),
                ("mpg", ("-q:v", "3")),
            ):
                commands = []
                with patch.object(
                    convert, "probe", return_value={"streams": [{"codec_type": "video"}]}
                ):
                    convert.media_convert(
                        stage / "input.mp4",
                        stage / ("output." + target),
                        target,
                        stage,
                        commands.append,
                    )
                key, value = expected
                self.assertEqual(commands[0][commands[0].index(key) + 1], value)
        self.assertEqual(convert.AUDIO, audio_before)

    def test_extraction_duration_only_uses_the_first_audio_track(self):
        stream = {"codec_type": "audio"}
        media = {
            "format": {"duration": "30", "format_name": "mov,mp4,m4a,3gp,3g2,mj2"},
            "streams": [
                {"codec_type": "video", "duration": "30"},
                stream,
                {"codec_type": "audio", "duration": "25"},
            ],
        }
        self.assertIsNone(compression.primary_audio_seconds({"streams": media["streams"][:1]}))
        self.assertIsNone(compression.primary_audio_seconds(media))
        for bad in ("nan", "inf", -1, True, 32, "N/A", []):
            stream["duration"] = bad
            self.assertIsNone(compression.primary_audio_seconds(media))
        stream["duration"] = "2.125"
        self.assertEqual(compression.primary_audio_seconds(media), 2.125)
        # Missing stream timing in an unrelated container must not let a tag
        # override the mapped track's duration.
        del stream["duration"]
        stream.update(start_time="3.5", tags={"DURATION": "00:00:09.250000000"})
        self.assertIsNone(compression.primary_audio_seconds(media))
        media["format"]["format_name"] = "matroska,webm"
        self.assertEqual(compression.primary_audio_seconds(media), 5.75)
        for bad in ("N/A", "0:01:00", "00:61:30", "00:00:01", "00:00:99", "00:00:09e2", None):
            stream["tags"]["DURATION"] = bad
            self.assertIsNone(compression.primary_audio_seconds(media))


class EstimateFailureTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="ultraconvert-estimate-errors-")
        self.source = Path(self.temporary.name) / "source.mp4"
        self.source.write_bytes(b"fixture")
        metadata = self.source.stat()
        self.info = {
            "path": str(self.source),
            "category": "video",
            "error": None,
            "duration": 20.0,
            "fingerprint": [
                metadata.st_dev,
                metadata.st_ino,
                metadata.st_size,
                metadata.st_mtime_ns,
            ],
        }
        convert.CANCEL.clear()

    def tearDown(self):
        convert.CANCEL.clear()
        self.temporary.cleanup()

    def test_invalid_duration_quality_or_changed_source_never_starts_encoding(self):
        with patch.object(convert, "media_convert") as encode:
            for duration in (None, 0, -1, True, "20", float("nan"), float("inf"), 1e13):
                with self.subTest(duration=duration), self.assertRaises(ValueError):
                    convert.estimate_video({**self.info, "duration": duration}, "mp4", 50)
            for quality in (-1, 0, 50.5, 101, True, "50"):
                with self.subTest(quality=quality), self.assertRaises(ValueError):
                    convert.estimate_video(self.info, "mp4", quality)
            self.source.write_bytes(b"changed source")
            with self.assertRaisesRegex(ValueError, "source changed"):
                convert.estimate_video(self.info, "mp4", 50)
            encode.assert_not_called()

    def test_failure_cancellation_and_changed_source_remove_all_samples(self):
        for scenario in (
            "timeout",
            "invalid-duration",
            "incomplete-picture",
            "cancel",
            "changed-source",
        ):
            with self.subTest(scenario=scenario):
                stages = []

                def sample(
                    source,
                    dest,
                    target,
                    stage,
                    execute,
                    quality,
                    interval,
                    *,
                    info,
                    video_settings,
                    stages=stages,
                    scenario=scenario,
                ):
                    stages.append(stage)
                    dest.write_bytes(b"temporary sample")
                    if scenario == "timeout":
                        raise TimeoutError("sample timed out")
                    if scenario == "cancel":
                        convert.CANCEL.set()
                    if scenario == "changed-source":
                        source.write_bytes(b"source was replaced")
                    if scenario == "incomplete-picture":
                        return [], {
                            "format": {"duration": 4},
                            "streams": [
                                {"codec_type": "video", "duration": 1},
                                {"codec_type": "audio", "duration": 4},
                            ],
                        }
                    return [], {
                        "format": {"duration": 0.1 if scenario == "invalid-duration" else 4.0}
                    }

                with (
                    patch.object(convert, "media_convert", side_effect=sample),
                    self.assertRaises((ValueError, TimeoutError, InterruptedError)),
                ):
                    convert.estimate_video(self.info, "mp4", 50)
                self.assertTrue(stages)
                self.assertTrue(all(not stage.exists() for stage in stages))
                convert.CANCEL.clear()

    def test_image_estimate_rejects_inapplicable_requests_before_encoding(self):
        image = {**self.info, "format": "png", "category": "image"}
        with patch.object(convert, "image_convert") as encode:
            for info, target, quality in (
                (self.info, "jpg", 50),
                (image, "png", 50),
                (image, "jpg", 50.5),
                (image, "heic", 0),
                (image, "avif", 101),
                (image, "jpeg", True),
                ({**image, "error": "damaged image"}, "webp", 75),
            ):
                with self.subTest(target=target, quality=quality), self.assertRaises(ValueError):
                    convert.estimate_image(info, target, quality)
            self.source.write_bytes(b"replacement")
            with self.assertRaisesRegex(ValueError, "source changed"):
                convert.estimate_image(image, "jpg", 60)
            encode.assert_not_called()

    def test_replaced_file_is_rejected_before_reading_or_decoding(self):
        fingerprint = ":".join(map(str, self.info["fingerprint"]))
        self.source.write_bytes(b"replacement")
        with patch.object(Path, "open") as read, patch.object(convert, "run") as engine:
            result = convert.inspect(self.source, expected_fingerprint=fingerprint)
        self.assertIn("source changed", result["error"])
        read.assert_not_called()
        engine.assert_not_called()

    def test_image_estimate_cleans_up_on_failure_or_change(self):
        for scenario, error in (
            ("timeout", TimeoutError),
            ("empty", ValueError),
            ("missing", ValueError),
            ("cancel", InterruptedError),
            ("changed", ValueError),
        ):
            with self.subTest(scenario=scenario):
                image = {**self.info, "format": "png", "category": "image"}
                stages = []

                def encode(
                    source, fmt, dest, target, stage, execute, quality, case=scenario, stages=stages
                ):
                    stages.append(stage)
                    if case != "missing":
                        dest.write_bytes(b"" if case == "empty" else b"partial result")
                    if case == "timeout":
                        execute(["magick", "identify", dest])
                    if case == "cancel":
                        convert.CANCEL.set()
                    if case == "changed":
                        source.write_bytes(b"changed during estimate")

                with (
                    patch.object(convert, "image_convert", side_effect=encode),
                    patch.object(convert, "run", side_effect=TimeoutError()) as run,
                    self.assertRaises(error),
                ):
                    convert.estimate_image(image, "webp", 75)
                if scenario == "timeout":
                    self.assertTrue(0 < run.call_args.kwargs["timeout"] <= 30)
                self.assertEqual(len(stages), 1)
                self.assertFalse(stages[0].exists())
                convert.CANCEL.clear()

    def test_image_estimate_has_one_deadline_for_the_encoder_and_validators(self):
        image = {**self.info, "format": "png", "category": "image"}

        def fake_encode(source, fmt, dest, target, stage, execute, quality):
            execute(["magick", source, dest])
            execute(["magick", "identify", dest])
            execute(["magick", "identify", dest])

        with (
            patch.object(convert, "image_convert", side_effect=fake_encode),
            patch.object(convert.time, "monotonic", side_effect=[10, 10, 38.5, 40]),
            patch.object(convert, "run") as run,
            self.assertRaisesRegex(TimeoutError, "Image size estimate timed out"),
        ):
            convert.estimate_image(image, "jpg", 75)
        self.assertEqual([call.kwargs["timeout"] for call in run.call_args_list], [30, 1.5])


class RealCompressionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory(prefix="ultraconvert-quality-real-")
        cls.work = Path(cls.temporary.name).resolve()
        cls.image = cls.work / "detailed.png"
        cls.audio = cls.work / "noise.wav"
        cls.video = cls.work / "motion.mp4"
        convert.CANCEL.clear()
        # Detailed, deterministic public synthetic image, rather than relying
        # on a photograph or a blank image with unrepresentative compression.
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=512x384:rate=1",
                "-frames:v",
                "1",
                cls.image,
            ]
        )
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "anoisesrc=color=pink:sample_rate=48000:duration=3:seed=42",
                "-ac",
                "2",
                cls.audio,
            ]
        )
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=320x240:rate=25:duration=2",
                "-f",
                "lavfi",
                "-i",
                "sine=frequency=440:sample_rate=48000:duration=2",
                "-c:v",
                "libx264",
                "-c:a",
                "aac",
                "-ac",
                "2",
                "-shortest",
                cls.video,
            ]
        )
        cls.originals = {
            path: hashlib.sha256(path.read_bytes()).hexdigest()
            for path in (cls.image, cls.audio, cls.video)
        }
        cls.infos = {path: convert.inspect(path) for path in cls.originals}
        for info in cls.infos.values():
            if info["error"]:
                raise AssertionError(info["error"])

    @classmethod
    def tearDownClass(cls):
        for path, digest in cls.originals.items():
            if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
                raise AssertionError("Quality conversion changed an original")
        cls.temporary.cleanup()

    def encode(self, source, target, quality):
        destination = Path(tempfile.mkdtemp(prefix="output-", dir=self.work))
        result = convert.convert_one(self.infos[source], target, destination, 0, quality=quality)
        self.assertTrue(result["success"], result["error"])
        self.assertEqual(result["quality"], quality)
        self.assertEqual(
            result["quality_applied"], compression.supported(self.infos[source]["category"], target)
        )
        output = next(Path(result["output"]).glob("*." + target))
        self.assertGreater(output.stat().st_size, 0)
        detected = convert.inspect(output)
        self.assertIsNone(detected["error"], detected["error"])
        return output, result, detected

    def test_advanced_portrait_video_profiles_are_playable_with_and_without_sound(self):
        source = self.work / "landscape.mp4"
        rotated = self.work / "display-matrix.mp4"
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=960x540:rate=50:duration=1",
                "-f",
                "lavfi",
                "-i",
                "sine=duration=1",
                "-c:v",
                "libx264",
                "-preset",
                "ultrafast",
                "-c:a",
                "aac",
                source,
            ]
        )
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-display_rotation",
                "90",
                "-i",
                source,
                "-c",
                "copy",
                rotated,
            ]
        )
        info = convert.inspect(rotated)
        for target in ("mp4", "mov", "m4v", "mkv"):
            for codec in ("hevc", "h264"):
                with self.subTest(codec=codec, target=target):
                    settings = compression.VideoSettings(
                        codec=codec,
                        size="480",
                        speed="veryfast",
                        fps="24",
                        audio="mute" if codec == "h264" else "aac",
                    )
                    destination = Path(tempfile.mkdtemp(dir=self.work))
                    result = convert.convert_one(
                        info, target, destination, 0, video_settings=settings
                    )
                    self.assertTrue(result["success"], result["error"])
                    path = next(Path(result["output"]).glob("*." + target))
                    streams = convert.probe(path)["streams"]
                    video = next(s for s in streams if s["codec_type"] == "video")
                    audio = [s["codec_name"] for s in streams if s["codec_type"] == "audio"]
                    self.assertEqual(audio, [] if settings.muted else ["aac"])
                    self.assertEqual(video["codec_name"], codec)
                    if target != "mkv" and codec == "hevc":
                        self.assertEqual(video["codec_tag_string"], "hvc1")
                    self.assertEqual((video["width"], video["height"]), (480, 854))
                    self.assertEqual(Fraction(video["avg_frame_rate"]), 24)
                    convert.run(["ffmpeg", "-v", "error", "-xerror", "-i", path, "-f", "null", "-"])

    def test_muted_estimate_uses_picture_timing_even_when_audio_runs_longer(self):
        source = self.work / "audio-tail.mkv"
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-i",
                self.video,
                "-i",
                self.audio,
                "-map",
                "0:v",
                "-map",
                "1:a",
                "-c",
                "copy",
                source,
            ]
        )
        info = convert.inspect(source)
        self.assertAlmostEqual(info["duration"], 3, delta=0.05)
        self.assertAlmostEqual(info["video_duration"], 2, delta=0.05)
        settings = compression.VideoSettings(audio="mute")
        expected = convert.estimate_video(info, "mp4", 55, video_settings=settings)
        self.assertAlmostEqual(expected["sample_seconds"], 2, delta=0.05)
        # Older WebM muxers may omit Matroska's per-track DURATION tag.
        del info["video_duration"]
        self.assertEqual(convert.estimate_video(info, "mp4", 55, video_settings=settings), expected)
        # Don't extrapolate a visibly incomplete scene across a longer file.
        info["duration"] = 13
        with self.assertRaisesRegex(ValueError, "sample could not"):
            convert.estimate_video(info, "mp4", 55, video_settings=settings)

    def test_advanced_profile_does_not_upscale_duplicate_frames_or_create_audio(self):
        silent = self.work / "silent.mp4"
        convert.run(["ffmpeg", "-v", "error", "-i", self.video, "-an", "-c:v", "copy", silent])
        profile = compression.VideoSettings(size="2160", fps="60", speed="slow")
        destination = Path(tempfile.mkdtemp(dir=self.work))
        info = convert.inspect(silent)
        result = convert.convert_one(
            info, "mp4", destination, 0, quality=60, video_settings=profile
        )
        self.assertTrue(result["success"], result["error"])
        output = next(Path(result["output"]).glob("*.mp4"))
        streams = convert.probe(output)["streams"]
        self.assertEqual(len(streams), 1)
        picture = streams[0]
        self.assertEqual((picture["width"], picture["height"]), (320, 240))
        self.assertEqual(Fraction(picture["avg_frame_rate"]), 25)
        self.assertEqual(picture["nb_frames"], "50")
        skipped = convert.convert_one(
            info, "mp4", destination, 0, skip_same=True, video_settings=profile
        )
        self.assertTrue(skipped["success"] and skipped["skipped"])
        self.assertNotIn("video_settings", skipped)

    def test_advanced_video_estimate_matches_export_without_affecting_other_categories(self):
        destination = Path(tempfile.mkdtemp(dir=self.work))
        plan = destination / "plan.json"
        plan.write_text(json.dumps({"audio": "mp3", "image": "webp", "video": "mp4"}))
        command = [
            sys.executable,
            ROOT / "src/convert.py",
            "--video-codec",
            "hevc",
            "--video-speed",
            "medium",
            "--video-size",
            "480",
            "--video-audio",
            "mute",
            "--video-fps",
            "24",
        ]
        estimate = json.loads(
            subprocess.check_output(
                [
                    *command,
                    "--estimate-video-size",
                    "--quality",
                    "58",
                    "--to",
                    "mp4",
                    "--",
                    self.video,
                ],
                text=True,
            )
        )
        records = subprocess.check_output(
            [
                *command,
                "--quality-video",
                "58",
                "--output",
                destination,
                "--plan",
                plan,
                "--jobs",
                "3",
                "--",
                self.image,
                self.audio,
                self.video,
            ],
            text=True,
        )
        results = json.loads(records.splitlines()[-1])["results"]
        self.assertEqual(len(results), 3)
        for result in results:
            self.assertTrue(result["success"], result["error"])
            if result["category"] != "video":
                self.assertNotIn("video_settings", result)
                continue
            self.assertEqual(
                result["video_settings"],
                {
                    "codec": "hevc",
                    "speed": "medium",
                    "size": "480",
                    "fps": "24",
                    "audio": "mute",
                },
            )
            self.assertIn("Sound was removed", " ".join(result["notes"]))
            self.assertNotIn("audio bitrate", " ".join(result["notes"]))
            output = next(Path(result["output"]).glob("*.mp4"))
            streams = convert.probe(output)["streams"]
            self.assertEqual([s["codec_name"] for s in streams], ["hevc"])
            self.assertAlmostEqual(
                estimate["estimated_bytes"] / output.stat().st_size, 1, delta=0.15
            )

    def test_cli_rejects_invalid_video_controls_before_writing(self):
        destination = self.work / "reject-video-args"
        plan = self.work / "audio-only.json"
        plan.write_text(json.dumps({"video": "mp3"}))
        for options in (
            ["--video-codec", "copy"],
            ["--video-speed", "fast -f null"],
            ["--video-size", "720,format=rgb24"],
            ["--video-fps", "0"],
            ["--video-audio", "copy"],
            ["--video-audio", "mute", "--to", "webm"],
            ["--video-size", "720", "--plan", plan],
            ["--video-codec", "hevc", "--inspect"],
            ["--video-codec", "hevc", "--estimate-image-size"],
        ):
            with self.subTest(options=options):
                process = subprocess.run(
                    [
                        sys.executable,
                        ROOT / "src/convert.py",
                        "--output",
                        destination,
                        *options,
                        "--",
                        self.video,
                    ],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(process.returncode, 2)
                self.assertTrue(
                    "Video settings require" in process.stderr or "invalid choice" in process.stderr
                )
                self.assertFalse(destination.exists())

    def test_inspection_exposes_existing_probe_metadata(self):
        image, audio, video = (self.infos[path] for path in (self.image, self.audio, self.video))
        self.assertEqual((image["width"], image["height"]), (512, 384))
        self.assertEqual((video["width"], video["height"]), (320, 240))
        self.assertAlmostEqual(audio["duration"], 3.0, delta=0.1)
        self.assertAlmostEqual(video["duration"], 2.0, delta=0.1)
        for source in self.originals:
            self.assertEqual(self.infos[source]["size_bytes"], source.stat().st_size)

    def test_short_aac_uses_packet_timing_without_an_extra_probe(self):
        # The raw bitrate estimate can be wrong with quiet/loud sections.
        clip = self.work / "variable-rate.aac"
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "aevalsrc=if(lt(t\\,0.8)\\,0\\,sin(440*2*PI*t)):s=44100:d=3",
                "-c:a",
                "aac",
                "-b:a",
                "192k",
                "-f",
                "adts",
                clip,
            ]
        )
        with patch.object(convert, "probe", wraps=convert.probe) as probe:
            info = convert.inspect(clip)
        self.assertIsNone(info["error"], info["error"])
        self.assertEqual(probe.call_count, 1)
        self.assertAlmostEqual(info["duration"], 3.0, delta=0.06)
        self.assertNotIn("packets", info)

    def test_misnamed_transport_stream_estimates_and_converts_to_mp4(self):
        mislabeled = self.work / "transport.mkv"
        convert.run(
            ["ffmpeg", "-v", "error", "-i", self.video, "-c", "copy", "-f", "mpegts", mislabeled]
        )
        digest = hashlib.sha256(mislabeled.read_bytes()).hexdigest()
        info = convert.inspect(mislabeled)
        self.assertEqual(info["format"], "ts")
        with patch.object(convert, "probe", wraps=convert.probe) as probe:
            low = convert.estimate_video(info, "mp4", 10)
            self.assertEqual(probe.call_count, 1, "One validation probe per sample")
        high = convert.estimate_video(info, "mp4", 90)
        self.assertGreater(high["estimated_bytes"], low["estimated_bytes"])
        self.assertAlmostEqual(high["sample_seconds"], info["duration"], delta=0.2)
        batch = self.work / "transport-output"
        batch.mkdir()
        result = convert.convert_one(info, "mp4", batch, 0, quality=90)
        self.assertTrue(result["success"], result["error"])
        output = next(Path(result["output"]).glob("*.mp4"))
        self.assertAlmostEqual(
            high["estimated_bytes"], output.stat().st_size, delta=output.stat().st_size * 0.15
        )
        self.assertEqual(hashlib.sha256(mislabeled.read_bytes()).hexdigest(), digest)

    def test_short_avi_and_flv_estimates_retain_the_first_keyframe(self):
        for fmt in ("avi", "flv"):
            with self.subTest(fmt=fmt):
                path = self.work / f"short.{fmt}"
                convert.run(["ffmpeg", "-v", "error", "-i", self.video, "-c", "copy", path])
                self.infos[path] = convert.inspect(path)
                estimate = convert.estimate_video(self.infos[path], "mp4", 75)
                actual, _, _ = self.encode(path, "mp4", 75)
                self.assertEqual(estimate["estimated_bytes"], actual.stat().st_size)

    def test_long_mislabeled_transport_stream_estimates_between_keyframes(self):
        path = self.work / "long-transport.mkv"
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=160x128:rate=25:duration=30",
                "-f",
                "lavfi",
                "-i",
                "anoisesrc=sample_rate=48000:duration=30:seed=42",
                "-c:v",
                "libx264",
                "-g",
                "250",
                "-c:a",
                "aac",
                "-ac",
                "2",
                "-f",
                "mpegts",
                path,
            ]
        )
        info = self.infos[path] = convert.inspect(path)
        self.assertEqual(info["format"], "ts")
        with patch.object(convert, "probe", wraps=convert.probe) as probe:
            estimate = convert.estimate_video(info, "mp4", 75)
            self.assertEqual(probe.call_count, 3)
        actual, _, _ = self.encode(path, "mp4", 75)
        self.assertAlmostEqual(estimate["sample_seconds"], 12, delta=0.2)
        self.assertAlmostEqual(
            estimate["estimated_bytes"], actual.stat().st_size, delta=actual.stat().st_size * 0.12
        )

    def test_audio_estimate_tracks_extracted_audio_instead_of_the_video_length(self):
        for fmt in ("mp4", "mkv"):
            with self.subTest(fmt=fmt):
                path = self.work / f"offset.{fmt}"
                convert.run(
                    [
                        "ffmpeg",
                        "-v",
                        "error",
                        "-i",
                        self.video,
                        "-itsoffset",
                        "0.5",
                        "-t",
                        "0.8",
                        "-i",
                        self.audio,
                        "-map",
                        "0:v:0",
                        "-map",
                        "1:a:0",
                        "-map",
                        "0:a:0",
                        "-c:v",
                        "copy",
                        "-c:a",
                        "aac",
                        path,
                    ]
                )
                with patch.object(convert, "probe", wraps=convert.probe) as probe:
                    info = self.infos[path] = convert.inspect(path)
                    self.assertEqual(probe.call_count, 1)
                self.assertAlmostEqual(info["duration"], 2, delta=0.05)
                self.assertAlmostEqual(info["audio_duration"], 0.8, delta=0.05)
                actual, _, _ = self.encode(path, "mp3", 75)
                expected = info["audio_duration"] * compression.audio_bitrate("mp3", 75) * 125
                self.assertAlmostEqual(actual.stat().st_size, expected, delta=expected * 0.15)

    def test_live_ffmpeg_progress_reports_encoded_time_before_exit(self):
        observed = []
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-progress",
                "pipe:1",
                "-stats_period",
                "0.2",
                "-re",
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=64x64:rate=25:duration=1.2",
                "-f",
                "null",
                "-",
            ],
            timeout=10,
            progress=observed.append,
        )
        self.assertTrue(any(0 < seconds < 1.2 for seconds in observed), observed)

    def test_long_video_cli_samples_three_scenes_and_keeps_json_without_progress(self):
        source = self.work / "long-silent.mp4"
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-stream_loop",
                "7",
                "-i",
                self.video,
                "-t",
                "14",
                "-an",
                "-c:v",
                "copy",
                source,
            ]
        )
        original = hashlib.sha256(source.read_bytes()).hexdigest()
        self.assertIsNone(convert.inspect(source)["audio_duration"])
        command = [
            sys.executable,
            ROOT / "src/convert.py",
            "--estimate-video-size",
            "--to",
            "mp4",
            "--quality",
            "50",
        ]
        output = subprocess.check_output([*command, "--progress", "--", source], text=True)
        records = [json.loads(line) for line in output.splitlines()]
        self.assertEqual(
            records[:-1],
            [{"event": "estimating", "sample": index, "total": 3} for index in (1, 2, 3)],
        )
        self.assertAlmostEqual(records[-1]["sample_seconds"], 12, delta=0.3)
        self.assertGreater(records[-1]["estimated_bytes"], 0)
        plain = json.loads(subprocess.check_output([*command, "--", source], text=True))
        self.assertEqual(plain, records[-1])
        self.assertEqual(hashlib.sha256(source.read_bytes()).hexdigest(), original)

    def test_default_estimate_uses_export_profile_without_a_quality_override(self):
        for path, mode, target, options in [
            (self.image, "--estimate-image-size", "webp", []),
            (self.video, "--estimate-video-size", "mp4", []),
            (
                self.video,
                "--estimate-video-size",
                "mov",
                ["--video-audio", "mute", "--video-size", "480"],
            ),
        ]:
            with self.subTest(target=target):
                common = [sys.executable, ROOT / "src/convert.py"]
                args = ["--to", target, *options, "--", path]
                estimate = json.loads(subprocess.check_output([*common, mode, *args]))
                destination = Path(tempfile.mkdtemp(dir=self.work))
                report = json.loads(
                    subprocess.check_output([*common, "--output", destination, *args]).splitlines()[
                        -1
                    ]
                )
                self.assertEqual(report["success"], 1)
                actual = next(destination.rglob("*." + target)).stat().st_size
                self.assertGreater(actual, 0)
                if target == "webp":
                    self.assertEqual(estimate["estimated_bytes"], actual)
                else:
                    self.assertAlmostEqual(estimate["estimated_bytes"] / actual, 1, delta=0.12)

    def test_real_image_quality_changes_output_without_resizing(self):
        for target in ("jpg", "jpeg", "webp", "avif", "heic"):
            with self.subTest(target=target):
                low, _, low_info = self.encode(self.image, target, 10)
                high, _, high_info = self.encode(self.image, target, 95)
                self.assertGreater(high.stat().st_size, low.stat().st_size)
                for info in (low_info, high_info):
                    self.assertEqual((info["width"], info["height"]), (512, 384))

    def test_image_estimates_match_real_exports_and_size_only_mode_saves_nothing(self):
        before = set(self.work.iterdir())
        estimates = {}
        for target in sorted(compression.IMAGE_TARGETS):
            estimates[target] = convert.estimate_image(self.infos[self.image], target, 75)
            self.assertEqual(set(self.work.iterdir()), before)
        for target, measured in estimates.items():
            with self.subTest(target=target):
                actual, _, _ = self.encode(self.image, target, 75)
                self.assertEqual(measured["output_count"], 1)
                self.assertAlmostEqual(
                    measured["estimated_bytes"],
                    actual.stat().st_size,
                    delta=actual.stat().st_size * 0.01,
                )

    def test_image_estimate_cli_totals_numbered_outputs_and_supports_path_syntax(self):
        source = self.work / "collection [é] 100%.tiff"
        fixture = self.work / "two-pages.tiff"
        convert.run(["magick", self.image, self.image, fixture])
        fixture.rename(source)
        original = hashlib.sha256(source.read_bytes()).digest()
        info = convert.inspect(source)
        fingerprint = ":".join(map(str, info["fingerprint"]))
        output = self.work / "must-not-be-created"
        result = subprocess.check_output(
            [
                sys.executable,
                ROOT / "src/convert.py",
                "--estimate-image-size",
                "--progress",
                "--to",
                "jpg",
                "--quality",
                "90",
                f"--source-fingerprint={fingerprint}",
                "--output",
                output,
                "--",
                source,
            ],
            text=True,
        )
        estimate = json.loads(result)
        self.assertFalse(output.exists())
        self.assertEqual(hashlib.sha256(source.read_bytes()).digest(), original)
        output.mkdir()
        converted = convert.convert_one(info, "jpg", output, 0, quality=90)
        self.assertTrue(converted["success"], converted["error"])
        actual = list(Path(converted["output"]).glob("*.jpg"))
        self.assertEqual(len(actual), 2)
        self.assertEqual(
            estimate, {"estimated_bytes": sum(p.stat().st_size for p in actual), "output_count": 2}
        )

    def test_both_estimate_modes_reject_stale_inspections_and_ambiguous_arguments(self):
        for source, mode, target in (
            (self.image, "--estimate-image-size", "webp"),
            (self.video, "--estimate-video-size", "mp4"),
        ):
            with self.subTest(mode=mode):
                fingerprint = self.infos[source]["fingerprint"].copy()
                fingerprint[-1] += 1
                command = [
                    sys.executable,
                    ROOT / "src/convert.py",
                    mode,
                    "--to",
                    target,
                    "--quality",
                    "75",
                ]
                stale = subprocess.run(
                    [
                        *command,
                        "--source-fingerprint",
                        ":".join(map(str, fingerprint)),
                        "--",
                        source,
                    ],
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(stale.returncode, 1)
                self.assertIn("source changed", json.loads(stale.stdout)["error"])
                for invalid in (["--inspect", "--", source], ["--", source, source]):
                    bad = subprocess.run([*command, *invalid], capture_output=True, text=True)
                    self.assertEqual(bad.returncode, 2)

    def test_real_audio_quality_changes_each_encoder_bitrate(self):
        for target in compression.AUDIO_KBPS:
            with self.subTest(target=target):
                low, low_result, _ = self.encode(self.audio, target, 1)
                high, high_result, _ = self.encode(self.audio, target, 100)
                self.assertGreater(high.stat().st_size, low.stat().st_size)
                for result, quality in ((low_result, 1), (high_result, 100)):
                    command = result["commands"][0]["command"]
                    self.assertEqual(
                        command[command.index("-b:a") + 1],
                        f"{compression.audio_bitrate(target, quality)}k",
                    )

    def test_low_sample_rate_mono_voice_uses_real_quality_at_both_endpoints(self):
        source = self.work / "voice-8khz.wav"
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "anoisesrc=color=pink:sample_rate=8000:duration=2:seed=42",
                source,
            ]
        )
        original = hashlib.sha256(source.read_bytes()).hexdigest()
        self.infos[source] = convert.inspect(source)
        for target in compression.AUDIO_KBPS:
            with self.subTest(target=target):
                low, _, _ = self.encode(source, target, 1)
                high, _, _ = self.encode(source, target, 100)
                self.assertGreater(high.stat().st_size, low.stat().st_size)
                for output in (low, high):
                    audio = next(
                        stream
                        for stream in convert.probe(output)["streams"]
                        if stream["codec_type"] == "audio"
                    )
                    self.assertEqual((audio["sample_rate"], audio["channels"]), ("48000", 1))
        self.assertEqual(hashlib.sha256(source.read_bytes()).hexdigest(), original)

    def test_tiny_audio_retains_actual_duration_and_size_without_estimate_claims(self):
        source = self.work / "tiny.wav"
        convert.run(
            [
                "ffmpeg",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "sine=frequency=440:sample_rate=48000:duration=0.01",
                source,
            ]
        )
        original = source.read_bytes()
        self.infos[source] = convert.inspect(source)
        self.assertAlmostEqual(self.infos[source]["duration"], 0.01, delta=0.001)
        for target in ("mp3", "aac", "opus"):
            output, _, info = self.encode(source, target, 50)
            self.assertGreater(info["duration"], 0)
            self.assertEqual(info["size_bytes"], output.stat().st_size)
            self.assertNotIn("estimated_size", info)
        self.assertEqual(source.read_bytes(), original)

    def test_real_video_quality_changes_all_supported_encoder_families(self):
        for target in ("mp4", "webm", "ogv", "wmv", "mpg"):
            with self.subTest(target=target):
                low, _, low_info = self.encode(self.video, target, 1)
                high, _, high_info = self.encode(self.video, target, 100)
                self.assertGreater(high.stat().st_size, low.stat().st_size)
                for info in (low_info, high_info):
                    self.assertEqual((info["width"], info["height"]), (320, 240))

    def test_custom_video_quality_keeps_every_other_container_readable(self):
        for target in (
            "mov",
            "mkv",
            "avi",
            "m4v",
            "3gp",
            "flv",
            "ts",
            "mts",
            "m2ts",
            "mpeg",
            "vob",
        ):
            with self.subTest(target=target):
                _, result, info = self.encode(self.video, target, 42)
                self.assertTrue(result["quality_applied"])
                self.assertEqual((info["width"], info["height"]), (320, 240))

    def test_parallel_quality_jobs_do_not_leak_into_each_other_or_defaults(self):
        original_profile = copy.deepcopy(convert.AUDIO["mp3"])
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            outputs = list(
                pool.map(lambda quality: self.encode(self.audio, "mp3", quality), (1, 100))
            )
        self.assertLess(outputs[0][0].stat().st_size, outputs[1][0].stat().st_size)
        self.assertEqual(convert.AUDIO["mp3"], original_profile)
        destination = Path(tempfile.mkdtemp(prefix="default-", dir=self.work))
        result = convert.convert_one(self.infos[self.audio], "mp3", destination, 0)
        self.assertTrue(result["success"], result["error"])
        self.assertNotIn("quality", result)
        command = result["commands"][0]["command"]
        self.assertEqual(command[command.index("-q:a") + 1], "2")
        self.assertNotIn("-b:a", command)

    def test_quality_on_lossless_output_is_explicitly_ignored(self):
        _, result, _ = self.encode(self.audio, "flac", 1)
        self.assertIn("does not apply", result["notes"][-1])
        self.assertNotIn("-b:a", result["commands"][0]["command"])

    def test_skip_same_does_not_reencode_a_lossy_file_to_change_quality(self):
        output, _, info = self.encode(self.audio, "mp3", 50)
        original = output.read_bytes()
        with patch.object(
            convert, "media_convert", side_effect=AssertionError("Must not re-encode")
        ):
            result = convert.convert_one(info, "mp3", output.parent, 1, skip_same=True, quality=100)
        self.assertTrue(result["success"] and result["skipped"])
        self.assertFalse(result["quality_applied"])
        self.assertIsNone(result["output"])
        self.assertIn("without re-encoding", result["notes"][0])
        self.assertEqual(output.read_bytes(), original)

    def test_quality_does_not_bypass_source_change_protection(self):
        source = self.work / "changed-source.wav"
        source.write_bytes(self.audio.read_bytes())
        info = convert.inspect(source)
        with source.open("ab") as changed:
            changed.write(b"changed")
        with patch.object(
            convert, "media_convert", side_effect=AssertionError("Must not encode changed source")
        ):
            result = convert.convert_one(info, "mp3", self.work, 0, quality=80)
        self.assertFalse(result["success"])
        self.assertIn("changed after recognition", result["error"])
        self.assertIsNone(result["output"])

    def test_cli_category_settings_override_global_using_source_category(self):
        destination = Path(tempfile.mkdtemp(prefix="cli-", dir=self.work))
        plan = destination / "plan.json"
        plan.write_text(json.dumps({"audio": "mp3", "image": "jpg", "video": "mp3"}))
        process = subprocess.run(
            [
                sys.executable,
                str(ROOT / "src/convert.py"),
                "--output",
                str(destination),
                "--plan",
                str(plan),
                "--quality",
                "50",
                "--quality-image",
                "12",
                "--quality-audio",
                "24",
                "--quality-video",
                "92",
                "--jobs",
                "3",
                "--",
                str(self.image),
                str(self.audio),
                str(self.video),
            ],
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(process.returncode, 0, process.stderr)
        report = json.loads(process.stdout.splitlines()[-1])
        self.assertEqual((report["success"], report["failed"]), (3, 0))
        expected = {"image": 12, "audio": 24, "video": 92}
        self.assertEqual(
            {result["category"]: result["quality"] for result in report["results"]}, expected
        )
        self.assertTrue(all(result["quality_applied"] for result in report["results"]))

    def test_cli_invalid_quality_rejected_before_creating_any_output(self):
        destination = self.work / "must-not-exist"
        for flag in ("--quality", "--quality-image", "--quality-audio", "--quality-video"):
            for quality in ("0", "101", "1.5", "-1"):
                process = subprocess.run(
                    [
                        sys.executable,
                        str(ROOT / "src/convert.py"),
                        "--output",
                        str(destination),
                        "--to",
                        "mp3",
                        flag,
                        quality,
                        "--",
                        str(self.audio),
                    ],
                    text=True,
                    capture_output=True,
                    check=False,
                )
                self.assertEqual(process.returncode, 2)
                self.assertFalse(destination.exists())

    def test_cli_global_quality_is_fallback_and_unsupported_targets_are_explicit(self):
        destination = Path(tempfile.mkdtemp(prefix="fallback-", dir=self.work))
        config = destination / "example.json"
        config.write_text('{"keep":true}')
        plan = destination / "plan.json"
        plan.write_text(json.dumps({"audio": "mp3", "image": "jpg", "config": "yaml"}))
        process = subprocess.run(
            [
                sys.executable,
                str(ROOT / "src/convert.py"),
                "--output",
                str(destination),
                "--plan",
                str(plan),
                "--quality",
                "60",
                "--quality-image",
                "15",
                "--",
                str(self.image),
                str(self.audio),
                str(config),
            ],
            text=True,
            capture_output=True,
            check=False,
        )
        self.assertEqual(process.returncode, 0, process.stderr)
        results = {
            result["category"]: result
            for result in json.loads(process.stdout.splitlines()[-1])["results"]
        }
        self.assertEqual(
            {category: result["quality"] for category, result in results.items()},
            {"image": 15, "audio": 60, "config": 60},
        )
        self.assertTrue(results["image"]["quality_applied"] and results["audio"]["quality_applied"])
        self.assertFalse(results["config"]["quality_applied"])
        self.assertIn("does not apply", results["config"]["notes"][-1])
        self.assertEqual(config.read_text(), '{"keep":true}')


if __name__ == "__main__":
    unittest.main()
