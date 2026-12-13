import UIKit
import XCTest
@testable import KhmerIMEKeyboard

// LearnedWordsSyncTests
// =====================
// The learned words between the session and the file: every file read and write runs on the file
// queue, a file changed on disk wins over the session, and a rebuilt session starts from the words
// the keyboard kept.

final class LearnedWordsSyncTests: XCTestCase {

    private let firstWord = "ខ្ញុំ"
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("learned-sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func fileText(_ store: LearnedWordsStore) throws -> String {
        try String(contentsOf: store.fileURL, encoding: .utf8)
    }

    // A session that learned ខ្ញុំ at the start of a sentence.
    private func learningSession() -> KeyboardSession {
        let session = KeyboardSession()
        _ = session.nextWordRow(forText: "")
        _ = session.acceptPrediction(firstWord)
        return session
    }

    func test_loadAndSave_runOnTheFileQueue() throws {
        let store = LearnedWordsStore(directory: dir)
        _ = store.load()
        XCTAssertNil(store.save("p\t<s>\t\(firstWord)\t4\n"))
        let io = BlockQueue()
        let sync = LearnedWordsSync(store: LearnedWordsStore(directory: dir), io: io.run)
        let session = KeyboardSession()

        sync.load(into: session, dispatcher: SynchronousDispatcher())
        XCTAssertEqual(session.learnedWordsTsv(), "", "the file is read on the file queue")
        io.drain()
        XCTAssertEqual(session.learnedWordsTsv(), "p\t<s>\t\(firstWord)\t4\n")

        _ = session.acceptPrediction(firstWord)
        sync.save(from: session, dispatcher: SynchronousDispatcher())
        XCTAssertEqual(try fileText(store), "p\t<s>\t\(firstWord)\t4\n", "the file is written on the file queue")
        io.drain()
        XCTAssertEqual(try fileText(store), session.learnedWordsTsv())
    }

    func test_save_withNothingLearned_writesNothing() {
        let io = BlockQueue()
        let sync = LearnedWordsSync(store: LearnedWordsStore(directory: dir), io: io.run)

        sync.save(from: KeyboardSession(), dispatcher: SynchronousDispatcher())

        XCTAssertTrue(io.blocks.isEmpty)
    }

    func test_save_beforeTheFirstLoad_waitsForIt() throws {
        let store = LearnedWordsStore(directory: dir)
        _ = store.load()
        XCTAssertNil(store.save("h\t\(firstWord)\t5\n"))
        let io = BlockQueue()
        let sync = LearnedWordsSync(store: LearnedWordsStore(directory: dir), io: io.run)
        let session = learningSession()

        sync.save(from: session, dispatcher: SynchronousDispatcher())
        XCTAssertTrue(io.blocks.isEmpty, "nothing is written over a file the session has not read")

        sync.load(into: session, dispatcher: SynchronousDispatcher())
        io.drain()
        XCTAssertEqual(session.learnedWordsTsv(), "h\t\(firstWord)\t5\n")
        _ = session.acceptPrediction(firstWord)
        sync.save(from: session, dispatcher: SynchronousDispatcher())
        io.drain()
        XCTAssertEqual(try fileText(store), session.learnedWordsTsv())
        XCTAssertTrue(session.learnedWordsTsv().contains("h\t\(firstWord)\t6\n"), "the saved words build on the file's")
    }

    func test_load_reportsAnAdoptedFileOnMain() {
        let writer = LearnedWordsStore(directory: dir)
        _ = writer.load()
        XCTAssertNil(writer.save("h\t\(firstWord)\t2\n"))
        let sync = LearnedWordsSync(store: LearnedWordsStore(directory: dir), io: { $0() })
        var adopted = 0

        sync.load(into: KeyboardSession(), dispatcher: SynchronousDispatcher()) { adopted += 1 }
        sync.load(into: KeyboardSession(), dispatcher: SynchronousDispatcher()) { adopted += 1 }

        XCTAssertEqual(adopted, 1, "an unchanged file adopts nothing")
    }

    func test_save_afterAnExternalClear_adoptsTheClear() throws {
        let store = LearnedWordsStore(directory: dir)
        let sync = LearnedWordsSync(store: store, io: { $0() })
        let session = learningSession()
        sync.load(into: KeyboardSession(), dispatcher: SynchronousDispatcher())
        sync.save(from: session, dispatcher: SynchronousDispatcher())

        LearnedWordsStore(directory: dir).clear()      // the app's Forget card
        _ = session.acceptPrediction(firstWord)
        sync.save(from: session, dispatcher: SynchronousDispatcher())

        XCTAssertEqual(session.learnedWordsTsv(), "", "the session takes the cleared file")
        XCTAssertEqual(try fileText(store), "")
    }

    func test_carry_startsARebuiltSessionFromTheKeptWords() {
        // Without Full Access the write fails; the words live only in memory.
        let store = LearnedWordsStore(directory: dir, write: { _, _ in throw CocoaError(.fileWriteNoPermission) })
        let sync = LearnedWordsSync(store: store, io: { $0() })
        let session = learningSession()
        sync.load(into: KeyboardSession(), dispatcher: SynchronousDispatcher())
        sync.save(from: session, dispatcher: SynchronousDispatcher())

        let rebuilt = KeyboardSession()
        sync.carry(into: rebuilt)

        XCTAssertEqual(rebuilt.learnedWordsTsv(), session.learnedWordsTsv())
        XCTAssertNotEqual(rebuilt.learnedWordsTsv(), "")
        XCTAssertFalse(rebuilt.takeLearnedChanged(), "carried words are not a change to save")
    }

    func test_carry_takesTheFileTheSessionAdopted() {
        let sync = LearnedWordsSync(store: LearnedWordsStore(directory: dir), io: { $0() })
        let writer = LearnedWordsStore(directory: dir)
        _ = writer.load()
        XCTAssertNil(writer.save("h\t\(firstWord)\t2\n"))
        sync.load(into: KeyboardSession(), dispatcher: SynchronousDispatcher())

        let rebuilt = KeyboardSession()
        sync.carry(into: rebuilt)

        XCTAssertEqual(rebuilt.learnedWordsTsv(), "h\t\(firstWord)\t2\n")
    }

    // MARK: - Learning policy

    func test_learningPolicy_offInPasswordAndCodeFields() {
        XCTAssertTrue(DocumentProxyWrapper.allowsLearning(isSecure: nil, contentType: nil))
        XCTAssertTrue(DocumentProxyWrapper.allowsLearning(isSecure: false, contentType: .emailAddress))
        XCTAssertFalse(DocumentProxyWrapper.allowsLearning(isSecure: true, contentType: nil))
        XCTAssertFalse(DocumentProxyWrapper.allowsLearning(isSecure: false, contentType: .password))
        XCTAssertFalse(DocumentProxyWrapper.allowsLearning(isSecure: false, contentType: .newPassword))
        XCTAssertFalse(DocumentProxyWrapper.allowsLearning(isSecure: false, contentType: .oneTimeCode))
    }
}
