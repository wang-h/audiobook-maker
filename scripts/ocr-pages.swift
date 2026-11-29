import Foundation
import Vision

struct Recognition: Codable {
    let x: Double
    let y: Double
    let w: Double
    let h: Double
    let text: String
    let confidence: Float
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write(Data("Usage: swift ocr-pages.swift IMAGE_DIR JSON_DIR [LANGUAGE ...]\n".utf8))
    exit(1)
}
let manager = FileManager.default
let input = URL(fileURLWithPath: args[1], isDirectory: true)
let output = URL(fileURLWithPath: args[2], isDirectory: true)
let languages = args.count > 3 ? Array(args.dropFirst(3)) : ["zh-Hans", "en-US"]
try manager.createDirectory(at: output, withIntermediateDirectories: true)
let files = try manager.contentsOfDirectory(at: input, includingPropertiesForKeys: nil)
    .filter { ["png", "jpg", "jpeg", "tiff"].contains($0.pathExtension.lowercased()) }
    .sorted { $0.path < $1.path }
guard !files.isEmpty else {
    FileHandle.standardError.write(Data("No page images found\n".utf8))
    exit(1)
}
for file in files {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = languages
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(url: file, options: [:]).perform([request])
    let regions: [Recognition] = (request.results ?? []).compactMap { observation in
        guard let candidate = observation.topCandidates(1).first else { return nil }
        let box = observation.boundingBox
        return Recognition(x: box.minX, y: 1 - box.maxY, w: box.width, h: box.height,
                           text: candidate.string, confidence: candidate.confidence)
    }
    let target = output.appendingPathComponent(file.deletingPathExtension().lastPathComponent + ".json")
    try JSONEncoder().encode(regions).write(to: target, options: .atomic)
}
print("Recognized \(files.count) page images")
