import CryptoKit
import Foundation

/// What Teika remembers about the file it wrote for a note, so later edits can be
/// written back to the same file, and only while nobody else has changed it.
nonisolated struct VaultRecord: Equatable, Sendable {
    /// Vault-relative path, e.g. `Inbox/2026-11-05 1432.md`.
    var path: String
    var prefix: String
    var suffix: String
    /// SHA-256 of the file exactly as Teika last wrote it.
    var hash: String
    var byteCount: Int
}

nonisolated enum VaultWriteResult: Equatable, Sendable {
    /// Written (or already identical). Carries the record for the file as it is now.
    case saved(VaultRecord)
    /// The file changed outside Teika since Teika last wrote it. Left untouched.
    case editedElsewhere
    /// The file is gone and no renamed copy was found next to it.
    case missing
    /// A new note's planned name is now used by another file. Plan it again.
    case nameTaken
}

nonisolated enum VaultWriteError: Error, Equatable {
    case noAccess
    case couldNotCreate
}

/// Reads and writes notes in a vault folder. All file access is coordinated, so it is
/// safe against iCloud Drive and Obsidian touching the same files, and it is meant to
/// run off the main thread: a coordinated read of a file iCloud has not downloaded yet
/// waits for the download.
nonisolated struct VaultWriter: Sendable {
    static let uniqueNoteSettingsPath = ".obsidian/zk-prefixer.json"
    static let templatesSettingsPath = ".obsidian/templates.json"

    let root: URL
    /// Called around each operation; a security-scoped URL needs it, a plain one does not.
    var scoped: Bool = true
    #if DEBUG
    /// For tests: called inside the coordinated operation just before and just after a
    /// note's bytes are written.
    var willWrite: (@Sendable () -> Void)?
    var didWrite: (@Sendable () throws -> Void)?
    #endif

    // MARK: Settings

    func settings(overrides: VaultNoteSettings.Overrides) throws -> VaultNoteSettings {
        try access {
            VaultNoteSettings.fromVault(
                uniqueNoteJSON: try read(Self.uniqueNoteSettingsPath),
                templatesJSON: try read(Self.templatesSettingsPath),
                overrides: overrides)
        }
    }

    // MARK: Notes

    /// Creates a new, uniquely named note. Never replaces an existing file: a clash
    /// gets ` 2`, ` 3`, … appended, which Obsidian itself does not do.
    func create(
        text: String, date: Date, overrides: VaultNoteSettings.Overrides,
        timeZone: TimeZone = .current
    ) throws -> VaultRecord {
        for _ in 1...20 {
            let planned = try plan(text: text, date: date, overrides: overrides, timeZone: timeZone)
            if case .saved(let record) = try create(planned, text: text) { return record }
        }
        throw VaultWriteError.couldNotCreate
    }

    /// Picks the name and content for a new note without writing anything, so the
    /// caller can remember the file before it exists and find it again after an
    /// interruption. Write it with `create(_:text:)`.
    func plan(
        text: String, date: Date, overrides: VaultNoteSettings.Overrides,
        timeZone: TimeZone = .current
    ) throws -> VaultRecord {
        try access {
            let settings = VaultNoteSettings.fromVault(
                uniqueNoteJSON: try read(Self.uniqueNoteSettingsPath),
                templatesJSON: try read(Self.templatesSettingsPath),
                overrides: overrides)
            let template = try settings.resolvedTemplatePath
                .flatMap { try read($0) }
                .flatMap { String(data: $0, encoding: .utf8) }
            let folder = settings.resolvedFolder(for: date, timeZone: timeZone)
            let base = settings.baseName(for: date, timeZone: timeZone)

            for attempt in 1...500 {
                let name = attempt == 1 ? base : "\(base) \(attempt)"
                let path = folder.isEmpty ? "\(name).md" : "\(folder)/\(name).md"
                guard !exists(path) else { continue }
                // `{{title}}` is the note's name, as in Obsidian, so render per attempt.
                let rendered = VaultNoteTemplate.render(
                    template: template, title: name, date: date, settings: settings,
                    timeZone: timeZone)
                let data = Data(rendered.content(with: text).utf8)
                return VaultRecord(
                    path: path, prefix: rendered.prefix, suffix: rendered.suffix,
                    hash: Self.hash(data), byteCount: data.count)
            }
            throw VaultWriteError.couldNotCreate
        }
    }

    /// Writes a planned note. Safe to repeat: when the file is already there with exactly
    /// the planned content (an earlier attempt wrote it, then Teika was interrupted before
    /// recording that), it is reused. The file appears complete or not at all, so an
    /// interrupted write never leaves a partial note behind.
    func create(_ planned: VaultRecord, text: String) throws -> VaultWriteResult {
        try access {
            let data = Data((planned.prefix + text + planned.suffix).utf8)
            try FileManager.default.createDirectory(
                at: url(planned.path).deletingLastPathComponent(), withIntermediateDirectories: true)
            return try readThenWrite(planned.path) { current, write in
                if let current {
                    return Self.hash(current) == Self.hash(data) ? .saved(planned) : .nameTaken
                }
                return try write(data, .createNew) ? .saved(planned) : .nameTaken
            }
        }
    }

    /// Rewrites the transcript in a file Teika created, unless it was changed elsewhere.
    /// A file renamed in place (same folder, same content) is followed to its new name.
    func update(_ record: VaultRecord, text: String) throws -> VaultWriteResult {
        try access {
            var record = record
            // Looking for a renamed copy happens outside the coordinated write; that is
            // fine, since the content is checked again inside it before anything is written.
            if !exists(record.path) {
                guard let renamed = try findRenamed(record) else { return .missing }
                record.path = renamed
            }
            let data = Data((record.prefix + text + record.suffix).utf8)
            let newHash = Self.hash(data)
            // The check and the write are one coordinated operation: a coordinated save
            // from elsewhere (iCloud Drive bringing in an edit made in Obsidian on another
            // device, say) waits for this write and lands after it. A writer that does not
            // coordinate can only slip into the moment between this check and the write.
            return try readThenWrite(record.path) { current, write in
                guard let current else { return .missing }
                let currentHash = Self.hash(current)
                if currentHash != newHash {
                    guard currentHash == record.hash else { return .editedElsewhere }
                    _ = try write(data, .replace)
                }
                record.hash = newHash
                record.byteCount = data.count
                return .saved(record)
            }
        }
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: File access

    private func access<T>(_ body: () throws -> T) throws -> T {
        if scoped {
            guard root.startAccessingSecurityScopedResource() else { throw VaultWriteError.noAccess }
        }
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private func url(_ path: String) -> URL {
        root.appending(path: path, directoryHint: .notDirectory)
    }

    /// Nil when the file does not exist.
    private func read(_ path: String) throws -> Data? {
        let url = url(path)
        guard exists(path) else { return nil }
        var coordinationError: NSError?
        var result: Result<Data?, Error> = .success(nil)
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try Self.contents(of: url) }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    /// iCloud Drive can stand a file in for a `.Name.md.icloud` placeholder until it
    /// downloads; either one means the name is taken.
    private func exists(_ path: String) -> Bool {
        let url = url(path)
        let placeholder = url.deletingLastPathComponent()
            .appending(path: ".\(url.lastPathComponent).icloud", directoryHint: .notDirectory)
        let fm = FileManager.default
        return fm.fileExists(atPath: url.path(percentEncoded: false))
            || fm.fileExists(atPath: placeholder.path(percentEncoded: false))
    }

    private enum WriteMode {
        /// Atomically replace the file.
        case replace
        /// Create the file complete, or report that the name is taken.
        case createNew
    }

    /// Reads a file (nil when there is none) and lets `body` write it, as one coordinated
    /// read-then-write: no other coordinated writer, such as iCloud Drive or a file
    /// provider, can change the file between the read and the write. `write` returns false
    /// when `.createNew` finds the name taken.
    private func readThenWrite<T>(
        _ path: String,
        _ body: (_ current: Data?, _ write: (Data, WriteMode) throws -> Bool) throws -> T
    ) throws -> T {
        let url = url(path)
        var coordinationError: NSError?
        var result: Result<T, Error> = .failure(VaultWriteError.couldNotCreate)
        NSFileCoordinator().coordinate(
            readingItemAt: url, options: [], writingItemAt: url, options: .forReplacing,
            error: &coordinationError
        ) { readURL, writeURL in
            result = Result {
                try body(try Self.contents(of: readURL)) { data, mode in
                    #if DEBUG
                    willWrite?()
                    #endif
                    let written: Bool
                    switch mode {
                    case .replace:
                        try data.write(to: writeURL, options: .atomic)
                        written = true
                    case .createNew:
                        written = try Self.createExclusively(data, at: writeURL)
                    }
                    #if DEBUG
                    if written { try didWrite?() }
                    #endif
                    return written
                }
            }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    /// Writes to a hidden temporary file next to the target, then renames it into place
    /// only if nothing is there yet, so the note appears whole or not at all. False when
    /// the name is taken.
    private static func createExclusively(_ data: Data, at url: URL) throws -> Bool {
        let temporary = url.deletingLastPathComponent().appending(
            path: ".\(url.lastPathComponent).\(UUID().uuidString).tmp", directoryHint: .notDirectory)
        try data.write(to: temporary)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let failure: Int32? = temporary.withUnsafeFileSystemRepresentation { from in
            url.withUnsafeFileSystemRepresentation { to in
                renamex_np(from!, to!, UInt32(RENAME_EXCL)) == 0 ? nil : errno
            }
        }
        switch failure {
        case nil: return true
        case EEXIST?: return false
        case ENOTSUP?, EINVAL?:
            // A volume without exclusive rename: fall back to a plain exclusive create.
            do { try data.write(to: url, options: .withoutOverwriting) }
            catch CocoaError.fileWriteFileExists { return false }
            return true
        case let code?:
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }

    /// Nil when the file does not exist.
    private static func contents(of url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    /// Obsidian renames a note in place. Look for a Markdown file in the same folder with
    /// exactly the content Teika last wrote.
    private func findRenamed(_ record: VaultRecord) throws -> String? {
        let folderPath = (record.path as NSString).deletingLastPathComponent
        let folder = folderPath.isEmpty ? root : root.appending(path: folderPath, directoryHint: .isDirectory)
        let candidates = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for candidate in candidates where candidate.pathExtension.lowercased() == "md" {
            let size = (try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
            guard size == record.byteCount else { continue }
            let path = folderPath.isEmpty
                ? candidate.lastPathComponent : "\(folderPath)/\(candidate.lastPathComponent)"
            if let data = try read(path), Self.hash(data) == record.hash { return path }
        }
        return nil
    }
}
