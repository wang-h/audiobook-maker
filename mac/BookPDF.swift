import AppKit
import PDFKit
import Vision

enum BookError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

struct BookChapter: Encodable {
    let title: String
    let text: String
}

enum BookPDF {
    static func extract(_ file: URL, allOCR: Bool, progress: (Int, Int) -> Void = { _, _ in }) throws -> [BookChapter] {
        guard let document = PDFDocument(url: file), !document.isLocked, document.pageCount > 0 else {
            throw BookError.message("无法读取 PDF。请确认文件可以正常打开，或先解锁文件。")
        }
        var bookmarks: [Int: String] = [:]
        if let outline = document.outlineRoot {
            for i in 0..<outline.numberOfChildren {
                guard let item = outline.child(at: i),
                      let page = (item.destination ?? (item.action as? PDFActionGoTo)?.destination)?.page,
                      let title = item.label?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !title.isEmpty else { continue }
                let index = document.index(for: page)
                if index < document.pageCount, bookmarks[index] == nil { bookmarks[index] = title }
            }
        }
        if bookmarks[0] == nil {
            bookmarks[0] = bookmarks.isEmpty ? file.deletingPathExtension().lastPathComponent : "前言"
        }
        var chapters: [BookChapter] = []
        var current = [String]()
        var title = bookmarks[0] ?? "正文"
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            if let next = bookmarks[index], index > 0 {
                appendChapter(title, pages: current, to: &chapters)
                title = next
                current.removeAll(keepingCapacity: true)
            }
            guard let page = document.page(at: index) else { continue }
            var text = page.string ?? ""
            if allOCR || text.filter({ $0.isLetter || $0.isNumber }).count < 20 {
                let recognized = try recognize(page)
                if !recognized.isEmpty { text = recognized }
            }
            current.append(text.replacingOccurrences(
                of: #"(?m)^[\t ]*第[\t ]*[0-9０-９]+[\t ]*页[\t ]*$"#, with: "",
                options: .regularExpression))
            progress(index + 1, document.pageCount)
        }
        appendChapter(title, pages: current, to: &chapters)
        guard !chapters.isEmpty else { throw BookError.message("没有识别到可朗读的文字。") }
        return chapters
    }

    static func write(_ chapters: [BookChapter], to file: URL) throws {
        try JSONEncoder().encode(chapters).write(to: file, options: .atomic)
    }

    private static func appendChapter(_ title: String, pages: [String], to chapters: inout [BookChapter]) {
        let text = pages.joined(separator: "\n\n")
            .replacingOccurrences(of: #"(?<=\p{Han})[\t ]*\n[\t ]*(?=\p{Han})"#, with: "",
                                  options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { chapters.append(BookChapter(title: title, text: text)) }
    }

    private static func recognize(_ page: PDFPage) throws -> String {
        let rect = page.bounds(for: .cropBox)
        let scale = 1900 / max(rect.width, rect.height, 1)
        let size = CGSize(width: rect.width * scale, height: rect.height * scale)
        let thumbnail = page.thumbnail(of: size, for: .cropBox)
        guard let image = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        try VNImageRequestHandler(cgImage: image).perform([request])
        let ordered = (request.results ?? []).sorted {
            let y0 = Int(($0.boundingBox.midY * 110).rounded())
            let y1 = Int(($1.boundingBox.midY * 110).rounded())
            return y0 == y1 ? $0.boundingBox.minX < $1.boundingBox.minX : y0 > y1
        }
        return ordered.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
