#if APP_STORE
import CryptoKit
import Foundation

enum StoreWorkspace {
    static func container(for source: URL) throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let key = SHA256.hash(data: Data(source.standardizedFileURL.path.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let job = root.appending(path: "AudiobookJobs").appending(path: key)
        try FileManager.default.createDirectory(at: job, withIntermediateDirectories: true)
        return job
    }

    static func copyInput(_ input: URL, into run: URL) throws -> URL {
        let target = run.appending(path: "source").appendingPathExtension(input.pathExtension)
        try FileManager.default.copyItem(at: input, to: target)
        return target
    }

    static func runDirectory(in container: URL) throws -> URL {
        let run = container.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: false)
        return run
    }

    static func export(_ source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: destination, options: .forReplacing,
                                      error: &coordinationError) { target in
            do {
                let audio = try Data(contentsOf: source, options: .mappedIfSafe)
                try audio.write(to: target, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let error = coordinationError { throw error }
        if let error = writeError { throw error }
    }
}
#endif
