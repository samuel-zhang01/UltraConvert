"""Optional lossy encoding profiles. Omitted quality keeps existing defaults.

The slider is an integer from 1 (smaller) to 100 (higher quality), not a
percentage of the original file's size. Profiles use the encoders' native
quality or target-bitrate controls; a result is never promised a fixed size.
"""

import math
import re
from dataclasses import dataclass

IMAGE_TARGETS = frozenset({"jpg", "jpeg", "webp", "avif", "heic"})
AUDIO_KBPS = {
    "mp3": (64, 96, 128, 160, 192, 256, 320),
    "aac": (48, 64, 96, 128, 160, 192, 256, 320),
    "m4a": (48, 64, 96, 128, 160, 192, 256, 320),
    "wma": (48, 64, 96, 128, 160, 192, 256, 320),
    "opus": (24, 32, 48, 64, 96, 128, 160, 192, 256),
    "ogg": (64, 80, 96, 112, 128, 160, 192),
}
H264_TARGETS = frozenset({"mp4", "mov", "mkv", "avi", "m4v", "3gp", "flv", "ts", "mts", "m2ts"})
VIDEO_TARGETS = H264_TARGETS | {"webm", "ogv", "wmv", "mpg", "mpeg", "vob"}


# Limit overrides to containers where the H.264/HEVC + optional AAC pair is
# supported. No free-form ffmpeg options, codec names, paths or expressions.
ADVANCED_CONTAINERS = frozenset({"mp4", "mov", "m4v", "mkv"})
VIDEO_BOUNDS = {"480": 854, "720": 1280, "1080": 1920, "1440": 2560, "2160": 3840}
VIDEO_CHOICES = {
    "codec": ("h264", "hevc"),
    "size": tuple(VIDEO_BOUNDS),
    "speed": ("veryfast", "fast", "medium", "slow"),
    "fps": ("24", "25", "30", "50", "60"),
    "audio": ("aac", "mute"),
}
VIDEO_TARGET_ERROR = "Video settings require MP4, MOV, MKV or M4V."


@dataclass(frozen=True, slots=True)
class VideoSettings:
    """One immutable set of user choices shared by the sampler and exporter."""

    codec: str = "h264"
    size: str | None = None
    speed: str = "fast"
    fps: str | None = None
    audio: str = "aac"

    def __post_init__(self):
        for key, choices in VIDEO_CHOICES.items():
            value = getattr(self, key)
            if value is None and key in ("size", "fps"):
                continue
            if type(value) is not str or value not in choices:
                raise ValueError(f"Unsupported video {key} setting")

    @property
    def muted(self):
        return self.audio == "mute"

    def options(self, target, args):
        if target not in ADVANCED_CONTAINERS:
            raise ValueError(VIDEO_TARGET_ERROR)
        overrides = ["-preset", self.speed]
        if self.codec == "hevc":
            # x265's default pool can use all CPUs, even when ffmpeg's own
            # worker count is limited. Keep parallel batches predictable.
            overrides += [
                "-c:v",
                "libx265",
                "-x265-params",
                "pools=none:frame-threads=2:log-level=error",
            ]
            if target != "mkv":
                overrides += ["-tag:v", "hvc1"]
        if self.size:
            # Evaluate after autorotation. Flip the bounding box for portrait,
            # never upscale either dimension, and keep 4:2:0 sizes even.
            short, long = self.size, VIDEO_BOUNDS[self.size]
            scale_filter = (
                f"scale=w='min(iw,if(gte(iw,ih),{long},{short}))':"
                f"h='min(ih,if(gte(iw,ih),{short},{long}))':"
                "force_original_aspect_ratio=decrease:force_divisible_by=2,format=yuv420p"
            )
            overrides += ["-vf", scale_filter]
        if self.fps:
            # -r can duplicate frames when the input is slower than the cap.
            overrides += ["-fpsmax:v", self.fps]
        result = override_options(args, overrides)
        if self.muted:
            result = [
                token
                for key, value in zip(result[::2], result[1::2], strict=True)
                if key not in ("-c:a", "-b:a", "-ar") and (key, value) != ("-map", "0:a:0?")
                for token in (key, value)
            ]
            result += ["-an"]
        return result

    def verify(self, media):
        """Fail closed on an unexpected codec, image size, rate or audio track."""
        error = "The output does not match the selected video settings. No file was saved."
        streams = media.get("streams", [])
        picture = next((s for s in streams if s.get("codec_type") == "video"), {})
        if picture.get("codec_name") != self.codec:
            raise ValueError(error)
        if any(
            s.get("codec_type") == "audio" and (self.muted or s.get("codec_name") != self.audio)
            for s in streams
        ):
            raise ValueError(error)
        if self.size:
            dims = [picture.get("width"), picture.get("height")]
            if any(type(n) is not int or n <= 0 or n % 2 for n in dims):
                raise ValueError(error)
            if max(dims) > VIDEO_BOUNDS[self.size] or min(dims) > int(self.size):
                raise ValueError(error)
        if self.fps:
            # Containers with coarse timestamp precision can round the last
            # frame. Only use a known average here, never r_frame_rate (a guess).
            rate = picture.get("avg_frame_rate", "")
            if isinstance(rate, str) and re.fullmatch(r"[0-9]{1,12}/[0-9]{1,12}", rate):
                numerator, denominator = map(int, rate.split("/"))
                if denominator and numerator / denominator > int(self.fps) + 0.1:
                    raise ValueError(error)


