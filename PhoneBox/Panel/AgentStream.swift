import Foundation
import PhoneBoxKit

/// Keeps one live connection to the agent's `/api/stream` (server-sent events) and hands every frame to the panel's
/// `window.onAgentStream(event, data)`, as AgentStream.kt does on Android. "open" and "close" pseudo-events tell the
/// panel when to stop or resume its polling fallback.
///
/// - After a connection that opened, it reconnects at once (300 ms); after failures it waits 2 s, doubling up to 30 s.
/// - On Wi-Fi it drops the connection after a minute at a frame boundary, so a cable plugged in meanwhile is used.
/// - It runs only while the panel is in front: `stop()` on background, `start()` on foreground.
final class AgentStream {
    private let client: AgentClient
    private let deliver: @MainActor (_ event: String, _ data: String) -> Void
    private var task: Task<Void, Never>?

    static let wifiRotate: TimeInterval = 60
    static let retryMax: TimeInterval = 30

    init(client: AgentClient, deliver: @escaping @MainActor (_ event: String, _ data: String) -> Void) {
        self.client = client
        self.deliver = deliver
    }

    /// Main thread only, like `stop()`.
    func start() {
        guard task == nil else { return }
        task = Task.detached(priority: .userInitiated) { [client, deliver] in
            await Self.run(client: client, deliver: deliver)
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private static func run(client: AgentClient, deliver: @escaping @MainActor (String, String) -> Void) async {
        var failures = 0
        while !Task.isCancelled {
            var wait: TimeInterval
            switch await client.openStream() {
            case .success(let (route, bytes)):
                failures = 0
                await deliver("open", "{\"route\":\"\(route)\"}")
                await read(bytes, rotate: route == "wifi", deliver: deliver)
                bytes.task.cancel()
                await deliver("close", "{}")
                wait = 0.3
            case .failure(let refusal):
                // 403: the agent refuses this phone's stream for now; nothing answering backs off further each time
                wait = refusal.status == 403 ? 2 : min(retryMax, 2 * pow(2, Double(min(failures, 16))))
                failures += 1
            }
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    private static func read(_ bytes: URLSession.AsyncBytes, rotate: Bool, deliver: @escaping @MainActor (String, String) -> Void) async {
        var parser = SSEParser()
        let since = Date()
        do {
            for try await byte in bytes {
                if Task.isCancelled { return }
                guard let frame = parser.feed(byte) else { continue }
                await deliver(frame.event, frame.data)
                if rotate, Date().timeIntervalSince(since) > wifiRotate { return }
            }
        } catch {
            // the connection broke or was cancelled: the caller reports "close" and tries again
        }
    }
}
