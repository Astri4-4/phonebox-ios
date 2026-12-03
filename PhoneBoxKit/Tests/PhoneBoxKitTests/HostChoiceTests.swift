import XCTest
@testable import PhoneBoxKit

final class HostChoiceTests: XCTestCase {
    func testPreferredMustStillBePaired() {
        XCTAssertEqual(HostChoice.preferred("192.168.1.236", in: ["10.0.0.2", "192.168.1.236"]), "192.168.1.236")
        XCTAssertNil(HostChoice.preferred("192.168.1.9", in: ["10.0.0.2", "192.168.1.236"]))
        XCTAssertNil(HostChoice.preferred(nil, in: ["10.0.0.2"]))
    }

    func testUnreachable() {
        XCTAssertTrue(HostChoice.isUnreachable(URLError(.timedOut)))
        XCTAssertTrue(HostChoice.isUnreachable(URLError(.cannotConnectToHost)))
        XCTAssertFalse(HostChoice.isUnreachable(URLError(.badServerResponse)))
        XCTAssertFalse(HostChoice.isUnreachable(NSError(domain: "x", code: 1)))
    }

    func testRetryNeverResendsAPostThatMayHaveRun() {
        XCTAssertTrue(HostChoice.mayRetry(method: "GET", after: URLError(.timedOut)))
        XCTAssertTrue(HostChoice.mayRetry(method: "POST", after: URLError(.cannotConnectToHost)))
        XCTAssertFalse(HostChoice.mayRetry(method: "POST", after: URLError(.timedOut)))
        XCTAssertFalse(HostChoice.mayRetry(method: "POST", after: URLError(.networkConnectionLost)))
        XCTAssertFalse(HostChoice.mayRetry(method: "GET", after: URLError(.badServerResponse)))
    }
}
