import XCTest
@testable import KhmerIMEKeyboard

// The same cases as Android's VoiceDictationTest.
final class VoiceDictationTests: XCTestCase {
    // A field with one composing run just before the caret, like a real editor.
    private final class Field: VoiceField {
        var committed = ""
        var composing = ""
        private var written = ""
        // Text that ended up after the caret.
        private var after = ""
        var text: String { committed + composing + after }
        func compose(_ text: String) { composing = text; written = text }
        func commit(_ text: String) { committed += text; composing = "" }
        // The worst that iOS does: the words stay, but the next key lands before them.
        func finishComposing() { after = composing + after; composing = "" }
        var characterBeforeCaret: Character? { (committed + composing).last }
        var hasWords: Bool { (committed + composing).hasSuffix(written) }
        func clear() { committed = ""; composing = ""; after = "" }
    }

    private var field = Field()
    private var recognizer = FakeVoiceRecognizer()
    private var writable = true
    private var time: TimeInterval = 0
    private var active: [Bool] = []
    private var voice: VoiceDictation!

    override func setUp() {
        super.setUp()
        voice = VoiceDictation(
            recognizer: recognizer,
            field: field,
            canWrite: { [unowned self] in writable },
            now: { [unowned self] in time },
            onActiveChange: { [unowned self] in active.append($0) }
        )
    }

    private func speak() { voice.heard(level: 0.001); voice.heard(level: 0.2) }
    private func type(_ text: String) { voice.beforeKey { [field] in field.commit(text) } }

    func test_words_showUnderlinedAndFollowTheRecognizer() {
        voice.start()
        voice.heard(partial: "ថ្ងៃ")
        voice.heard(partial: "ថ្ងៃនេះ")
        XCTAssertEqual(field.composing, "ថ្ងៃនេះ")
        XCTAssertEqual(field.committed, "")
        XCTAssertTrue(voice.isShowingWords)
    }

    func test_stop_waitsForTheLastWordsThenEnds() {
        voice.start()
        voice.heard(partial: "ថ្ងៃ")
        voice.stop()
        XCTAssertTrue(voice.isActive)
        voice.heard(settled: "ថ្ងៃនេះ")
        XCTAssertEqual(field.committed, "ថ្ងៃនេះ")
        XCTAssertFalse(voice.isActive)
        XCTAssertFalse(voice.isShowingWords)
        XCTAssertEqual(recognizer.calls, ["start", "settle", "stop"])
        XCTAssertEqual(active, [true, false])
    }

    func test_stop_withNothingSaidEndsAtOnce() {
        voice.start()
        voice.stop()
        XCTAssertFalse(voice.isActive)
        XCTAssertEqual(recognizer.calls, ["start", "stop"])
    }

    func test_aKey_landsAfterTheWordsSaidBeforeIt() {
        voice.start()
        voice.heard(partial: "ទៅ")
        type("។")
        type("!")
        XCTAssertEqual(field.text, "ទៅ")
        voice.heard(settled: "ទៅផ្ទះ")
        XCTAssertEqual(field.committed, "ទៅផ្ទះ។!")
        XCTAssertTrue(voice.isActive)
        voice.heard(partial: "ខ្ញុំ")
        XCTAssertEqual(field.text, "ទៅផ្ទះ។!ខ្ញុំ")
    }

    func test_aKey_waitsForSpeechThatHasNoTextYet() {
        voice.start()
        speak()
        type("។")
        XCTAssertEqual(field.text, "")
        voice.heard(settled: "ទៅ")
        XCTAssertEqual(field.committed, "ទៅ។")
    }

    func test_aKey_inSilenceRunsAtOnce() {
        voice.start()
        voice.heard(level: 0.001)
        type("a")
        XCTAssertEqual(field.committed, "a")
        XCTAssertEqual(recognizer.calls, ["start"])
    }

    func test_keysRunAtOnceWhenVoiceIsOff() {
        type("a")
        XCTAssertEqual(field.committed, "a")
    }

    func test_soundIsIgnoredWhileAWordIsTyped() {
        voice.start()
        voice.beforeKey { [unowned self] in writable = false }
        XCTAssertFalse(recognizer.listening)
        voice.heard(partial: "ទៅ")
        XCTAssertEqual(field.text, "")
        speak()
        type("b")
        XCTAssertEqual(field.committed, "b")
        writable = true
        voice.heard(level: 0.001)
        XCTAssertTrue(recognizer.listening)
    }

