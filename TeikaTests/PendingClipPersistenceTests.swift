import XCTest
@testable import Teika

final class PendingClipPersistenceTests: XCTestCase {
    func testReceivedClipRestoresAfterProcessTermination() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let clip = PendingClip(
            clipID: "watch-1", recordedAt: Date(timeIntervalSince1970: 123))
        try Data([1, 2, 3]).write(to: clip.audioURL(in: directory))
        try JSONEncoder().encode(clip).write(to: clip.sidecarURL(in: directory))

        XCTAssertEqual(PendingClip.restoreAll(in: directory), [clip])
    }

    func testAudioWithoutSidecarRestoresAndRetryRepairsMetadata() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let clip = PendingClip(clipID: UUID().uuidString, recordedAt: Date(timeIntervalSince1970: 123))
        let original = Data([1, 2, 3])
        try original.write(to: clip.audioURL(in: directory))

        XCTAssertEqual(PendingClip.restoreAll(in: directory).map(\.clipID), [clip.clipID])
        let retry = directory.appendingPathComponent("retry.m4a")
        try Data([4, 5]).write(to: retry)
        XCTAssertEqual(try PendingClip.adopt(from: retry, clip: clip, in: directory), clip)
        XCTAssertEqual(PendingClip.restoreAll(in: directory), [clip])
        XCTAssertEqual(try Data(contentsOf: clip.audioURL(in: directory)), original)
    }

    func testSidecarWithoutAudioIsNotRestored() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let clip = PendingClip(
            clipID: "missing", recordedAt: Date(timeIntervalSince1970: 123))
        try JSONEncoder().encode(clip).write(to: clip.sidecarURL(in: directory))

        XCTAssertTrue(PendingClip.restoreAll(in: directory).isEmpty)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: clip.sidecarURL(in: directory).path))
    }
}
