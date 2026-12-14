import Foundation
import XCTest
@testable import Teika

final class WatchNoteInboxTests: XCTestCase {
    @MainActor
    func testClipReferenceSurvivesRelaunchAndIsConsumedOnce() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        WatchNoteInbox(defaults: defaults).deliver(clipID: "clip")
        let restored = WatchNoteInbox(defaults: defaults)
        XCTAssertEqual(restored.take(), .note(clipID: "clip"))
        XCTAssertNil(WatchNoteInbox(defaults: defaults).pending)
    }
}
