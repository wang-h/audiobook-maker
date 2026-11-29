#!/usr/bin/env python3
"""制作、预处理和验证本地有声书。"""
import argparse
import hashlib
import json
import platform
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from audio import RATE, chunks, command, pack_book, samples, validate
from book_text import prepare

MODEL = "mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit"
REVISION = "049ef77fe8816b536193c0c25f9a214d17921282"
LANGUAGES = ("Auto", "Chinese", "English", "Japanese", "Korean", "German", "French",
             "Russian", "Portuguese", "Spanish", "Italian")


def model_folder(local_path, cached=False):
    if local_path:
        folder = local_path.resolve(strict=True)
        if not folder.is_dir():
            raise ValueError("模型路径需要指向模型文件夹")
        return folder
    from huggingface_hub import snapshot_download
    from huggingface_hub.errors import LocalEntryNotFoundError
    required = ("config.json", "generation_config.json", "model.safetensors", "tokenizer_config.json",
                "vocab.json", "merges.txt", "speech_tokenizer/config.json", "speech_tokenizer/model.safetensors")
    try:
        folder = Path(snapshot_download(MODEL, revision=REVISION, local_files_only=True,
                                        ignore_patterns=["*.md", ".gitattributes"]))
        if all((folder / file).is_file() for file in required):
            return folder
    except LocalEntryNotFoundError:
        pass
    if cached:
        raise ValueError("未找到完整模型，请先下载 Qwen3-TTS")
    print("载入 Qwen3-TTS，首次运行需要下载模型权重。", flush=True)
    folder = Path(snapshot_download(MODEL, revision=REVISION, ignore_patterns=["*.md", ".gitattributes"]))
    if not all((folder / file).is_file() for file in required):
        raise ValueError("模型文件不完整，请重新下载")
    return folder


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=path.parent) as work:
        temporary = Path(work) / "data.json"
        temporary.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        temporary.replace(path)


def cache_hit(path, text):
    try:
        duration = samples(path) / RATE
        return duration >= max(0.20, len(re.findall(r"\w", text)) / 12)
    except (ValueError, KeyError, IndexError, subprocess.CalledProcessError):
        return False


def render(model, speech, text, target, args):
    import numpy as np
    clips = []
    for part in model.generate_custom_voice(text=text, speaker=args.voice, language=args.language,
                                            max_tokens=1200, temperature=0.65, verbose=False):
        waveform = np.asarray(part.audio, dtype=np.float32).reshape(-1)
        if int(part.sample_rate) != RATE or not waveform.size or not np.isfinite(waveform).all():
            raise ValueError("语音模型返回的采样率或音频数据无效")
        clips.append(waveform)
    if not clips:
        raise ValueError("语音模型未生成音频")
    waveform = np.concatenate(clips)
    if np.max(np.abs(waveform)) < 0.002 or len(waveform) >= (1200 / 12.5 - 1) * RATE:
        raise ValueError("生成的片段近乎静音或达到时长上限。可减小 --chunk-size。")
    pcm = (np.clip(waveform, -1, 1) * 32767).astype("<i2").tobytes()
    with TemporaryDirectory(dir=speech) as work:
        item = Path(work) / "segment.flac"
        command("ffmpeg", "-nostdin", "-hide_banner", "-v", "error", "-f", "s16le", "-ar", str(RATE),
                "-ac", "1", "-i", "pipe:0", "-c:a", "flac", str(item), input=pcm)
        if not cache_hit(item, text):
            raise ValueError("生成片段过短。可重试或减小 --chunk-size。")
        item.replace(target)


