import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct AudiobookApp: App {
    init() {
#if !APP_STORE
        if CommandLine.arguments.dropFirst().first == "--extract-pdf" {
            do {
                let args = CommandLine.arguments
                guard args.count >= 4 else { throw BookError.message("Expected a PDF and an output path") }
                let chapters = try BookPDF.extract(URL(filePath: args[2]), allOCR: args.contains("--ocr-all"))
                try BookPDF.write(chapters, to: URL(filePath: args[3]))
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
#endif
    }

    var body: some Scene {
        Window("有声书制作", id: "audiobook") {
            MakerView()
                .frame(minWidth: 580, minHeight: 520)
                .preferredColorScheme(.light)
        }
        .defaultSize(width: 620, height: 560)
    }
}

@MainActor @Observable
final class Maker {
    var input: URL?
    var result: URL?
    var voice = "Vivian"
    var scanAll = false
    var ready = false
    var busy = false
    var preparingModel = false
    var error: String?
    var message = "准备语音模型"
    var fraction: Double?
    private var process: Process?
    private var job: Task<Void, Never>?

    func chooseBook() {
        let panel = NSOpenPanel()
        panel.title = "选择要朗读的书稿"
        panel.allowedContentTypes = [.pdf, .plainText, .json, UTType(filenameExtension: "md") ?? .plainText]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let file = panel.url else { return }
        input = file
        result = nil
    }

    func chooseExample() {
        input = Bundle.main.url(forResource: "Demo", withExtension: "md")
        result = nil
    }

    func prepareModel(mirror: Bool = false) {
        guard !ready, !busy else { return }
#if APP_STORE
        if Engine.bundledModelIsComplete {
            ready = true
            message = "Qwen3-TTS 已内置，可离线制作"
        } else {
            error = "应用缺少模型文件，请通过 Mac App Store 重新安装。"
            message = "模型暂未就绪"
        }
#else
        busy = true
        preparingModel = true
        error = nil
        fraction = nil
        message = "正在准备 Qwen3-TTS 模型"
        let args = FileManager.default.fileExists(atPath: Engine.modelPath.path)
            ? ["download", "--model-path", Engine.modelPath.path] : ["download"]
        let engine = Engine.process(args, mirror: mirror)
        process = engine
        job = Task {
            defer { finish() }
            do {
                let status = try await Engine.observe(engine) { [weak self] line in
                    Task { @MainActor in self?.report(line) }
                }
                try Task.checkCancellation()
                guard status == 0 else {
                    throw BookError.message(error ?? "模型下载失败。可以重试或更换下载线路。")
                }
                ready = true
                message = "模型已就绪，可离线制作"
            } catch is CancellationError {
                message = "模型下载已暂停"
            } catch {
                self.error = error.localizedDescription
                message = "模型暂未就绪"
            }
        }
#endif
    }

    func make() {
        guard let input, ready, !busy else { return }
        let panel = NSSavePanel()
        panel.title = "保存有声书"
        panel.allowedContentTypes = [UTType(filenameExtension: "m4b") ?? .audio]
        panel.nameFieldStringValue = input.deletingPathExtension().lastPathComponent + ".m4b"
        panel.directoryURL = input.deletingLastPathComponent()
        guard panel.runModal() == .OK, let destination = panel.url else { return }
#if !APP_STORE
        let replaceExisting = FileManager.default.fileExists(atPath: destination.path)
#endif
        busy = true
        error = nil
        result = nil
        fraction = nil
        message = "正在读取书稿"
        let readAll = scanAll
        let selectedVoice = voice
        job = Task {
            defer { finish() }
            do {
                let sourceScope = input.startAccessingSecurityScopedResource()
                let saveScope = destination.startAccessingSecurityScopedResource()
                defer {
                    if sourceScope { input.stopAccessingSecurityScopedResource() }
                    if saveScope { destination.stopAccessingSecurityScopedResource() }
                }
                var source = input
#if APP_STORE
                let work = try StoreWorkspace.container(for: input)
                let run = try StoreWorkspace.runDirectory(in: work)
                defer { try? FileManager.default.removeItem(at: run) }
                let engineOutput = run.appending(path: "result.m4b")
#else
                let work = destination.deletingPathExtension().appendingPathExtension("work")
                let run = work
                let engineOutput = destination
#endif
                if input.pathExtension.lowercased() == "pdf" {
                    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                    source = run.appending(path: "chapters.json")
                    let target = source
                    let extraction = Task.detached(priority: .userInitiated) { [weak self] in
                        let chapters = try BookPDF.extract(input, allOCR: readAll) { index, total in
                            if index == 1 || index.isMultiple(of: 5) || index == total {
                                Task { @MainActor in
                                    self?.message = "读取 PDF  \(index)/\(total) 页"
                                    self?.fraction = Double(index) / Double(total)
                                }
                            }
                        }
                        try BookPDF.write(chapters, to: target)
                    }
                    try await withTaskCancellationHandler {
                        try await extraction.value
                    } onCancel: {
                        extraction.cancel()
                    }
                }
#if APP_STORE
                if input.pathExtension.lowercased() != "pdf" {
                    source = try StoreWorkspace.copyInput(input, into: run)
                }
#endif
                try Task.checkCancellation()
                message = "正在加载本地语音模型"
                fraction = nil
                var args = ["create", source.path, "-o", engineOutput.path, "--title",
                            input.deletingPathExtension().lastPathComponent, "--voice", selectedVoice,
                            "--work-dir", work.path, "--cached-model"]
#if !APP_STORE
                if replaceExisting { args.append("--replace-existing") }
#endif
                if FileManager.default.fileExists(atPath: Engine.modelPath.path) {
                    args += ["--model-path", Engine.modelPath.path]
                }
                let engine = Engine.process(args)
                process = engine
                let status = try await Engine.observe(engine) { [weak self] line in
                    Task { @MainActor in self?.report(line) }
                }
                try Task.checkCancellation()
                guard status == 0 else { throw BookError.message(error ?? "制作失败，请重试。") }
#if APP_STORE
                message = "正在保存有声书"
                try StoreWorkspace.export(engineOutput, to: destination)
                try? FileManager.default.removeItem(at: work.appending(path: "speech"))
                try? FileManager.default.removeItem(at: work.appending(path: "audio.json"))
#endif
                result = destination
                message = "有声书已制作完成"
                fraction = 1
            } catch is CancellationError {
                message = "制作已暂停。再次选择相同的保存位置可继续。"
                fraction = nil
            } catch {
                self.error = error.localizedDescription
                message = "制作失败"
                fraction = nil
            }
        }
    }

    func stop() {
        job?.cancel()
        if process?.isRunning == true { process?.terminate() }
    }

    private func finish() {
        busy = false
        preparingModel = false
        process = nil
        job = nil
    }

    private func report(_ line: String) {
        guard busy, job?.isCancelled != true else { return }
        if line.hasPrefix("制作失败：") {
            error = String(line.dropFirst("制作失败：".count).prefix(480))
        } else if line.hasPrefix("语音片段 "),
                  let count = line.split(separator: " ").last?.split(separator: "/"),
                  count.count == 2, let index = Double(count[0]), let total = Double(count[1]), total > 0 {
            fraction = index / total
            message = index == total ? "正在封装并验证 M4B" : "合成语音  \(Int(index))/\(Int(total)) 段"
        } else if preparingModel, line.contains("Fetching "), let percent = line.firstMatch(of: /\b(\d{1,3})%/),
                  let value = Double(percent.1) {
            fraction = value / 100
            message = "下载模型资源  \(Int(value))%"
        }
    }
}

struct MakerView: View {
    @State private var maker = Maker()
    private let navy = Color(red: 0.06, green: 0.10, blue: 0.24)
    private let parchment = Color(red: 0.98, green: 0.97, blue: 0.94)

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 17) {
                if let url = Bundle.main.url(forResource: "logo", withExtension: "png"),
                   let logo = NSImage(contentsOf: url) {
                    Image(nsImage: logo).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("有声书制作").font(.system(size: 30, weight: .semibold))
                    Text("用本机 Qwen3-TTS 将书稿制成带章节的 M4B").foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 12) {
                    Image(systemName: "book.closed").font(.title2).foregroundStyle(navy).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(maker.input?.lastPathComponent ?? "选择书稿").font(.headline).lineLimit(2)
                        Text("PDF、TXT、Markdown 或章节 JSON").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
#if APP_STORE
                    if maker.input == nil {
                        Button("试用示例") { maker.chooseExample() }.disabled(maker.busy)
                    }
#endif
                    Button(maker.input == nil ? "选文件…" : "更换…") { maker.chooseBook() }
                        .disabled(maker.busy && !maker.preparingModel)
                        .keyboardShortcut("o", modifiers: .command)
                }
                Divider()
                HStack {
                    Picker("朗读音色", selection: $maker.voice) {
                        Text("Vivian · 女声").tag("Vivian")
                        Text("Serena · 女声").tag("Serena")
                        Text("Uncle Fu · 男声").tag("Uncle_Fu")
                    }.fixedSize()
                    Spacer()
                    if maker.input?.pathExtension.lowercased() == "pdf" {
                        Toggle("识别 PDF 全页图像", isOn: $maker.scanAll).toggleStyle(.checkbox)
                    }
                }.disabled(maker.busy && !maker.preparingModel)
            }
            .padding(18).background(.white, in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(maker.message).font(.subheadline.weight(.medium))
                    Spacer()
                    if maker.busy { Button("停止") { maker.stop() } }
                }
                if maker.busy {
                    if let fraction = maker.fraction { ProgressView(value: fraction) }
                    else { ProgressView().controlSize(.small) }
                }
                if maker.preparingModel {
                    Text("首次联网下载约 2 GB 权重。书稿和音频保存在本机。").font(.caption).foregroundStyle(.secondary)
                }
                if let error = maker.error {
                    Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                }
#if !APP_STORE
                if !maker.ready && !maker.busy {
                    HStack {
                        Button("重试下载") { maker.prepareModel() }
                        Button("换下载线路") { maker.prepareModel(mirror: true) }
                    }
                }
#endif
            }
            Spacer(minLength: 0)
            HStack {
                if let result = maker.result {
                    Button("打开有声书") { NSWorkspace.shared.open(result) }
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([result]) }
                }
                Spacer()
                Button("制作有声书…") { maker.make() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(!maker.ready || maker.busy || maker.input == nil)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(30)
        .background(parchment)
        .tint(navy)
        .task { maker.prepareModel() }
        .onDisappear { maker.stop() }
    }
}
