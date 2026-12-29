import UIKit

// VoiceSupport
// ============
// The seam for voice typing. The keyboard has the microphone tool, the recorder and the text
// handling; a build that ships a speech engine installs it here when the keyboard launches. With
// nothing installed the keyboard has no microphone tool.

// The microphone and the speech engine. The callbacks arrive on the main thread.
protocol VoiceRecognizer: AnyObject {
    // False: the microphone stays on but the sound is dropped.
    var listening: Bool { get set }

    // The text since the last settle or restart.
    var onPartial: (String) -> Void { get set }
    var onSettled: (String) -> Void { get set }
    // Loudness (RMS, full scale = 1) of each block of sound, for the wave.
    var onLevel: (Float) -> Void { get set }
    var onFailed: () -> Void { get set }

    func start()
    // Finish what was said so far (onSettled) and listen on from an empty text.
    func settle()
    // Forget what was said so far and listen on.
    func restart()
    func stop()
}

struct VoiceSupport {
    // Whether this keyboard may record now. When not, the microphone tool opens the app.
    let isAllowed: (UIInputViewController) -> Bool
    // `UIView`: the keyboard's own view, for an engine that needs a place in it.
    let makeRecognizer: (UIView) -> VoiceRecognizer

    static var installed: VoiceSupport?
}