def make_audio(chapters, work, args):
    if sys.platform != "darwin" or platform.machine() != "arm64":
        raise ValueError("此版本的本地 Qwen3-TTS 需要 Apple 芯片 Mac")
    for tool in ("ffmpeg", "ffprobe"):
        if not shutil.which(tool):
            raise ValueError(f"找不到 {tool}，请运行 brew install ffmpeg")
    if not 40 <= args.chunk_size <= 240:
        raise ValueError("--chunk-size 取值为 40 至 240")
    speech = work / "speech"
    speech.mkdir(parents=True, exist_ok=True)
    identity = [str(args.model_path.resolve()) if args.model_path else REVISION, args.voice, args.language]
    manifest, tasks = [], {}
    for chapter in chapters:
        paths = []
        for section in chunks(chapter["text"], args.chunk_size):
            if not re.search(r"\w", section):
                continue
            key = hashlib.sha256(json.dumps([identity, section], ensure_ascii=False).encode()).hexdigest()
            target = speech / f"{key[:24]}.flac"
            tasks[target] = section
            paths.append(f"speech/{target.name}")
        if not paths:
            raise ValueError(f"章节没有可读文字：{chapter['title']}")
        manifest.append({"title": chapter["title"], "files": paths})
    model = None
    for i, (target, text) in enumerate(tasks.items(), 1):
        if not target.is_file() or not cache_hit(target, text):
            if model is None:
                from mlx_audio.tts.utils import load_model
                model = load_model(model_folder(args.model_path, cached=args.cached_model))
            render(model, speech, text, target, args)
        if i == 1 or i % 5 == 0 or i == len(tasks):
            print(f"语音片段 {i}/{len(tasks)}", flush=True)
    path = work / "audio.json"
    write_json(path, manifest)
    return path


def add_document_flags(parser):
    parser.add_argument("input", type=Path, help="PDF、TXT、Markdown 或章节 JSON")
    parser.add_argument("--ocr", choices=("off", "missing", "all"), default="off",
                        help="扫描页识别，或把所有 PDF 页面作为图像识别")
    parser.add_argument("--language", choices=LANGUAGES, default="Chinese")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    prepare_cmd = actions.add_parser("prepare", help="提取并导出可编辑的章节 JSON")
    add_document_flags(prepare_cmd)
    prepare_cmd.add_argument("-o", "--output", type=Path, required=True)
    create = actions.add_parser("create", help="合成语音并制作带目录的 M4B")
    add_document_flags(create)
    create.add_argument("-o", "--output", type=Path)
    create.add_argument("--title")
    create.add_argument("--author", default="")
    create.add_argument("--voice", default="Vivian")
    create.add_argument("--model-path", type=Path, help="已下载的同款 MLX CustomVoice 权重目录")
    create.add_argument("--chunk-size", type=int, default=160)
    create.add_argument("--cover", type=Path, help="有声书封面 JPG 或 PNG")
    create.add_argument("--work-dir", type=Path, help="用于续跑的片段目录")
    create.add_argument("--cached-model", action="store_true", help=argparse.SUPPRESS)
    create.add_argument("--replace-existing", action="store_true", help=argparse.SUPPRESS)
    download = actions.add_parser("download", help="预先下载 Qwen3-TTS 模型")
    download.add_argument("--model-path", type=Path)
    verify = actions.add_parser("verify", help="核对目录、快进和整轨解码")
    verify.add_argument("book", type=Path)
    args = parser.parse_args()
    try:
        if args.action == "verify":
            validate(args.book, decode=True)
            return
        if args.action == "download":
            model_folder(args.model_path)
            print("模型已就绪")
            return
        source = args.input.expanduser().resolve(strict=True)
        chapters = prepare(source, args.ocr, args.language)
        if args.action == "prepare":
            if args.output.suffix.lower() != ".json" or args.output.exists():
                raise ValueError("请指定一个新的 .json 输出文件")
            write_json(args.output, chapters)
            print(f"已整理 {len(chapters)} 章 → {args.output}")
            return
        output = (args.output or source.with_suffix(".m4b")).expanduser().resolve()
        if output.suffix.lower() != ".m4b":
            raise ValueError("输出需使用 .m4b 后缀")
        if output.exists() and not args.replace_existing:
            raise ValueError(f"目标已存在，请用 -o 指定另一个文件：{output}")
        work = (args.work_dir or output.with_suffix(".work")).expanduser().resolve()
        manifest = make_audio(chapters, work, args)
        pack_book(SimpleNamespace(output=output, title=args.title or source.stem, author=args.author,
                                  cover=args.cover, manifest=manifest), decode=True)
        print(f"制作完成 → {output}")
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as error:
        detail = error.stderr.decode("utf-8", errors="replace").strip() if getattr(error, "stderr", None) and isinstance(error.stderr, bytes) else str(error)
        parser.exit(1, f"制作失败：{detail}\n")


if __name__ == "__main__":
    main()
