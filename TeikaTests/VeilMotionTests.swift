import XCTest
@testable import Teika

final class VeilMotionTests: XCTestCase {
    @MainActor
    func testVeilRespondsToSpeechAndSettlesAfterRecording() {
        var motion = VeilMotion()
        let config = OrbConfig.veil
        let dt: Float = 1 / 60
        for _ in 0..<60 { motion.step(dt: dt, recording: false, input: 1, config: config) }
        XCTAssertEqual(motion.phase, 0.14, accuracy: 0.001)
        XCTAssertEqual(motion.voice, 0)
        XCTAssertEqual(motion.particleCount(config), 72000)
        let idlePhase = motion.phase
        for _ in 0..<60 { motion.step(dt: dt, recording: true, input: 0, config: config) }
        XCTAssertGreaterThan(motion.phase - idlePhase, 0.6)
        XCTAssertEqual(motion.voice, 0)
        for _ in 0..<6 { motion.step(dt: dt, recording: true, input: 0.8, config: config) }
        XCTAssertGreaterThan(motion.voice, 0.8)
        XCTAssertLessThan(motion.body, motion.voice)
        XCTAssertGreaterThan(motion.particleCount(config), 72000)
        for _ in 0..<120 { motion.step(dt: dt, recording: false, input: 1, config: config) }
        XCTAssertLessThan(motion.live, 0.001)
        XCTAssertLessThan(motion.voice, 0.001)
        XCTAssertLessThan(motion.body, 0.005)
    }
}
