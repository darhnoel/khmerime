import XCTest
@testable import KhmerIMEKeyboard

final class ForgetFlowTests: XCTestCase {

    private let learned = IosNextWordItem(text: "ទៅ", learned: true)
    private let builtin = IosNextWordItem(text: "ចង់", learned: false)
    private let saved = PersonalWord(roman: "meyli", khmer: "ម៉ីលិ")

    private var timers: ManualTimers!
    private var changes: [ForgetUi]!
    private var forgotten: [ForgetTarget]!
    private var restored: [ForgetTarget]!
    // What the next forget reports: true hands back a restore, false reports nothing forgotten.
    private var forgetFinds = true
    // Holds each forget's callback when set, so a test can report back later.
    private var holdForget = false
    private var heldDone: [(ForgetFlow.Restore?) -> Void] = []
    private var context: String? = "ខ្ញុំ"
    private var flow: ForgetFlow!

    override func setUp() {
        super.setUp()
        timers = ManualTimers()
        changes = []
        forgotten = []
        restored = []
        flow = ForgetFlow(
            schedule: { [unowned self] delay, block in self.timers.schedule(delay, block) },
            forget: { [unowned self] target, done in
                self.forgotten.append(target)
                let restore: ForgetFlow.Restore? = self.forgetFinds ? { self.restored.append(target) } : nil
                if self.holdForget { self.heldDone.append { _ in done(restore) } } else { done(restore) }
            },
            context: { [unowned self] in self.context },
            onChange: { [unowned self] in self.changes.append($0) }
        )
    }

    func test_forget_showsNotice_thenUndoRestores() {
        XCTAssertTrue(flow.longPress(learned))
        XCTAssertEqual(flow.ui, .card(.learned(word: "ទៅ")))

        flow.confirm()

        XCTAssertEqual(forgotten, [.learned(word: "ទៅ")])
        XCTAssertEqual(flow.ui, .notice(.learned(word: "ទៅ")))

        flow.undo()

        XCTAssertEqual(restored, [.learned(word: "ទៅ")])
        XCTAssertEqual(flow.ui, .hidden)
        XCTAssertTrue(timers.pending.isEmpty, "Undo cancels the expiry")
        flow.undo()
        XCTAssertEqual(restored.count, 1, "Undo runs once")
    }

    func test_notice_expiresAfterUndoTimeout() {
        _ = flow.longPress(learned)
        flow.confirm()

        XCTAssertEqual(timers.pending.map(\.delay), [4])
        XCTAssertEqual(forgetUndoInterval, 4)
        timers.fireAll()

        XCTAssertEqual(flow.ui, .hidden)
        flow.undo()
        XCTAssertTrue(restored.isEmpty, "the Undo went with the notice")
    }

    func test_message_showsAlone_andGoesAwayByItself() {
        _ = flow.longPress(learned)
        flow.tell("ក")
        XCTAssertEqual(flow.ui, .message("ក"))
        flow.confirm()
        flow.undo()
        XCTAssertTrue(forgotten.isEmpty && restored.isEmpty, "the card is gone")
        timers.fireAll()
        XCTAssertEqual(flow.ui, .hidden)
    }

    func test_message_endsWithTheNextKey() {
        flow.tell("ក")
        flow.reset()
        XCTAssertEqual(flow.ui, .hidden)
        XCTAssertTrue(timers.pending.isEmpty)
    }

    func test_builtinItem_longPress_showsNoCard() {
        XCTAssertFalse(flow.longPress(builtin))

        XCTAssertEqual(flow.ui, .hidden)
        XCTAssertTrue(changes.isEmpty)
    }

    func test_savedWord_longPress_showsTheSameCard_andForgetsTheSavedEntry() {
        flow.longPressSaved(saved)
        XCTAssertEqual(flow.ui, .card(.saved(saved)))

        flow.confirm()

        XCTAssertEqual(forgotten, [.saved(saved)])
        XCTAssertEqual(flow.ui, .notice(.saved(saved)))
    }

