import Foundation
import Observation
import SwiftData

/// Owns the note database.
///
/// This exists because notes no longer only arrive while a view is on screen: a clip
/// from the watch can land in an app that iOS launched into the background, where
/// `ContentView` never appears and there is no view lifecycle for SwiftData's autosave
/// to ride on. So the container is created at app launch and every write goes through
/// here with an explicit `save()`.
@MainActor
@Observable
final class NoteStore {
    struct WatchInsert {
        let note: Note
        let inserted: Bool
    }

    let container: ModelContainer
    let defaults: UserDefaults
    private let save: (ModelContext) throws -> Void
    private(set) var exportDestination: NoteExportDestination
    @ObservationIgnored var onNoteSaved: (() -> Void)?
    /// Separate from `onNoteSaved`, which the task exporter owns.
    @ObservationIgnored var onVaultNoteSaved: (() -> Void)?

    init(
        inMemory: Bool = false, defaults: UserDefaults = .standard, storeURL: URL? = nil,
        save: @escaping (ModelContext) throws -> Void = { try $0.save() }
    ) throws {
        self.save = save
        self.defaults = defaults
        let configuration: ModelConfiguration
        if let storeURL {
            configuration = ModelConfiguration(url: storeURL)
        } else {
            configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        }
        container = try ModelContainer(for: Note.self, configurations: configuration)
        exportDestination = NoteExportDestination.load(from: defaults)
    }

    func setExportDestination(_ destination: NoteExportDestination) {
        defaults.set(destination.rawValue, forKey: NoteExportDestination.preferenceKey)
        exportDestination = destination
    }

    @discardableResult
    func add(text: String, createdAt: Date = .now) throws -> Note {
        let note = Note(text: text, createdAt: createdAt)
        prepareExport(note)
        try insert(note)
        return note
    }

    func note(forWatchClipID clipID: String) throws -> Note? {
        let descriptor = FetchDescriptor<Note>(
            predicate: #Predicate { note in note.watchClipID == clipID })
        return try container.mainContext.fetch(descriptor).first
    }

    /// Returns the existing note when WatchConnectivity retries a clip that was already
    /// saved. Only the first delivery changes the library.
    func addWatchNote(text: String, createdAt: Date, clipID: String) throws -> WatchInsert {
        if let note = try note(forWatchClipID: clipID) {
            return WatchInsert(note: note, inserted: false)
        }
        let note = Note(text: text, createdAt: createdAt, watchClipID: clipID)
        prepareExport(note)
        try insert(note)
        return WatchInsert(note: note, inserted: true)
    }

    private func insert(_ note: Note) throws {
        let context = container.mainContext
        context.insert(note)
        do {
            try save(context)
        } catch {
            // Remove only this failed insert. Other edits may be pending here.
            context.delete(note)
            throw error
        }
        onNoteSaved?()
        onVaultNoteSaved?()
    }

    private func prepareExport(_ note: Note) {
        if exportDestination == .obsidian {
            if defaults.data(forKey: ObsidianExporter.bookmarkKey) != nil {
                note.vaultState = .pending
            }
            return
        }
        let app = exportDestination.taskApp
        guard app != .off else { return }
        note.taskExportAppRaw = app.rawValue
        note.thingsExportID = UUID().uuidString
        note.exportState = .pending
    }
}
