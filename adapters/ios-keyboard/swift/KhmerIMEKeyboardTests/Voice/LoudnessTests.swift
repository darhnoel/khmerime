import XCTest
@testable import KhmerIMEKeyboard

final class LoudnessTests: XCTestCase {
    private var loudness = Loudness()

    private func add(_ level: Float, times: Int = 1) {
        for _ in 0..<times { loudness.add(level) }
    }

    func test_steadyNoise_isNoSpeech() {
        for noise: Float in [0, 0.0003, 0.02] {
            add(noise, times: 60)
            XCTAssertFalse(loudness.isSpeech, "noise \(noise)")
            XCTAssertEqual(loudness.height, Loudness.flat)
        }
    }

    func test_speech_standsOutFromTheRoom_quietOrLoudMicrophone() {
        for scale: Float in [1, 40] {
            add(0.0002 * scale, times: 60)
            add(0.0015 * scale)
            XCTAssertTrue(loudness.isSpeech, "scale \(scale)")
            XCTAssertGreaterThan(loudness.height, 0.4)
        }
    }

    func test_height_staysInsideTheRow() {
        add(0, times: 10)
        add(1)
        XCTAssertEqual(loudness.height, 1)
    }
}
