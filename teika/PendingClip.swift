import Foundation

/// A received recording held on disk until local processing has definitively finished.
nonisolated struct PendingClip: Codable, Equatable {
    let clipID: String
    let recordedAt: Date

    static let directory: URL = {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("PendingClips", isDirectory: true)
    }()

    var audioURL: URL { audioURL(in: Self.directory) }
    var sidecarURL: URL { sidecarURL(in: Self.directory) }

    func audioURL(in directory: URL) -> URL {
        directory.appendingPathComponent("\(clipID).m4a")
    }

    func sidecarURL(in directory: URL) -> URL {
        directory.appendingPathComponent("\(clipID).json")
    }

    private static let fileLock = NSLock()

    static func adopt(from source: URL, clip: PendingClip, in directory: URL) throws -> PendingClip {
        try fileLock.withLock {
            let fm = FileManager.default
            try prepareDirectory(at: directory)
            let audio = clip.audioURL(in: directory)
            let sidecar = clip.sidecarURL(in: directory)
            if let existing = try? readMetadata(at: sidecar),
               existing.clipID == clip.clipID, fm.fileExists(atPath: audio.path) {
                return existing
            }
            // Write metadata first. A retry can complete this pair or repair a legacy
            // audio-only clip without overwriting the recording.
            try JSONEncoder().encode(clip).write(to: sidecar, options: .atomic)
            if !fm.fileExists(atPath: audio.path) {
                try fm.moveItem(at: source, to: audio)
            }
            return clip
        }
    }

    static func restoreAll(in directory: URL = Self.directory) -> [PendingClip] {
        fileLock.withLock { restore(in: directory) }
    }

    private static func restore(in directory: URL) -> [PendingClip] {
        let fm = FileManager.default
        try? prepareDirectory(at: directory)
        guard let entries = try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey])
        else { return [] }
        let audioNames = Set(entries.filter { $0.pathExtension == "m4a" }
            .map { $0.deletingPathExtension().lastPathComponent })
        for sidecar in entries where sidecar.pathExtension == "json"
            && !audioNames.contains(sidecar.deletingPathExtension().lastPathComponent) {
            try? fm.removeItem(at: sidecar)
        }
        return entries
            .filter { $0.pathExtension == "m4a" }
            .compactMap { audio in
                let id = audio.deletingPathExtension().lastPathComponent
                let sidecar = directory.appendingPathComponent("\(id).json")
                do {
                    let data = try Data(contentsOf: sidecar)
                    if let clip = try? JSONDecoder().decode(PendingClip.self, from: data),
                       clip.clipID == id { return clip }
                } catch {
                    // A locked file may be readable when the phone next unlocks.
                    let failure = error as NSError
                    guard failure.domain == NSCocoaErrorDomain,
                          failure.code == NSFileReadNoSuchFileError else { return nil }
                }
                // A legacy interruption or invalid metadata can leave usable audio.
                guard UUID(uuidString: id) != nil else { return nil }
                let date = (try? audio.resourceValues(forKeys: [.creationDateKey]))?.creationDate
                return PendingClip(clipID: id, recordedAt: date ?? .now)
            }
            .sorted { $0.recordedAt < $1.recordedAt }
    }

    private static func readMetadata(at url: URL) throws -> PendingClip {
        try JSONDecoder().decode(PendingClip.self, from: Data(contentsOf: url))
    }

    func discard(from directory: URL = Self.directory) {
        Self.fileLock.withLock {
            let fm = FileManager.default
            do {
                try fm.removeItem(at: audioURL(in: directory))
                try? fm.removeItem(at: sidecarURL(in: directory))
            } catch {
                // Keep metadata if the audio could not be removed.
            }
        }
    }

    private static func prepareDirectory(at directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var directoryURL = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directoryURL.setResourceValues(values)
    }
}
