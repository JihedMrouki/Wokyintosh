import XCTest
@testable import WokyintoshCore

final class AppleScriptTextTests: XCTestCase {
    func testParseNumberAcceptsLocaleCommaAndWhitespace() {
        XCTAssertEqual(parseNumber("253,79"), 253.79, accuracy: 0.0001)
        XCTAssertEqual(parseNumber(" 12.5 "), 12.5, accuracy: 0.0001)
        XCTAssertEqual(parseNumber("missing value"), 0)
        XCTAssertEqual(parseNumber(""), 0)
    }

    func testEscapingQuotesAndBackslashes() {
        XCTAssertEqual(appleScriptEscaped(#"a"b\c"#), #"a\"b\\c"#)
        XCTAssertEqual(appleScriptEscaped("179033515"), "179033515")
    }
}

final class BrowserTargetTests: XCTestCase {
    func testTabIDRoundTrip() throws {
        let target = BrowserTarget(bundleID: "com.google.Chrome", jsCapable: true, pin: .tabID("179033515"))
        XCTAssertEqual(target.encoded, "browserjs:com.google.Chrome:id179033515")
        XCTAssertEqual(BrowserTarget(parsing: target.encoded), target)
    }

    func testIndexRoundTrip() throws {
        let target = BrowserTarget(bundleID: "com.apple.Safari", jsCapable: true, pin: .index(window: 2, tab: 14))
        XCTAssertEqual(target.encoded, "browserjs:com.apple.Safari:w2t14")
        XCTAssertEqual(BrowserTarget(parsing: target.encoded), target)
    }

    func testUnpinnedAndNonJSTargets() throws {
        let plain = try XCTUnwrap(BrowserTarget(parsing: "browser:company.thebrowser.Browser"))
        XCTAssertEqual(plain.bundleID, "company.thebrowser.Browser")
        XCTAssertFalse(plain.jsCapable)
        XCTAssertEqual(plain.pin, .none)

        // A target that cannot run JavaScript has no tab to pin.
        let unpinned = BrowserTarget(bundleID: "com.brave.Browser", jsCapable: false, pin: .tabID("7"))
        XCTAssertEqual(unpinned.pin, .none)
        XCTAssertEqual(unpinned.encoded, "browser:com.brave.Browser")
    }

    func testNativeAndMalformedTargets() {
        XCTAssertNil(BrowserTarget(parsing: "com.spotify.client"))
        XCTAssertNil(BrowserTarget(parsing: ""))
        XCTAssertNil(BrowserTarget(parsing: "browserjs:"))
        XCTAssertEqual(BrowserTarget(parsing: "browserjs:com.google.Chrome:wXtY")?.pin, BrowserTarget.Pin.none)
        XCTAssertEqual(BrowserTarget(parsing: "browserjs:com.google.Chrome:w0t3")?.pin, BrowserTarget.Pin.none)
        XCTAssertEqual(BrowserTarget(parsing: "browserjs:com.google.Chrome:id")?.pin, BrowserTarget.Pin.none)
    }
}

final class MediaURLTests: XCTestCase {
    func testYouTubeVideoID() {
        XCTAssertEqual(MediaURL.youTubeVideoID(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42"), "dQw4w9WgXcQ")
        XCTAssertEqual(MediaURL.youTubeVideoID(from: "https://music.youtube.com/watch?v=abc123"), "abc123")
        XCTAssertEqual(MediaURL.youTubeVideoID(from: "https://youtu.be/xyz789"), "xyz789")
        XCTAssertNil(MediaURL.youTubeVideoID(from: "https://www.youtube.com/feed/subscriptions"))
        XCTAssertNil(MediaURL.youTubeVideoID(from: "https://vimeo.com/123"))
    }

    func testSiteName() {
        XCTAssertEqual(MediaURL.siteName(from: "https://www.netflix.com/watch/1"), "Netflix")
        XCTAssertEqual(MediaURL.siteName(from: "https://soundcloud.com/a/b"), "Soundcloud")
        XCTAssertEqual(MediaURL.siteName(from: "not a url"), "Web")
    }

    func testMediaCandidate() {
        XCTAssertTrue(MediaURL.isMediaCandidate(url: "https://www.twitch.tv/x", title: "Stream"))
        XCTAssertTrue(MediaURL.isMediaCandidate(url: "https://example.com/embed", title: "Song - YouTube"))
        XCTAssertFalse(MediaURL.isMediaCandidate(url: "https://github.com", title: "GitHub"))
    }
}
