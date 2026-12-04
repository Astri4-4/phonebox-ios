import XCTest
@testable import PhoneBoxKit

final class FramePolicyTests: XCTestCase {
    func testHttpsPagesLoadInWidgetFrames() {
        XCTAssertTrue(FramePolicy.allowsSubframe(URL(string: "https://ha.example.com/lovelace/0")!, isMainFrame: false))
        XCTAssertTrue(FramePolicy.allowsSubframe(URL(string: "HTTPS://tower.example.fr/phonebox/?t=x")!, isMainFrame: false))
    }

    func testTheMainFrameNeverLeavesThePanel() {
        XCTAssertFalse(FramePolicy.allowsSubframe(URL(string: "https://example.com/")!, isMainFrame: true))
        // a new window (no target frame) is not a widget frame either
        XCTAssertFalse(FramePolicy.allowsSubframe(URL(string: "https://example.com/")!, isMainFrame: nil))
    }

    func testOtherSchemesAreRefused() {
        for s in ["http://ha.local:8123/", "file:///etc/hosts", "javascript:alert(1)", "data:text/html,hi", "phonebox://localhost/www/index.html"] {
            XCTAssertFalse(FramePolicy.allowsSubframe(URL(string: s)!, isMainFrame: false), s)
        }
    }
}
