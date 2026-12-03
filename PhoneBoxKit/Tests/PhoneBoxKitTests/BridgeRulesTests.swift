import XCTest
@testable import PhoneBoxKit

final class BridgeRulesTests: XCTestCase {
    func testGitHubPullRequestURL() {
        XCTAssertEqual(BridgeRules.gitHubPullRequestURL(repo: "ersinkoc/phonebox", number: 12),
                       "https://github.com/ersinkoc/phonebox/pull/12")
        XCTAssertNil(BridgeRules.gitHubPullRequestURL(repo: "ersinkoc/phonebox", number: 0))
        XCTAssertNil(BridgeRules.gitHubPullRequestURL(repo: "a/..", number: 1))
        XCTAssertNil(BridgeRules.gitHubPullRequestURL(repo: "a/b/c", number: 1))
        XCTAssertNil(BridgeRules.gitHubPullRequestURL(repo: "evil.com#/x", number: 1))
        XCTAssertNil(BridgeRules.gitHubPullRequestURL(repo: "a?b/c", number: 1))
        XCTAssertNil(BridgeRules.gitHubPullRequestURL(repo: "/b", number: 1))
    }

    func testBuzzPulses() {
        let pulses = BridgeRules.buzzPulses("0,200,100,300")
        XCTAssertEqual(pulses.map(\.start), [0, 0.3])
        XCTAssertEqual(pulses.map(\.duration), [0.2, 0.3])
        XCTAssertTrue(BridgeRules.buzzPulses("x,,").isEmpty)
        XCTAssertEqual(BridgeRules.buzzPulses("0,99999").first?.duration, 2)
        XCTAssertLessThanOrEqual(BridgeRules.buzzPulses(Array(repeating: "0,1", count: 100).joined(separator: ",")).count, 32)
    }

    func testLanguageAndStandby() {
        XCTAssertEqual(BridgeRules.languageTag("en-US'); alert(1)//"), "en-USalert1")
        XCTAssertEqual(BridgeRules.languageTag(""), "")
        XCTAssertEqual(BridgeRules.standbyMode(" POWER "), "power")
        XCTAssertEqual(BridgeRules.standbyMode("data"), "data")
        XCTAssertEqual(BridgeRules.standbyMode("whatever"), "off")
    }
}
