import Foundation
import Observation

/// Holds the last Watch result across background launches. The note stays in SwiftData.
@MainActor
@Observable
final class WatchNoteInbox {
    enum Handoff: Equatable {
        case note(clipID: String)
        case legacyText(String)
    }

    private static let key = "watchNoteInbox.pendingText"
    private let defaults: UserDefaults
    private(set) var pending: Handoff?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let clipID = defaults.dictionary(forKey: Self.key)?["clipID"] as? String {
            pending = .note(clipID: clipID)
        } else if let text = defaults.string(forKey: Self.key) {
            pending = .legacyText(text)
        }
    }

    func deliver(clipID: String) {
        defaults.set(["clipID": clipID], forKey: Self.key)
        pending = .note(clipID: clipID)
    }

    func take() -> Handoff? {
        defer {
            pending = nil
            defaults.removeObject(forKey: Self.key)
        }
        return pending
    }
}
