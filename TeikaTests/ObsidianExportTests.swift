import SwiftData
import XCTest
@testable import Teika

/// The vault in these tests mirrors a real one: Unique note creator writing
/// `YYYY-MM-DD HHmm` notes to the root from `Templates/Journal Template`.
@MainActor
final class ObsidianExportTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private let en = Locale(identifier: "en_US_POSIX")
    /// 2026-11-05 14:32:09.250 UTC, a Thursday.
    private let date = Date(timeIntervalSince1970: 1_793_889_129.25)
    private var vault: URL!

    override func setUpWithError() throws {
        vault = FileManager.default.temporaryDirectory
            .appending(path: "vault-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: vault.appending(path: ".obsidian"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: vault.appending(path: "Templates"), withIntermediateDirectories: true)
        try write(".obsidian/zk-prefixer.json", #"""
            {"format": "YYYY-MM-DD HHmm", "folder": "/", "template": "Templates/Journal Template"}
            """#)
        try write(".obsidian/templates.json", #"{"folder": "Templates"}"#)
        try write("Templates/Journal Template.md", "---\ncreated: {{date}}\n---\n")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: vault)
    }

    // MARK: moment formats

    func testMomentFormatsCommonObsidianPatterns() {
        func f(_ format: String) -> String {
            MomentFormat.string(from: date, format: format, locale: en, timeZone: utc)
        }
        XCTAssertEqual(f("YYYY-MM-DD HHmm"), "2026-11-05 1432")
        XCTAssertEqual(f("YYYYMMDDHHmm"), "202611051432")
        XCTAssertEqual(f("YYYY-MM-DD"), "2026-11-05")
        XCTAssertEqual(f("HH:mm:ss.SSS"), "14:32:09.250")
        XCTAssertEqual(f("dddd, MMMM Do YYYY"), "Thursday, November 5th 2026")
        XCTAssertEqual(f("ddd D MMM YY"), "Thu 5 Nov 26")
        XCTAssertEqual(f("h:mm A"), "2:32 PM")
        XCTAssertEqual(f("GGGG-[W]WW"), "2026-W45")
        XCTAssertEqual(f("[Voice] YYYY"), "Voice 2026")
        XCTAssertEqual(f("Q"), "4")
        XCTAssertEqual(f("DDDD"), "309")
    }

    // MARK: settings and templates

    func testVaultSettingsFollowTheUniqueNoteCreator() {
        let settings = VaultNoteSettings.fromVault(
            uniqueNoteJSON: Data(#"{"format":"YYYY-MM-DD HHmm","folder":"/","template":"Templates/Journal Template"}"#.utf8),
            templatesJSON: Data(#"{"folder":"Templates"}"#.utf8))
        XCTAssertEqual(settings.filenameFormat, "YYYY-MM-DD HHmm")
        XCTAssertEqual(settings.resolvedFolder(for: date, timeZone: utc), "")
        XCTAssertEqual(settings.resolvedTemplatePath, "Templates/Journal Template.md")
        XCTAssertEqual(settings.dateFormat, "YYYY-MM-DD")
        XCTAssertEqual(settings.timeFormat, "HH:mm")
    }

    func testOverridesWinAndMissingSettingsFallBack() {
        let none = VaultNoteSettings.fromVault(uniqueNoteJSON: nil, templatesJSON: nil)
        XCTAssertEqual(none.filenameFormat, "YYYY-MM-DD HHmm")
        XCTAssertNil(none.resolvedTemplatePath)

        // Obsidian's own default when the plugin is set up without a format.
        let bare = VaultNoteSettings.fromVault(uniqueNoteJSON: Data("{}".utf8), templatesJSON: nil)
        XCTAssertEqual(bare.filenameFormat, "YYYYMMDDHHmm")

        let overridden = VaultNoteSettings.fromVault(
            uniqueNoteJSON: Data(#"{"format":"YYYY-MM-DD HHmm","folder":"/"}"#.utf8),
            templatesJSON: Data(#"{"dateFormat":"DD.MM.YYYY"}"#.utf8),
            overrides: .init(filenameFormat: "[Voice] YYYY-MM-DD HHmm", folder: "Inbox/{{date:YYYY}}/"))
        XCTAssertEqual(overridden.baseName(for: date, timeZone: utc), "Voice 2026-11-05 1432")
        XCTAssertEqual(overridden.resolvedFolder(for: date, timeZone: utc), "Inbox/2026")
        XCTAssertEqual(overridden.dateFormat, "DD.MM.YYYY")
    }

    func testTemplateRendersLikeObsidianAndPlacesTheTranscript() {
        let settings = VaultNoteSettings()
        let after = VaultNoteTemplate.render(
            template: "---\ncreated: {{date}}\n---", title: "2026-11-05 1432", date: date,
            settings: settings, timeZone: utc)
        XCTAssertEqual(after.content(with: "Call mom."), "---\ncreated: 2026-11-05\n---\nCall mom.")

        let placed = VaultNoteTemplate.render(
            template: "# {{title}}\n{{text}}\n\nat {{time}} on {{date:dddd}} {{unknown}}",
            title: "Note", date: date, settings: settings, timeZone: utc)
        XCTAssertEqual(
            placed.content(with: "Hello"), "# Note\nHello\n\nat 14:32 on Thursday {{unknown}}")

        XCTAssertEqual(
            VaultNoteTemplate.render(
                template: nil, title: "x", date: date, settings: settings
            ).content(with: "Just text"),
            "Just text")
    }

    func testFileNamesDropCharactersObsidianRejects() {
        XCTAssertEqual(VaultNoteTemplate.sanitizedName("a/b:c*d?e|f#g^h[i]"), "a-b-c-d-e-f-g-h-i-")
        XCTAssertEqual(VaultNoteTemplate.sanitizedName("..hidden"), "hidden")
    }

    // MARK: writer

    func testCreatesAUniqueNoteFromTheVaultsTemplate() throws {
        let writer = VaultWriter(root: vault, scoped: false)
        let first = try writer.create(text: "Buy oat milk.", date: date, overrides: .init(), timeZone: utc)
        let second = try writer.create(text: "Second thought.", date: date, overrides: .init(), timeZone: utc)

        XCTAssertEqual(first.path, "2026-11-05 1432.md")
        XCTAssertEqual(second.path, "2026-11-05 1432 2.md")
        XCTAssertEqual(try read(first.path), "---\ncreated: 2026-11-05\n---\nBuy oat milk.")
        XCTAssertEqual(try read(second.path), "---\ncreated: 2026-11-05\n---\nSecond thought.")
    }

    func testFolderOverrideIsCreated() throws {
        let writer = VaultWriter(root: vault, scoped: false)
        let record = try writer.create(
            text: "x", date: date, overrides: .init(folder: "Inbox/Voice"), timeZone: utc)
        XCTAssertEqual(record.path, "Inbox/Voice/2026-11-05 1432.md")
        XCTAssertEqual(try read(record.path), "---\ncreated: 2026-11-05\n---\nx")
    }

    func testUpdatesOnlyAFileNobodyElseChanged() throws {
        let writer = VaultWriter(root: vault, scoped: false)
        let record = try writer.create(text: "First draft", date: date, overrides: .init(), timeZone: utc)

        guard case .saved(let updated) = try writer.update(record, text: "First draft, fixed") else {
            return XCTFail("expected a save")
        }
        XCTAssertEqual(try read(record.path), "---\ncreated: 2026-11-05\n---\nFirst draft, fixed")

        try write(record.path, "---\ncreated: 2026-11-05\n---\nEdited in Obsidian")
        XCTAssertEqual(try writer.update(updated, text: "Teika again"), .editedElsewhere)
        XCTAssertEqual(try read(record.path), "---\ncreated: 2026-11-05\n---\nEdited in Obsidian")
    }

    func testFollowsANoteRenamedInObsidianAndReportsDeletedOnes() throws {
        let writer = VaultWriter(root: vault, scoped: false)
        let record = try writer.create(text: "Trip idea", date: date, overrides: .init(), timeZone: utc)
        try FileManager.default.moveItem(
            at: vault.appending(path: record.path), to: vault.appending(path: "Trip idea.md"))

        guard case .saved(let followed) = try writer.update(record, text: "Trip idea: Lisbon") else {
            return XCTFail("expected the renamed file to be found")
        }
        XCTAssertEqual(followed.path, "Trip idea.md")
        XCTAssertEqual(try read("Trip idea.md"), "---\ncreated: 2026-11-05\n---\nTrip idea: Lisbon")

        try FileManager.default.removeItem(at: vault.appending(path: "Trip idea.md"))
        XCTAssertEqual(try writer.update(followed, text: "gone"), .missing)
    }

    func testAnEditSavedDuringAnUpdateIsNotOverwritten() throws {
        var writer = VaultWriter(root: vault, scoped: false)
        let record = try writer.create(text: "Draft", date: date, overrides: .init(), timeZone: utc)
        let url = vault.appending(path: record.path)
        let edit = "---\ncreated: 2026-11-05\n---\nEdited in Obsidian"
        let editSaved = DispatchSemaphore(value: 0)
        // Obsidian saves the file while Teika has checked it and is about to write. The
        // coordinated save has to wait for Teika's write, then land after it.
        writer.willWrite = {
            DispatchQueue.global().async {
                var error: NSError?
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) {
                    try? Data(edit.utf8).write(to: $0, options: .atomic)
                }
                editSaved.signal()
            }
            Thread.sleep(forTimeInterval: 0.3)
        }

        guard case .saved(let updated) = try writer.update(record, text: "Draft, fixed") else {
            return XCTFail("expected a save")
        }
        XCTAssertEqual(editSaved.wait(timeout: .now() + 5), .success)
        XCTAssertEqual(try read(record.path), edit, "the edit saved meanwhile must survive")

        writer.willWrite = nil
        XCTAssertEqual(try writer.update(updated, text: "Teika again"), .editedElsewhere)
        XCTAssertEqual(try read(record.path), edit)
    }

    func testCreatingAPlannedNoteAgainReusesItsFile() throws {
        let writer = VaultWriter(root: vault, scoped: false)
        let planned = try writer.plan(text: "Buy oat milk.", date: date, overrides: .init(), timeZone: utc)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appending(path: planned.path).path))

        XCTAssertEqual(try writer.create(planned, text: "Buy oat milk."), .saved(planned))
        XCTAssertEqual(try writer.create(planned, text: "Buy oat milk."), .saved(planned))
        XCTAssertEqual(try markdownFiles(), ["2026-11-05 1432.md"])

        try write(planned.path, "Someone else's note")
        XCTAssertEqual(try writer.create(planned, text: "Buy oat milk."), .nameTaken)
        XCTAssertEqual(try read(planned.path), "Someone else's note")
    }

    // MARK: exporter

    func testNewNotesAndEditsReachTheVault() async throws {
        let (store, exporter) = try makeExporter()
        let note = try store.add(text: "Remember the dentist", createdAt: date)
        await exporter.flush()

        XCTAssertEqual(note.vaultState, .saved)
        let path = try XCTUnwrap(note.vaultPath)
        XCTAssertTrue(try read(path).hasSuffix("---\nRemember the dentist"))
        XCTAssertEqual(exporter.createdSerial, 1)

        note.text = "Remember the dentist on Friday"
        exporter.noteEdited(note, delay: .milliseconds(10))
        await exporter.flush()
        XCTAssertTrue(try read(path).hasSuffix("---\nRemember the dentist on Friday"))
        XCTAssertEqual(exporter.createdSerial, 1, "an edit must not create a second file")

        try write(path, "changed in Obsidian")
        note.text = "Teika edit"
        exporter.noteEdited(note, delay: .zero)
        await exporter.flush()
        XCTAssertEqual(note.vaultState, .editedElsewhere)
        XCTAssertEqual(try read(path), "changed in Obsidian")

        exporter.saveAsNewNote(note)
        await exporter.flush()
        XCTAssertEqual(note.vaultState, .saved)
        XCTAssertNotEqual(note.vaultPath, path)
        XCTAssertTrue(try read(try XCTUnwrap(note.vaultPath)).hasSuffix("---\nTeika edit"))
    }

    func testAFileWrittenBeforeAnInterruptionIsReusedOnRetry() async throws {
        let crash = CrashSwitch()
        let (store, exporter) = try makeExporter { [vault] in
            var writer = VaultWriter(root: vault!, scoped: false)
            // The file is written, then Teika stops before it can record that.
            if crash.armed {
                crash.armed = false
                writer.didWrite = { throw CocoaError(.fileWriteUnknown) }
            }
            return writer
        }
        let note = try store.add(text: "Remember the dentist", createdAt: date)
        await exporter.flush()
        XCTAssertEqual(note.vaultState, .failed)
        // The exporter names files in the device's time zone, so take the name it chose.
        let files = try markdownFiles()
        XCTAssertEqual(files.count, 1)
        let path = try XCTUnwrap(files.first)

        await exporter.flush()
        XCTAssertEqual(note.vaultState, .saved)
        XCTAssertEqual(note.vaultPath, path)
        XCTAssertEqual(try markdownFiles(), [path], "the retry must not add a second file")
        XCTAssertEqual(exporter.createdSerial, 1)

        note.text = "Remember the dentist on Friday"
        exporter.noteEdited(note, delay: .zero)
        await exporter.flush()
        XCTAssertEqual(try markdownFiles(), [path])
        XCTAssertTrue(try read(path).hasSuffix("---\nRemember the dentist on Friday"))
    }

    func testAFileWrittenJustBeforeTeikaIsKilledIsReusedAfterRelaunch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let live = folder.appending(path: "live")
        let killed = folder.appending(path: "killed")
        for dir in [live, killed] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = UserDefaults(suiteName: "obsidian-\(UUID().uuidString)")!
        defaults.set(true, forKey: ObsidianExporter.enabledKey)
        defaults.set(Data([1]), forKey: ObsidianExporter.bookmarkKey)
        let store = try NoteStore(defaults: defaults, storeURL: live.appending(path: "notes.store"))
        // The moment the note's file is written, copy the store as it is on disk: what
        // Teika would find on relaunch if it had been killed right then.
        let exporter = ObsidianExporter(store: store) { [vault] in
            var writer = VaultWriter(root: vault!, scoped: false)
            writer.didWrite = {
                for name in ["notes.store", "notes.store-wal"] {
                    try? FileManager.default.copyItem(
                        at: live.appending(path: name), to: killed.appending(path: name))
                }
            }
            return writer
        }
        _ = try store.add(text: "Remember the dentist", createdAt: date)
        await exporter.flush()
        let files = try markdownFiles()
        XCTAssertEqual(files.count, 1)
        let path = try XCTUnwrap(files.first)

        let relaunched = try NoteStore(defaults: defaults, storeURL: killed.appending(path: "notes.store"))
        let restarted = ObsidianExporter(store: relaunched) { [vault] in VaultWriter(root: vault!, scoped: false) }
        let note = try XCTUnwrap(relaunched.container.mainContext.fetch(FetchDescriptor<Note>()).first)
        XCTAssertEqual(note.vaultState, .pending, "the kill came before the save was recorded")
        await restarted.flush()

        XCTAssertEqual(note.vaultState, .saved)
        XCTAssertEqual(note.vaultPath, path)
        XCTAssertEqual(try markdownFiles(), [path], "the relaunch must not add a second file")
        XCTAssertTrue(try read(path).hasSuffix("---\nRemember the dentist"))
    }

    func testNotesFromBeforeTheVaultWasSetUpStayOut() async throws {
        let defaults = UserDefaults(suiteName: "obsidian-\(UUID().uuidString)")!
        let store = try NoteStore(inMemory: true, defaults: defaults)
        let old = try store.add(text: "Before", createdAt: date)
        store.setExportDestination(.obsidian)
        let beforeChoosing = try store.add(text: "Before choosing the folder", createdAt: date)
        defaults.set(Data([1]), forKey: ObsidianExporter.bookmarkKey)
        let exporter = ObsidianExporter(store: store) { [vault] in VaultWriter(root: vault!, scoped: false) }
        await exporter.flush()
        XCTAssertNil(old.vaultState)
        XCTAssertNil(old.vaultPath)
        XCTAssertNil(beforeChoosing.vaultState)
        XCTAssertNil(beforeChoosing.exportState)

        exporter.send(old)
        await exporter.flush()
        XCTAssertEqual(old.vaultState, .saved)
    }

    func testDestinationMigratesLegacyPreferencesOnce() throws {
        let scenarios: [(task: String?, vaultEnabled: Bool, hasVault: Bool, expected: NoteExportDestination)] = [
            (nil, false, false, .off),
            ("reminders", false, false, .reminders),
            ("things", false, true, .things),
            ("things", true, false, .things),
            ("off", true, true, .obsidian),
            ("reminders", true, true, .obsidian),
            ("things", true, true, .obsidian),
        ]
        for scenario in scenarios {
            let suite = "obsidian-migration-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(scenario.task, forKey: TaskExportCoordinator.appKey)
            defaults.set(scenario.vaultEnabled, forKey: ObsidianExporter.enabledKey)
            if scenario.hasVault { defaults.set(Data([1]), forKey: ObsidianExporter.bookmarkKey) }

            let store = try NoteStore(inMemory: true, defaults: defaults)
            XCTAssertEqual(store.exportDestination, scenario.expected)
            store.setExportDestination(.off)

            let relaunched = try NoteStore(inMemory: true, defaults: defaults)
            XCTAssertEqual(relaunched.exportDestination, .off)
            XCTAssertEqual(defaults.data(forKey: ObsidianExporter.bookmarkKey) != nil, scenario.hasVault)
        }
    }

    func testSwitchingDestinationsPreservesQueuedExportsForTheirOriginalDestination() async throws {
        let (store, obsidian) = try makeExporter()
        var attemptedTasks = 0
        let tasks = TaskExportCoordinator(store: store, openURL: { _ in
            attemptedTasks += 1
            return true
        })

        tasks.setExportDestination(.things)
        let taskPhone = try store.add(text: "Task app from phone")
        let taskWatch = try store.addWatchNote(text: "Task app from Watch", createdAt: date, clipID: "task").note
        tasks.setExportDestination(.obsidian)

        tasks.updateAvailability(isActive: true, canDispatch: true)
        await tasks.deliverNextIfPossible()
        XCTAssertEqual(attemptedTasks, 0)
        for note in [taskPhone, taskWatch] {
            XCTAssertEqual(note.exportState, .pending)
            XCTAssertEqual(note.exportApp, .things)
            XCTAssertNil(note.vaultState)
        }

        let vaultPhone = try store.add(text: "Vault from phone")
        let vaultWatch = try store.addWatchNote(text: "Vault from Watch", createdAt: date, clipID: "vault").note
        tasks.setExportDestination(.off)
        await obsidian.flush()
        for note in [vaultPhone, vaultWatch] {
            XCTAssertNil(note.exportState)
            XCTAssertEqual(note.vaultState, .pending)
        }
        XCTAssertTrue(try markdownFiles().isEmpty)

        tasks.setExportDestination(.obsidian)
        await obsidian.flush()
        XCTAssertEqual(vaultPhone.vaultState, .saved)
        XCTAssertEqual(vaultWatch.vaultState, .saved)
        XCTAssertEqual(try markdownFiles().count, 2)

        tasks.setExportDestination(.reminders)
        await tasks.deliverNextIfPossible()
        XCTAssertEqual(attemptedTasks, 1)
        XCTAssertEqual(taskWatch.exportState, .inFlight)
        XCTAssertEqual(taskWatch.exportApp, .things)
    }

    func testSwitchingVaultsAndDisconnectingKeepObsidianSelected() throws {
        let suite = "obsidian-switch-vault-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = try NoteStore(inMemory: true, defaults: defaults)
        store.setExportDestination(.obsidian)
        let exporter = ObsidianExporter(store: store) { [vault] in VaultWriter(root: vault!, scoped: false) }

        let secondFolder = vault.appending(path: "Another Vault")
        try FileManager.default.createDirectory(at: secondFolder, withIntermediateDirectories: false)
        exporter.chooseVault(vault)
        XCTAssertEqual(exporter.vaultName, vault.lastPathComponent)
        let firstBookmark = try XCTUnwrap(defaults.data(forKey: ObsidianExporter.bookmarkKey))
        exporter.overrides.folder = "Notes"

        exporter.chooseVault(secondFolder)
        XCTAssertEqual(exporter.vaultName, "Another Vault")
        XCTAssertNotEqual(defaults.data(forKey: ObsidianExporter.bookmarkKey), firstBookmark)
        XCTAssertTrue(exporter.isEnabled)
        XCTAssertEqual(exporter.overrides.folder, "Notes")

        exporter.removeVault()
        XCTAssertEqual(store.exportDestination, .obsidian)
        XCTAssertFalse(exporter.isEnabled)
        XCTAssertNil(defaults.data(forKey: ObsidianExporter.bookmarkKey))
        XCTAssertNil(try store.add(text: "After disconnecting").vaultState)
    }

    // MARK: helpers

    private func makeExporter(
        writer: (@MainActor @Sendable () -> VaultWriter?)? = nil
    ) throws -> (NoteStore, ObsidianExporter) {
        let defaults = UserDefaults(suiteName: "obsidian-\(UUID().uuidString)")!
        defaults.set(true, forKey: ObsidianExporter.enabledKey)
        // Any bookmark counts as set up; the injected writer stands in for it.
        defaults.set(Data([1]), forKey: ObsidianExporter.bookmarkKey)
        let store = try NoteStore(inMemory: true, defaults: defaults)
        let exporter = ObsidianExporter(
            store: store, writer: writer ?? { [vault] in VaultWriter(root: vault!, scoped: false) })
        return (store, exporter)
    }

    private func markdownFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: vault.path(percentEncoded: false))
            .filter { $0.hasSuffix(".md") }.sorted()
    }

    private func write(_ path: String, _ text: String) throws {
        try Data(text.utf8).write(to: vault.appending(path: path))
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: vault.appending(path: path), encoding: .utf8)
    }
}

@MainActor
private final class CrashSwitch {
    var armed = true
}
