"""Segment text, package audio, and verify M4B playback."""
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

RATE = 24000


def command(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def probe(path, *flags):
    result = command("ffprobe", "-v", "error", *flags, "-of", "json", str(path),
                     capture_output=True, text=True)
    return json.loads(result.stdout)


def samples(path):
    streams = probe(path, "-select_streams", "a:0",
                    "-show_entries", "stream=codec_name,channels,sample_rate,duration_ts,time_base")["streams"]
    audio = streams[0]
    if (audio["codec_name"] != "flac" or audio["channels"] != 1
            or audio["sample_rate"] != str(RATE) or audio["time_base"] != f"1/{RATE}"):
        raise ValueError(f"Expected mono {RATE} Hz FLAC in {path}")
    return int(audio["duration_ts"])


def chunks(text, limit=2100):
    sections = re.split(r'(?<=[。！？；.!?])(?=[^”’」》])|(?<=\n)', text.strip())
    current = ""
    for section in sections:
        if len(current + section) > limit and current.strip():
            yield current.strip()
            current = ""
        while len(section) > limit:
            cut = max(section.rfind(mark, limit // 2, limit) for mark in (" ", "，", "、", "：", ",", ":"))
            cut = limit if cut < 0 else cut + 1
            if section[:cut].strip():
                yield section[:cut].strip()
            section = section[cut:]
        current += section
    if current.strip():
        yield current.strip()


def escape_tag(value):
    return re.sub(r'[\\=;#]', lambda match: "\\" + match[0], " ".join(value.splitlines()))


def validate(path, expected=None, decode=False):
    info = probe(path, "-show_streams", "-show_chapters", "-show_format")
    length = float(info["format"]["duration"])
    chapters = info.get("chapters", [])
    sound = [stream for stream in info["streams"] if stream["codec_type"] == "audio"]
    if len(sound) != 1 or length <= 0 or not chapters:
        raise ValueError("Expected one playable audio track and a chapter table")
    if expected is not None and len(chapters) != len(expected):
        raise ValueError("Packaged chapter count differs from the manifest")
    prev = 0.0
    for i, chapter in enumerate(chapters):
        start, end = float(chapter["start_time"]), float(chapter["end_time"])
        title = chapter.get("tags", {}).get("title")
        if not title or start >= end or abs(start - prev) > 0.1:
            raise ValueError(f"Invalid title or time range for chapter {i+1}")
        if expected is not None:
            name, first, last = expected[i]
            if title != name or abs(start - first / RATE) > 0.05 or abs(end - last / RATE) > 0.05:
                raise ValueError(f"Packaged chapter differs from manifest: {name}")
        prev = end
    if abs(length - prev) > 0.1:
        raise ValueError("Chapter table does not cover the audio duration")
    for proportion in (0.1, 0.5, 0.9):
        result = command(
            "ffmpeg", "-nostdin", "-v", "error", "-xerror", "-ss", f"{length * proportion:.5f}",
            "-i", str(path), "-t", f"{min(0.5, length / 20):.5f}", "-map", "0:a:0",
            "-f", "s16le", "pipe:1", capture_output=True
        )
        if not result.stdout:
            raise ValueError(f"No audio decoded after seeking to {proportion:.0%}")
    if decode:
        command("ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i", str(path),
                "-map", "0:a:0", "-f", "null", "-")
    print(f"{len(chapters)} chapters, {length:.2f} seconds; seek checks passed")


def pack_book(args, decode=False):
    args.output.parent.mkdir(parents=True, exist_ok=True)
    lines = ["ffconcat version 1.0"]
    tags = [";FFMETADATA1", f"title={escape_tag(args.title)}",
            f"artist={escape_tag(args.author)}", "genre=Audiobook", "media_type=2"]
    timeline = []
    total = 0
    for chapter in json.loads(args.manifest.read_text()):
        title = " ".join(chapter["title"].splitlines()).strip()
        start = total
        for source in chapter["files"]:
            path = (args.manifest.resolve().parent / source).resolve()
            if "\n" in str(path) or "\r" in str(path):
                raise ValueError(f"FFmpeg concat paths must fit on one line: {path!r}")
            count = samples(path)
            if count <= 0:
                raise ValueError(f"No audio samples in {path}")
            total += count
            quoted = "'" + str(path).replace("'", "'\\''") + "'"
            lines.extend([f"file {quoted}", f"duration {count / RATE:.9f}"])
        if not title or total <= start:
            raise ValueError("Each chapter needs a title and audio")
        tags.extend(["", "[CHAPTER]", f"TIMEBASE=1/{RATE}", f"START={start}", f"END={total}",
                     f"title={escape_tag(title)}"])
        timeline.append((title, start, total))
    if not timeline:
        raise ValueError("The audio manifest is empty")
    with TemporaryDirectory(dir=args.output.parent) as directory:
        work = Path(directory)
        concat, meta, draft = work / "inputs.txt", work / "chapters.txt", work / "audio.m4b"
        concat.write_text("\n".join(lines) + "\n")
        meta.write_text("\n".join(tags) + "\n")
        inputs = ["-f", "concat", "-safe", "0", "-i", str(concat), "-f", "ffmetadata", "-i", str(meta)]
        streams = ["-map", "0:a:0", "-map_metadata", "1", "-map_chapters", "1"]
        if args.cover:
            inputs += ["-i", str(args.cover)]
            streams += ["-map", "2:v:0", "-c:v", "copy", "-disposition:v", "attached_pic"]
        command("ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", *inputs, *streams,
                "-c:a", "aac", "-b:a", "64k", "-af", "volume=-1.5dB",
                "-movflags", "+faststart", "-f", "ipod", str(draft))
        validate(draft, timeline, decode=decode)
        draft.replace(args.output)
