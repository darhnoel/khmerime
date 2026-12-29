import Foundation

// Loudness
// ========
// How far a block of sound stands out from the room. Microphones differ a thousandfold in how
// loud speech comes out, so the quietest block of the last seconds is the measure, not a fixed
// level. Mirrors the Android Loudness.

struct Loudness {
    static let flat: Float = 0.1
    private static let quietest: Float = 0.0001
    private static let window = 50 // about 2 s of blocks
    private static let speechDecibels: Float = 10
    private static let fullDecibels: Float = 35

    private var recent: [Float] = []
    // Bar height for the sound wave, flat...1.
    private(set) var height = Loudness.flat
    private(set) var isSpeech = false

    mutating func add(_ level: Float) {
        let level = max(level, Self.quietest)
        recent.append(level)
        if recent.count > Self.window { recent.removeFirst() }
        let decibels = 20 * log10(level / (recent.min() ?? level))
        isSpeech = decibels > Self.speechDecibels
        height = min(max(decibels / Self.fullDecibels, Self.flat), 1)
    }
}