def validate_quality(value):
    if value is not None and (type(value) is not int or not 1 <= value <= 100):
        raise ValueError("Quality must be a whole number from 1 to 100")
    return value


def supported(category, target):
    if category == "image":
        return target in IMAGE_TARGETS
    if category == "audio":
        return target in AUDIO_KBPS
    if category == "video":
        return target in VIDEO_TARGETS or target in AUDIO_KBPS
    return False


def scale(quality, low, high):
    """Integer interpolation, rounded consistently without floating point.

    For descending scales, round the positive distance first. Swift clients
    can mirror this exact formula; endpoints are always inclusive.
    """
    validate_quality(quality)
    if quality is None:
        raise ValueError("A quality value is required")
    distance = ((quality - 1) * abs(high - low) + 49) // 99
    return low + distance if high >= low else low - distance


def audio_bitrate(target, quality):
    validate_quality(quality)
    values = AUDIO_KBPS.get(target)
    if values is None or quality is None:
        return None
    return values[scale(quality, 0, len(values) - 1)]


def image_options(target, quality):
    validate_quality(quality)
    if quality is None or target not in IMAGE_TARGETS:
        return []
    options = ["-quality", str(quality)]
    if target == "webp":
        # ImageMagick otherwise changes quality=100 into lossless mode.
        options += ["-define", "webp:lossless=false"]
    return options


def audio_options(target, quality):
    """Return a complete custom audio profile or None for the existing profile."""
    bitrate = audio_bitrate(target, quality)
    if bitrate is None:
        return None
    codec = {"mp3": "libmp3lame", "opus": "libopus", "ogg": "libvorbis", "wma": "wmav2"}.get(
        target, "aac"
    )
    # A fixed supported rate avoids silent bitrate caps on 8/16 kHz voice notes.
    # Output channel layout depends on the target format.
    options = ["-c:a", codec, "-b:a", f"{bitrate}k", "-ar", "48000"]
    if target == "aac":
        options += ["-f", "adts"]
    elif target == "m4a":
        options += ["-f", "ipod"]
    elif target == "wma":
        options += ["-f", "asf"]
    return options


def video_options(target, quality):
    """Overrides for the existing video profile; GIF/MXF stay fixed profiles."""
    validate_quality(quality)
    if quality is None or target not in VIDEO_TARGETS:
        return []
    if target in H264_TARGETS:
        return [
            "-crf",
            str(scale(quality, 36, 16)),
            "-b:a",
            f"{audio_bitrate('aac', quality)}k",
            "-ar",
            "48000",
        ]
    if target == "webm":
        return [
            "-crf",
            str(scale(quality, 48, 20)),
            "-b:v",
            "0",
            "-b:a",
            f"{audio_bitrate('opus', quality)}k",
            "-ar",
            "48000",
        ]
    if target == "ogv":
        return [
            "-q:v",
            str(scale(quality, 2, 10)),
            "-b:a",
            f"{audio_bitrate('ogg', quality)}k",
            "-ar",
            "48000",
        ]
    if target == "wmv":
        return [
            "-b:v",
            f"{scale(quality, 500, 8000)}k",
            "-b:a",
            f"{audio_bitrate('wma', quality)}k",
            "-ar",
            "48000",
        ]
    rates = (64, 96, 128, 160, 192, 256, 320, 384)
    return [
        "-q:v",
        str(scale(quality, 15, 2)),
        "-b:a",
        f"{rates[scale(quality, 0, len(rates) - 1)]}k",
    ]


