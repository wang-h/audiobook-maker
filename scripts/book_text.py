"""Extract editable chapters from user-provided documents."""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

HAN = r"[\u3400-\u9fff]"
HEADING = re.compile(r"^#{1,2}[ \t]+(.+?)[ \t]*#*[ \t]*$", re.MULTILINE)


def prose(text):
    blocks = []
    for paragraph in re.split(r"\n\s*\n", text.strip()):
        lines = [line.strip() for line in paragraph.splitlines() if line.strip()]
        if not lines:
            continue
        merged = lines[0]
        for line in lines[1:]:
            joiner = "" if re.search(HAN + "$", merged) and re.match(HAN, line) else " "
            merged += joiner + line
        blocks.append(merged)
    return "\n\n".join(blocks)


def text_chapters(text, title):
    headings = list(HEADING.finditer(text))
    boundaries = [(0, title)] + [(heading.end(), heading[1].strip()) for heading in headings]
    ends = [heading.start() for heading in headings] + [len(text)]
    return [
        {"title": name, "text": part}
        for (start, name), end in zip(boundaries, ends)
        if (part := prose(text[start:end]))
    ]


def read_chapters(path):
    if path.suffix.lower() != ".json":
        return text_chapters(path.read_text(encoding="utf-8-sig"), path.stem)
    book = json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(book, list) or not book or any(
        not isinstance(item, dict)
        or not isinstance(item.get("title"), str) or not item["title"].strip()
        or not isinstance(item.get("text"), str) or not item["text"].strip()
        for item in book
    ):
        raise ValueError("章节 JSON 应为包含非空 title 和 text 的对象列表")
    return book


def ocr_pages(path, pages, language):
    langs = {"Chinese": ["zh-Hans", "zh-Hant", "en-US"], "English": ["en-US"],
             "Japanese": ["ja-JP", "en-US"], "Korean": ["ko-KR", "en-US"]}
    with TemporaryDirectory(prefix="audiobook-ocr-") as directory:
        work = Path(directory)
        images, output = work / "pages", work / "results"
        images.mkdir()
        for i in pages:
            subprocess.run(["pdftoppm", "-f", str(i+1), "-l", str(i+1), "-scale-to", "1900",
                            "-gray", "-png", "-singlefile", str(path), str(images / str(i))], check=True)
        subprocess.run(["swift", str(Path(__file__).with_name("ocr-pages.swift")), str(images),
                        str(output), *langs.get(language, ["zh-Hans", "en-US"])], check=True)
        for i in pages:
            boxes = json.loads((output / f"{i}.json").read_text())
            boxes.sort(key=lambda b: (round((b["y"] + b["h"] / 2) * 110), b["x"]))
            yield i, "\n".join(box["text"] for box in boxes)


def outline_pages(reader, bookmark_items):
    from pypdf.generic import Destination
    for item in bookmark_items:
        if isinstance(item, Destination):
            index = reader.get_destination_page_number(item)
            if index is not None and index >= 0:
                yield index, item.title


def pdf_chapters(path, ocr, language):
    from pypdf import PdfReader
    from pypdf.errors import PdfReadError
    if not shutil.which("pdftotext"):
        raise ValueError("找不到 pdftotext，请运行 brew install poppler")
    try:
        reader = PdfReader(path)
        page_count = len(reader.pages)
    except PdfReadError as error:
        raise ValueError(f"无法读取 PDF：{error}") from error
    text = subprocess.run(["pdftotext", "-enc", "UTF-8", "-layout", str(path), "-"],
                          check=True, capture_output=True).stdout.decode("utf-8")
    pages = text.split("\f")
    if len(pages) == page_count + 1 and not pages[-1].strip():
        pages.pop()
    if len(pages) != page_count:
        raise ValueError("PDF 页序核对失败，请先转为章节 JSON")
    missing = [i for i, page in enumerate(pages) if len(re.findall(r"\w", page)) < 20]
    targets = list(range(len(pages))) if ocr == "all" else missing if ocr == "missing" else []
    if missing and not targets:
        print(f"提示：{len(missing)} 页文字层内容很少。若含正文，请用 --ocr missing 或 --ocr all。",
              file=sys.stderr)
    if targets:
        if not shutil.which("pdftoppm") or not shutil.which("swift"):
            raise ValueError("OCR 需要 Poppler 和 macOS 命令行开发工具")
        for i, recovered in ocr_pages(path, targets, language):
            if recovered.strip():
                pages[i] = recovered
    cleaned = [prose(re.sub(r"(?m)^[^\S\n]*(?:第[^\S\n]*)?\d+[^\S\n]*(?:页)?[^\S\n]*$", "", page))
               for page in pages]
    starts = {}
    for index, name in outline_pages(reader, reader.outline):
        if index < len(pages) and name.strip():
            starts.setdefault(index, name)
    starts.setdefault(0, path.stem if len(starts) == 0 else "前言")
    bookmarks = sorted(starts.items())
    ends = [index for index, _ in bookmarks[1:]] + [len(pages)]
    return [
        {"title": name, "text": content}
        for (start, name), end in zip(bookmarks, ends)
        if (content := prose("\n\n".join(cleaned[start:end])))
    ]


def prepare(path, ocr, language):
    if path.suffix.lower() == ".pdf":
        chapters = pdf_chapters(path, ocr, language)
    elif path.suffix.lower() in {".txt", ".md", ".json"}:
        chapters = read_chapters(path)
    else:
        raise ValueError("支持 PDF、UTF-8 TXT、Markdown 或章节 JSON")
    if not chapters:
        raise ValueError("未提取到可朗读文字。扫描 PDF 可加 --ocr all。")
    return chapters
