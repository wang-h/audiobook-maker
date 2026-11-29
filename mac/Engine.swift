import Foundation

enum Engine {
    private static let bundled = Bundle.main.resourceURL!

    static var modelPath: URL {
        bundled.appending(path: "Model")
    }

    static func process(_ arguments: [String], mirror: Bool = false) -> Process {
        let runtime = bundled.appending(path: "Python")
        let helperBin = bundled.appending(path: "Tools")
        let engine = bundled.appending(path: "Engine/audiobook.py")
        let process = Process()
        process.executableURL = runtime.appending(path: "bin/python3.12")
        let boot = "import runpy,sys; from pathlib import Path; sys.argv=sys.argv[1:]; sys.path.insert(0,str(Path(sys.argv[0]).parent)); runpy.run_path(sys.argv[0],run_name='__main__')"
        process.arguments = ["-I", "-B", "-u", "-c", boot, engine.path] + arguments
        var environment = ProcessInfo.processInfo.environment
        // File inputs and model code resolve solely inside the signed application.
        environment["PATH"] = helperBin.path + ":/usr/bin:/bin"
        environment["PYTHONHOME"] = runtime.path
        environment["PYTHONNOUSERSITE"] = "1"
        environment["MLX_AUDIO_OUTPUT_DEVICE"] = nil
        environment["HF_HUB_DISABLE_TELEMETRY"] = "1"
        environment["HF_HUB_DISABLE_IMPLICIT_TOKEN"] = "1"
        environment["HF_ENDPOINT"] = mirror ? "https://hf-mirror.com" : "https://huggingface.co"
        environment["HF_HUB_DISABLE_XET"] = mirror ? "1" : nil
        process.environment = environment
        return process
    }

    static func observe(_ process: Process, output: @escaping @Sendable (String) -> Void) async throws -> Int32 {
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var pending = Data()
                while let data = try? pipe.fileHandleForReading.read(upToCount: 4096), !data.isEmpty {
                    pending.append(data)
                    while let delimiter = pending.firstIndex(where: { $0 == 10 || $0 == 13 }) {
                        let line = String(decoding: pending[..<delimiter], as: UTF8.self)
                        pending.removeSubrange(...delimiter)
                        if !line.isEmpty { output(line) }
                    }
                }
                if !pending.isEmpty { output(String(decoding: pending, as: UTF8.self)) }
                process.waitUntilExit()
                continuation.resume(returning: process.terminationStatus)
            }
        }
    }
}
