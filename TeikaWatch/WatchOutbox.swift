import AVFoundation
import Foundation

/// Holds audio until the phone acknowledges receipt, then tracks the final result.
struct WatchOutboxClip: Codable, Equatable {
    let clipID: String
    let duration: TimeInterval
    let recordedAt: Date
    var acceptedByPhone: Bool? = nil

    static let directory: URL = {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("WatchClipOutbox", isDirectory: true)
    }()

    var audioURL: URL { audioURL(in: Self.directory) }
    var sidecarURL: URL { sidecarURL(in: Self.directory) }

    func audioURL(in directory: URL) -> URL {
        directory.appendingPathComponent("\(clipID).m4a")
    }

    func sidecarURL(in directory: URL) -> URL {
        directory.appendingPathComponent("\(clipID).json")
    }

    var metadata: [String: Any] {
        [
            ClipTransfer.Keys.clipID: clipID,
            ClipTransfer.Keys.duration: duration,
            ClipTransfer.Keys.recordedAt: recordedAt.timeIntervalSince1970,
            ClipTransfer.Keys.acceptsQueuedReceipt: true,
        ]
    }

    static func adopt(
        _ recording: WatchRecorder.Recording, in directory: URL = Self.directory
    ) throws -> WatchOutboxClip {
        let clip = WatchOutboxClip(
            clipID: captureID(for: recording.url) ?? UUID().uuidString,
            duration: recording.duration,
            recordedAt: recording.recordedAt)
        let fm = FileManager.default
        try prepareDirectory(at: directory)
        let audioURL = clip.audioURL(in: directory)
        let sidecarURL = clip.sidecarURL(in: directory)
        try JSONEncoder().encode(clip).write(to: sidecarURL, options: .atomic)
        do {
            try fm.moveItem(at: recording.url, to: audioURL)
        } catch {
            try? fm.removeItem(at: sidecarURL)
            throw error
        }
        return clip
    }

    static func newCaptureURL() throws -> URL {
        try prepareDirectory(at: directory)
        return directory.appendingPathComponent("capture-\(UUID().uuidString).m4a")
    }

    private static func captureID(for url: URL) -> String? {
        let name = url.deletingPathExtension().lastPathComponent
        guard name.hasPrefix("capture-") else { return nil }
        let id = String(name.dropFirst("capture-".count))
        return UUID(uuidString: id) == nil ? nil : id
    }

    /// Finalized captures remain here when moving them into the transfer queue fails.
    /// Call only while the recorder is idle.
    static func recoverCaptures() {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey])
        else { return }
        for url in entries where captureID(for: url) != nil {
            guard let audio = try? AVAudioFile(forReading: url) else { continue }
            let duration = Double(audio.length) / audio.processingFormat.sampleRate
            guard duration >= WatchRecorder.minimumDuration else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            let createdAt = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
            _ = try? adopt(.init(url: url, duration: duration, recordedAt: createdAt ?? .now))
        }
    }

    static func clip(withID id: String, in directory: URL = Self.directory) -> WatchOutboxClip? {
        guard UUID(uuidString: id) != nil else { return nil }
        return readClip(at: directory.appendingPathComponent("\(id).m4a"))
    }

    static func restoreAll(in directory: URL = Self.directory) -> [WatchOutboxClip] {
        let fm = FileManager.default
        try? prepareDirectory(at: directory)
        guard let entries = try? fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return entries
            .filter { $0.pathExtension == "m4a" }
            .compactMap(readClip(at:))
            .filter { clip in
                guard clip.acceptedByPhone == true else { return true }
                try? fm.removeItem(at: clip.audioURL(in: directory))
                return false
            }
            .sorted { $0.recordedAt < $1.recordedAt }
    }

    private static func readClip(at audio: URL) -> WatchOutboxClip? {
        let id = audio.deletingPathExtension().lastPathComponent
        let sidecar = audio.deletingPathExtension().appendingPathExtension("json")
        if let data = try? Data(contentsOf: sidecar) {
            if let clip = try? JSONDecoder().decode(Self.self, from: data), clip.clipID == id {
                return clip
            }
        }
        guard UUID(uuidString: id) != nil,
              FileManager.default.fileExists(atPath: audio.path) else { return nil }
        let date = (try? audio.resourceValues(forKeys: [.creationDateKey]))?.creationDate
        return WatchOutboxClip(clipID: id, duration: 0, recordedAt: date ?? .now)
    }

    static func needingTransfer(
        _ clips: [WatchOutboxClip], outstandingIDs: Set<String>
    ) -> [WatchOutboxClip] {
        clips.filter { !outstandingIDs.contains($0.clipID) }
    }

    func acknowledgePhoneReceipt(in directory: URL = Self.directory) throws {
        var accepted = self
        accepted.acceptedByPhone = true
        try JSONEncoder().encode(accepted).write(to: sidecarURL(in: directory), options: .atomic)
        // Keep only the receipt record. It lets us handle a final result after relaunch.
        try? FileManager.default.removeItem(at: audioURL(in: directory))
    }

    func discard(from directory: URL = Self.directory) {
        let fm = FileManager.default
        try? fm.removeItem(at: audioURL(in: directory))
        try? fm.removeItem(at: sidecarURL(in: directory))
    }

    private static func prepareDirectory(at directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var directoryURL = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directoryURL.setResourceValues(values)
    }
}
