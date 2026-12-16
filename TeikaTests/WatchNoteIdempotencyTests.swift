import SwiftData
import XCTest
@testable import Teika

@MainActor
final class WatchNoteIdempotencyTests: XCTestCase {
    func testFailedInsertLeavesNoNoteToAcknowledgeAndCanBeRetried() throws {
        enum WriteFailure: Error { case injected }
        var failsNextSave = true
        let store = try NoteStore(inMemory: true, save: { context in
            if failsNextSave {
                failsNextSave = false
                throw WriteFailure.injected
            }
            try context.save()
        })
        let date = Date(timeIntervalSince1970: 123)
        XCTAssertThrowsError(try store.addWatchNote(text: "First attempt", createdAt: date, clipID: "clip"))
        XCTAssertNil(try store.note(forWatchClipID: "clip"))
        XCTAssertTrue(try store.addWatchNote(text: "Retry", createdAt: date, clipID: "clip").inserted)
        XCTAssertFalse(try store.addWatchNote(text: "Redelivery", createdAt: date, clipID: "clip").inserted)
        XCTAssertEqual(try store.container.mainContext.fetchCount(FetchDescriptor<Note>()), 1)
    }

    func testDuplicateClipIDCreatesExactlyOneNote() throws {
        let store = try NoteStore(inMemory: true)
        let timestamp = Date(timeIntervalSince1970: 123)

        let first = try store.addWatchNote(
            text: "First transcript", createdAt: timestamp, clipID: "clip-1")
        let duplicate = try store.addWatchNote(
            text: "Duplicate transcript", createdAt: timestamp, clipID: "clip-1")

        XCTAssertTrue(first.inserted)
        XCTAssertFalse(duplicate.inserted)
        XCTAssertEqual(duplicate.note.text, "First transcript")
        XCTAssertEqual(
            try store.container.mainContext.fetchCount(FetchDescriptor<Note>()), 1)
    }
}
