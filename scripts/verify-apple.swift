import AVFoundation
import Foundation

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift verify-apple.swift BOOK.m4b\n".utf8))
    exit(1)
}
let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let duration = try await asset.load(.duration)
let locales = try await asset.load(.availableChapterLocales)
let chapters = try await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: locales.map(\.identifier))
guard duration.seconds.isFinite, duration.seconds > 0, !chapters.isEmpty else {
    FileHandle.standardError.write(Data("Missing audio duration or chapters\n".utf8))
    exit(2)
}

let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
player.isMuted = true
for proportion in [0.1, 0.5, 0.9] {
    let time = CMTime(seconds: duration.seconds * proportion, preferredTimescale: 24000)
    let finished = await withCheckedContinuation { (completion: CheckedContinuation<Bool, Never>) in
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { finished in
            completion.resume(returning: finished)
        }
    }
    let landed = player.currentTime().seconds
    guard finished, abs(landed - time.seconds) < 0.1 else {
        FileHandle.standardError.write(Data("Seek to \(time.seconds)s landed at \(landed)s\n".utf8))
        exit(3)
    }
    print("Seek to \(time.seconds)s passed")
}
for chapter in chapters {
    var title: String?
    for item in chapter.items where item.commonKey == .commonKeyTitle {
        title = try await item.load(.stringValue)
    }
    print("\(chapter.timeRange.start.seconds)s \(title ?? "")")
}
print("\(chapters.count) chapters, \(duration.seconds) seconds")
