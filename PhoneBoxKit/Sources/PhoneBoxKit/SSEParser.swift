/// Splits the agent's `/api/stream` (server-sent events) into `(event, data)` frames, byte by byte.
///
/// Mirrors AgentStream.kt: `event:` names the frame, `data:` lines are joined as they come, a blank line ends the
/// frame, and `id:` lines are ignored (the panel stream keeps no ids). It works on raw bytes because
/// `URLSession.AsyncBytes.lines` drops the blank lines that end SSE frames.
public struct SSEParser: Sendable {
    public struct Frame: Equatable, Sendable {
        public let event: String
        public let data: String
    }

    /// A line longer than this is dropped rather than buffered without limit.
    static let maxLine = 4 * 1024 * 1024

    private var line: [UInt8] = []
    private var overflow = false
    private var event = "message"
    private var data = ""

    public init() {}

    /// Feeds one byte; returns a frame when this byte ended one.
    public mutating func feed(_ byte: UInt8) -> Frame? {
        guard byte == 0x0A else {
            if line.count < Self.maxLine { line.append(byte) } else { overflow = true }
            return nil
        }
        if line.last == 0x0D { line.removeLast() }
        defer { line.removeAll(keepingCapacity: true); overflow = false }
        if overflow { return nil }
        let text = String(decoding: line, as: UTF8.self)
        if text.isEmpty {
            defer { event = "message"; data = "" }
            return data.isEmpty ? nil : Frame(event: event, data: data)
        }
        if text.hasPrefix("event:") {
            event = String(text.dropFirst(6)).trimmingSpaces()
        } else if text.hasPrefix("data:") {
            data += String(String(text.dropFirst(5)).drop { $0 == " " || $0 == "\t" })
        }
        return nil
    }

    /// Convenience for tests and small buffers.
    public mutating func feed<S: Sequence>(_ bytes: S) -> [Frame] where S.Element == UInt8 {
        bytes.compactMap { feed($0) }
    }
}

private extension String {
    func trimmingSpaces() -> String {
        var s = Substring(self)
        while s.first == " " || s.first == "\t" { s.removeFirst() }
        while s.last == " " || s.last == "\t" { s.removeLast() }
        return String(s)
    }
}
