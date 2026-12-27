import Foundation

// LanguageMode
// ============
// Whether the letter keys type English, kept across fields. The keyboard is torn down and rebuilt
// each time it hides, and iOS may use a new controller, so the choice lives here: one instance per
// process, handed to each handler. Main thread only.
final class LanguageMode {
    var isEnglish = false
}