    func test_holdOff_pausesListeningForAMoment() {
        voice.start()
        voice.beforeKey { [voice] in voice!.holdOff(0.7) }
        XCTAssertFalse(recognizer.listening)
        time = 0.701
        voice.heard(level: 0)
        XCTAssertTrue(recognizer.listening)
    }

    func test_cancel_removesTheWordsOfThisRecording() {
        field.committed = "សួស្តី"
        voice.start()
        voice.heard(partial: "ទៅ")
        voice.cancel()
        XCTAssertEqual(field.text, "សួស្តី")
        XCTAssertFalse(voice.isActive)
    }

    func test_cancel_keepsWhatWasTyped() {
        voice.start()
        voice.heard(partial: "ទៅ")
        type("abc")
        voice.heard(settled: "ទៅ")
        voice.heard(partial: "ខ្ញុំ")
        voice.cancel()
        XCTAssertEqual(field.text, "ទៅabc")
    }

    func test_aClearedField_doesNotGetTheOldWordsAgain() {
        voice.start()
        voice.heard(partial: "ទៅផ្ទះ")
        field.clear()
        voice.fieldChanged()
        XCTAssertEqual(recognizer.calls, ["start", "restart"])
        voice.heard(partial: "ខ្ញុំ")
        XCTAssertEqual(field.text, "ខ្ញុំ")
    }

    func test_ourOwnText_isNoFieldChange() {
        voice.start()
        voice.heard(partial: "ទៅផ្ទះ")
        voice.fieldChanged()
        XCTAssertEqual(recognizer.calls, ["start"])
    }

    func test_aFieldChange_runsTheKeysThatWaited() {
        voice.start()
        voice.heard(partial: "ទៅ")
        type("a")
        field.clear()
        voice.fieldChanged()
        XCTAssertEqual(field.committed, "a")
    }

    func test_abandon_keepsTheWordsOnScreen() {
        voice.start()
        voice.heard(partial: "ទៅ")
        voice.abandon()
        XCTAssertEqual(field.text, "ទៅ")
        XCTAssertFalse(voice.isActive)
    }

    func test_aFailure_keepsTheWordsAndRunsTheKeysThatWaited() {
        voice.start()
        voice.heard(partial: "ទៅ")
        type("a")
        voice.failed()
        XCTAssertEqual(field.text, "ទៅa")
        XCTAssertFalse(voice.isActive)
    }

    func test_stopThen_runsAfterTheLastWords() {
        voice.start()
        voice.heard(partial: "ទៅ")
        voice.stopThen { [field] in field.commit("☺") }
        voice.heard(settled: "ទៅ")
        XCTAssertEqual(field.committed, "ទៅ☺")
        XCTAssertFalse(voice.isActive)
    }

    func test_englishWords_getASpaceBetweenThem() {
        field.committed = "hello"
        voice.start()
        voice.heard(partial: "world")
        XCTAssertEqual(field.text, "hello world")
        voice.beforeKey { [field] in field.commit(",") }
        voice.heard(settled: "world")
        voice.heard(partial: "ok")
        XCTAssertEqual(field.text, "hello world, ok")
    }

    func test_khmerWords_getNoSpace() {
        field.committed = "ខ្ញុំ"
        voice.start()
        voice.heard(partial: "ទៅ")
        XCTAssertEqual(field.text, "ខ្ញុំទៅ")
    }

    func test_aLongSilence_stopsTheMicrophone() {
        voice.start()
        voice.heard(partial: "ទៅ")
        time = 29
        voice.heard(level: 0)
        XCTAssertEqual(recognizer.calls, ["start"])
        time = 30.001
        voice.heard(level: 0)
        voice.heard(settled: "ទៅ")
        XCTAssertFalse(voice.isActive)
        XCTAssertEqual(field.committed, "ទៅ")
    }
}

final class FakeVoiceRecognizer: VoiceRecognizer {
    var calls: [String] = []
    var listening = true
    var onPartial: (String) -> Void = { _ in }
    var onSettled: (String) -> Void = { _ in }
    var onLevel: (Float) -> Void = { _ in }
    var onFailed: (VoiceFailure) -> Void = { _ in }
    func start() { calls.append("start") }
    func settle() { calls.append("settle") }
    func restart() { calls.append("restart") }
    func stop() { calls.append("stop") }
}
