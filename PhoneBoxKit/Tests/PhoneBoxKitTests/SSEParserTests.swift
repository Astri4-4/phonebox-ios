import XCTest
@testable import PhoneBoxKit

final class SSEParserTests: XCTestCase {
    private func frames(_ text: String) -> [SSEParser.Frame] {
        var parser = SSEParser()
        return parser.feed(Array(text.utf8))
    }

    func testNamedEventsAndDefaultMessage() {
        let out = frames("event: state\ndata: {\"a\":1}\n\ndata: x\n\n")
        XCTAssertEqual(out, [.init(event: "state", data: "{\"a\":1}"), .init(event: "message", data: "x")])
    }

    func testCRLFAndIdLinesAndComments() {
        let out = frames(": ping\r\nid: 42\r\nevent: work\r\ndata: []\r\n\r\n")
        XCTAssertEqual(out, [.init(event: "work", data: "[]")])
    }

    func testFrameWithoutDataIsSkippedAndEventResets() {
        let out = frames("event: spectrum\n\ndata: y\n\n")
        XCTAssertEqual(out, [.init(event: "message", data: "y")])
    }

    func testSplitAcrossFeeds() {
        var parser = SSEParser()
        XCTAssertTrue(parser.feed(Array("event: ev".utf8)).isEmpty)
        XCTAssertTrue(parser.feed(Array("ent\ndata: 1".utf8)).isEmpty)
        XCTAssertEqual(parser.feed(Array("2\n\n".utf8)), [.init(event: "event", data: "12")])
    }

    func testUnfinishedFrameIsNotDelivered() {
        XCTAssertTrue(frames("event: state\ndata: {}\n").isEmpty)
    }
}
