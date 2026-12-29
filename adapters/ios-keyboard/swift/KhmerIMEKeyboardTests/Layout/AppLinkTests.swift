import XCTest
import UIKit
@testable import KhmerIMEKeyboard

// AppLinkTests
// ============
// The khmerime:// links the keyboard's ⚙ and ✎ open in the KhmerIME app: their URLs, which tool
// opens which link, which Dashboard screen each link lands on, and how the keyboard finds the
// object that opens URLs on its responder chain. AppLink.swift lives in the app and is compiled
// into this target too.

final class AppLinkTests: XCTestCase {

    func test_appLink_urls() {
        XCTAssertEqual(AppLink.settings.url.absoluteString, "khmerime://settings")
        XCTAssertEqual(AppLink.savedWords.url.absoluteString, "khmerime://saved-words")
        XCTAssertEqual(AppLink.microphone.url.absoluteString, "khmerime://microphone")
    }

    func test_appLink_parsesItsOwnURLsOnly() {
        XCTAssertEqual(AppLink(url: URL(string: "khmerime://settings")!), .settings)
        XCTAssertEqual(AppLink(url: URL(string: "khmerime://saved-words")!), .savedWords)
        XCTAssertNil(AppLink(url: URL(string: "khmerime://other")!))
        XCTAssertNil(AppLink(url: URL(string: "https://settings")!))
        XCTAssertNil(AppLink(url: URL(string: "https://saved-words")!))
    }

    func test_appLink_roundTripsThroughItsURL() {
        for link in [AppLink.settings, .savedWords, .microphone] {
            XCTAssertEqual(AppLink(url: link.url), link)
        }
    }

    func test_settingsAndSavedWordsTools_mapToTheirLinks() {
        XCTAssertEqual(AppLink(tool: .settings), .settings)
        XCTAssertEqual(AppLink(tool: .savedWords), .savedWords)
        XCTAssertNil(AppLink(tool: .appearance))
    }

    // The Dashboard's tab order is Settings, Tips, Characters, Support.
    func test_settingsLink_landsOnTheSettingsTabWithoutPushing() {
        XCTAssertEqual(AppLink.settings.route, AppLinkRoute(tab: .settings, page: nil))
    }

    func test_savedWordsLink_landsOnTheSettingsTabAndPushesSavedWords() {
        XCTAssertEqual(AppLink.savedWords.route, AppLinkRoute(tab: .settings, page: .savedWords))
    }

    func test_microphoneLink_landsOnTheSettingsTabAndAsks() {
        XCTAssertEqual(AppLink.microphone.route, AppLinkRoute(tab: .settings, page: .microphone))
    }

    func test_settingsTabIsFirst() {
        XCTAssertEqual(DashboardTab.settings.rawValue, 0)
    }
}

// A responder with a fixed next, to build a chain without a running app.
private class ChainLink: UIResponder {
    private let upstream: UIResponder?
    init(next: UIResponder?) { upstream = next; super.init() }
    override var next: UIResponder? { upstream }
}

private final class FakeOpener: ChainLink, URLOpening {
    private(set) var opened: [URL] = []
    func open(
        _ url: URL,
        options: [UIApplication.OpenExternalURLOptionsKey: Any],
        completionHandler completion: (@Sendable (Bool) -> Void)?
    ) {
        opened.append(url)
        completion?(true)
    }
}

final class ResponderChainOpenerTests: XCTestCase {

    func test_opensOnTheFirstOpenerUpTheChain() {
        let opener = FakeOpener(next: nil)
        let middle = ChainLink(next: opener)
        let start = ChainLink(next: middle)

        let found = ResponderChainOpener.open(AppLink.settings.url, from: start)

        XCTAssertTrue(found)
        XCTAssertEqual(opener.opened, [AppLink.settings.url])
    }

    func test_theNearestOpenerWins() {
        let far = FakeOpener(next: nil)
        let near = FakeOpener(next: far)
        let start = ChainLink(next: near)

        _ = ResponderChainOpener.open(AppLink.savedWords.url, from: start)

        XCTAssertEqual(near.opened, [AppLink.savedWords.url])
        XCTAssertTrue(far.opened.isEmpty)
    }

    func test_aChainWithoutAnOpenerOpensNothing() {
        let start = ChainLink(next: ChainLink(next: nil))
        XCTAssertFalse(ResponderChainOpener.open(AppLink.settings.url, from: start))
        XCTAssertFalse(ResponderChainOpener.open(AppLink.settings.url, from: nil))
    }
}
