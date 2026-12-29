import Foundation

// VoiceAccess
// ===========
// The app's half of voice typing. A keyboard cannot ask for the microphone, so the app does when
// the keyboard's microphone is tapped (khmerime://microphone). A build that ships a speech engine
// installs this at launch; with nothing installed the app never touches the microphone.

struct VoiceAccess {
    enum Microphone { case notAsked, allowed, refused }

    // The speech engine's name, shown in Settings.
    let engine: String
    let microphone: () -> Microphone
    // Shows iOS's question; calls back on the main thread once answered.
    let ask: (@escaping () -> Void) -> Void

    static var installed: VoiceAccess?
}