    func test_tapOutside_closesTheCard_andForgetsNothing() {
        _ = flow.longPress(learned)

        flow.dismiss()

        XCTAssertEqual(flow.ui, .hidden)
        XCTAssertTrue(forgotten.isEmpty)
    }

    func test_nothingForgotten_closesTheCard_withNoNotice() {
        forgetFinds = false
        _ = flow.longPress(learned)

        flow.confirm()

        XCTAssertEqual(flow.ui, .hidden)
        XCTAssertFalse(changes.contains(.notice(.learned(word: "ទៅ"))))
        XCTAssertTrue(timers.pending.isEmpty)
    }

    func test_reset_endsTheNotice_andItsUndo() {
        _ = flow.longPress(learned)
        flow.confirm()

        flow.reset()

        XCTAssertEqual(flow.ui, .hidden)
        XCTAssertTrue(timers.pending.isEmpty)
        flow.undo()
        XCTAssertTrue(restored.isEmpty)
    }

    func test_reset_closesAnOpenCard() {
        _ = flow.longPress(learned)

        flow.reset()

        XCTAssertEqual(flow.ui, .hidden)
        flow.confirm()
        XCTAssertTrue(forgotten.isEmpty, "a closed card forgets nothing")
    }

    // A forget that reports back after a key press shows no notice: the person moved on.
    func test_forgetReportingAfterReset_showsNoNotice() {
        holdForget = true
        _ = flow.longPress(learned)
        flow.confirm()

        flow.reset()
        heldDone.forEach { $0(nil) }

        XCTAssertEqual(flow.ui, .hidden)
        XCTAssertTrue(timers.pending.isEmpty)
    }

    // A new next-word row closes an open card, so a forget never runs on another context.
    func test_rowChanged_closesAnOpenCard() {
        _ = flow.longPress(learned)

        flow.rowChanged()

        XCTAssertEqual(flow.ui, .hidden)
    }

    // The forget's own row lands while the notice shows; the notice stays.
    func test_rowChanged_keepsTheNotice() {
        _ = flow.longPress(learned)
        flow.confirm()

        flow.rowChanged()

        XCTAssertEqual(flow.ui, .notice(.learned(word: "ទៅ")))
    }

    func test_textChanged_withAnotherContext_closesTheCard() {
        _ = flow.longPress(learned)

        context = "ខ្ញុំទៅ"
        flow.textChanged()

        XCTAssertEqual(flow.ui, .hidden)
    }

    func test_textChanged_withAnotherContext_endsTheNotice() {
        _ = flow.longPress(learned)
        flow.confirm()

        context = "សួស្តី"
        flow.textChanged()

        XCTAssertEqual(flow.ui, .hidden)
        flow.undo()
        XCTAssertTrue(restored.isEmpty)
    }

    func test_textChanged_withTheSameContext_keepsTheCard() {
        _ = flow.longPress(learned)

        flow.textChanged()

        XCTAssertEqual(flow.ui, .card(.learned(word: "ទៅ")))
    }

    // A second long-press during the notice opens a new card; the first Undo is gone.
    func test_longPress_duringNotice_opensANewCard() {
        _ = flow.longPress(learned)
        flow.confirm()

        _ = flow.longPress(IosNextWordItem(text: "មក", learned: true))

        XCTAssertEqual(flow.ui, .card(.learned(word: "មក")))
        XCTAssertTrue(timers.pending.isEmpty)
        flow.undo()
        XCTAssertTrue(restored.isEmpty)
    }
}

// Timers a test fires by hand.
final class ManualTimers {
    struct Timer {
        let delay: TimeInterval
        let block: () -> Void
    }

    private var timers: [Int: Timer] = [:]
    private var nextID = 0

    var pending: [Timer] { timers.keys.sorted().compactMap { timers[$0] } }

    func schedule(_ delay: TimeInterval, _ block: @escaping () -> Void) -> () -> Void {
        let id = nextID
        nextID += 1
        timers[id] = Timer(delay: delay, block: block)
        return { [weak self] in self?.timers[id] = nil }
    }

    func fireAll() {
        let fired = timers.keys.sorted().compactMap { timers[$0] }
        timers = [:]
        fired.forEach { $0.block() }
    }
}