def override_options(options, overrides):
    """Replace named output controls, retaining profile-specific muxer flags."""
    if not overrides:
        return options
    keys = set(overrides[::2])
    result = []
    for key, value in zip(options[::2], options[1::2], strict=True):
        if key not in keys:
            result.extend((key, value))
    return result + overrides


def note(category, target, quality, *, muted=False):
    validate_quality(quality)
    if quality is None:
        return None
    if not supported(category, target):
        return f"Custom quality does not apply to {target.upper()}; its standard profile is used."
    if target in AUDIO_KBPS and category in ("audio", "video"):
        return f"Custom quality {quality}/100 uses a {audio_bitrate(target, quality)} kbps target audio bitrate at 48 kHz using the output format's channel layout. Actual size varies with content and container overhead. Higher quality cannot restore source detail."
    if category == "video" and not muted:
        return f"Custom quality {quality}/100 uses the codec's video quality and audio bitrate controls. Audio uses 48 kHz. Output size depends on the content; higher quality cannot restore source detail."
    return f"Custom quality {quality}/100 uses the codec's quality controls. Output size depends on the content; 100 does not restore source detail or guarantee lossless output."


def _seconds(raw):
    if type(raw) not in (str, int, float):
        return None
    try:
        value = float(raw)
    except ValueError, TypeError, OverflowError:
        return None
    return value if math.isfinite(value) and 0 < value <= 1e12 else None


def primary_audio_seconds(media):
    """Length of the mapped 0:a:0 track, which may end before the movie does."""
    stream = next((s for s in media.get("streams", []) if s.get("codec_type") == "audio"), None)
    return stream_seconds(media, stream) if stream else None


def stream_seconds(media, stream):
    """Mapped track duration without falling back to another stream's length."""
    container = media.get("format", {})
    seconds = _seconds(stream.get("duration"))
    if seconds is None and container.get("format_name", "").split(",")[0] in ("matroska", "webm"):
        # FFmpeg's Matroska muxer stores the ending timestamp in DURATION.
        # An offset before the first packet isn't part of the extracted track.
        end = stream.get("tags", {}).get("DURATION")
        if not isinstance(end, str) or not re.fullmatch(
            r"[0-9]{1,9}:[0-5][0-9]:[0-5][0-9](?:\.[0-9]{1,9})?", end
        ):
            return None
        hours, minutes, seconds_text = end.split(":")
        timestamp = int(hours) * 3600 + int(minutes) * 60 + float(seconds_text)
        start = stream.get("start_time", 0)
        if type(start) not in (str, int, float):
            return None
        try:
            seconds = _seconds(timestamp - float(start))
        except ValueError, TypeError, OverflowError:
            return None
    movie = _seconds(container.get("duration"))
    if seconds and movie and seconds > movie + 0.5:
        return None
    return seconds


def media_metadata(media):
    """Use the existing guarded FFprobe result; never launch a second probe."""
    result = {}
    streams = media.get("streams", [])
    for item in (media.get("format", {}), *streams):
        if duration := _seconds(item.get("duration")):
            result["duration"] = duration
            break
    for stream in streams:
        if stream.get("codec_type") == "video" and not stream.get("disposition", {}).get(
            "attached_pic"
        ):
            for key in ("width", "height"):
                value = stream.get(key)
                if type(value) is int and 0 < value <= 1_000_000:
                    result[key] = value
            break
    for stream in streams:
        if stream.get("codec_type") == "audio":
            channels = stream.get("channels")
            if type(channels) is int and 0 < channels <= 1024:
                result["channels"] = channels
            break
    return result
