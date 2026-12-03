import Foundation
import PhoneBoxKit

struct AgentReply: Equatable {
    let status: Int
    let contentType: String?
    let body: Data
}

/// Talks HTTPS to the paired computer. The Bearer token and the certificate pin live only here: the WebView
/// never sees either. Hosts are tried in the order the pairing stored them.
///
/// Several paired computers (two machines, or Windows and macOS on one dual-boot PC, which run different agents with
/// different certificates, often at the same address): `Failover` decides when to look at the others.
/// - When the computer on screen has answered nothing for 30 s, the others are asked in the background and the first
///   that answers is handed to `onSwitch`.
/// - While the panel shows another computer than the user's own pick, the pick is asked every 15 s and handed to
///   `onSwitch` once it answers again.
/// A request is never resent to another computer: a POST may run a command. `onSwitch` gets the id of the computer
/// this client serves, so a switch is applied only if the panel still shows it.
final class AgentClient {
    private let computer: PairedComputer
    private let others: [PairedComputer]
    /// The user's own pick when the panel shows another computer, else nil.
    private let preferred: PairedComputer?
    private let onSwitch: @MainActor (_ from: String, _ to: PairedComputer) -> Void
    private let pinned: PinnedSession
    /// The live stream's own session: it stays open far longer than any request may take.
    private let streamSession: PinnedSession
    private let deviceID: String
    private let appVersion: String
    private let model: String

    private let lock = NSLock()
    private var failover = Failover()
    private var probing = false
    private var checkingPreferred = false
    private var invalidated = false
    /// How the last answer arrived: "usb", "wifi", or "none" after a failure (the bridge's `transport()`).
    private var route = "none"
    /// Counts answers from the computer on screen. A probe started before one of them is stale: the computer is back,
    /// so whatever the probe finds must not take its place.
    private var activeAnswers = 0

    init(
        computer: PairedComputer,
        others: [PairedComputer] = [],
        preferred: PairedComputer? = nil,
        onSwitch: @escaping @MainActor (_ from: String, _ to: PairedComputer) -> Void = { _, _ in }
    ) {
        self.computer = computer
        self.others = others
        self.preferred = preferred.flatMap { pick in others.first { $0.id == pick.id } }
        self.onSwitch = onSwitch
        self.pinned = PinnedSession(pin: computer.fingerprint, timeout: 8)
        self.streamSession = PinnedSession(pin: computer.fingerprint, timeout: 15, resourceTimeout: 24 * 3600)
        self.deviceID = DeviceIdentity.deviceID
        self.appVersion = DeviceIdentity.appVersion
        self.model = DeviceIdentity.model
    }

    /// Forwards one request. Returns nil when no address answered (the caller turns that into the panel's
    /// usual 503 "offline"). Only GET and POST are accepted.
    func request(method: String, pathAndQuery: String, body: Data? = nil, contentType: String? = nil) async -> AgentReply? {
        // A request this client never sends is a mistake in the caller, not a computer that doesn't answer: it must
        // not count towards a switch.
        let upper = method.uppercased()
        guard upper == "GET" || upper == "POST", pathAndQuery.hasPrefix("/") else { return nil }
        let reply = await send(method: upper, pathAndQuery: pathAndQuery, body: body, contentType: contentType)
        if reply == nil { setRoute("none"); activeFailed() } else { activeAnswered() }
        return reply
    }

    /// `method` is GET or POST and `pathAndQuery` starts with "/" (checked by `request`).
    ///
    /// The cable first: the relay at 127.0.0.1:8767 only listens while an authenticated USB pipe exists, so without one
    /// the connection is refused at once. Then the Wi-Fi/Tailscale address that answered last (see `HostChoice`), or the
    /// first of them to answer a quick search. A GET whose address went silent is tried once more on a newly found
    /// address; a POST only when its connection was never made, as it may already have run its command.
    private func send(method upper: String, pathAndQuery: String, body: Data?, contentType: String?) async -> AgentReply? {
        // A POST can start a macro or toggle a switch: it gets the agent's long timeout, like on Android.
        let timeout: TimeInterval = upper == "POST" ? 30 : 8
        switch await attempt(host: Self.usbHost, port: Int(USBLink.proxyPort), method: upper, pathAndQuery: pathAndQuery,
                             body: body, contentType: contentType, timeout: timeout) {
        case .success(let reply):
            setRoute("usb")
            return reply
        case .failure(let error):
            guard HostChoice.mayRetry(method: upper, after: error) else { return nil }
        }

        var tried: Set<String> = []
        for _ in 0..<2 {
            guard let host = await wifiHost(excluding: tried) else { return nil }
            tried.insert(host)
            switch await attempt(host: host, port: computer.port, method: upper, pathAndQuery: pathAndQuery,
                                 body: body, contentType: contentType, timeout: timeout) {
            case .success(let reply):
                remember(host)
                setRoute("wifi")
                return reply
            case .failure(let error):
                if HostChoice.isUnreachable(error) { forget(host) }
                guard HostChoice.mayRetry(method: upper, after: error) else { return nil }
            }
        }
        return nil
    }

    private static let usbHost = "127.0.0.1"

    private func attempt(
        host: String, port: Int, method: String, pathAndQuery: String, body: Data?, contentType: String?, timeout: TimeInterval
    ) async -> Result<AgentReply, Error> {
        guard let url = URL(string: "https://\(host):\(port)\(pathAndQuery)") else { return .failure(URLError(.badURL)) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        identify(&request, token: computer.token)
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if let body { request.httpBody = body }
        do {
            let (response, data) = try await pinned.data(for: request)
            let status = response.statusCode
            if !(100...599).contains(status) || (300..<400).contains(status) {
                return .success(AgentReply(status: 502, contentType: "application/json",
                                           body: Data("{\"error\":\"unexpected response\"}".utf8)))
            }
            return .success(AgentReply(status: status, contentType: response.value(forHTTPHeaderField: "Content-Type"), body: data))
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Which Wi-Fi/Tailscale address

    /// The address that answered last, kept per computer across launches (it is not secret).
    private var knownHost: String?
    private var search: Task<String?, Never>?
    private var hostKey: String { "phonebox.host.\(computer.id)" }

    /// The address to send to: the one that answered last, else the first to answer a search of all of them.
    private func wifiHost(excluding tried: Set<String>) async -> String? {
        if let known = rememberedHost(excluding: tried) { return known }
        let running = searchTask(excluding: tried)
        let found = await running.value
        endSearch(running)
        if let found { remember(found) }
        return found.flatMap { tried.contains($0) ? nil : $0 }
    }

    private func rememberedHost(excluding tried: Set<String>) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if knownHost == nil {
            knownHost = HostChoice.preferred(UserDefaults.standard.string(forKey: hostKey), in: computer.hosts)
        }
        guard let known = knownHost, !tried.contains(known) else { return nil }
        return known
    }

    /// Requests that need an address at the same time share one search.
    private func searchTask(excluding tried: Set<String>) -> Task<String?, Never> {
        lock.lock()
        defer { lock.unlock() }
        if let search { return search }
        let candidates = computer.hosts.filter { !tried.contains($0) }
        let task = Task { await self.firstToAnswer(candidates) }
        search = task
        return task
    }

    private func endSearch(_ task: Task<String?, Never>) {
        lock.lock()
        if search == task { search = nil }
        lock.unlock()
    }

    /// Asks every address at once with a short timeout; the first that answers as this computer wins. A dead VPN or
    /// tunnel address then costs nothing instead of a full timeout on every request.
    private func firstToAnswer(_ hosts: [String]) async -> String? {
        await withTaskGroup(of: String?.self) { group -> String? in
            for host in hosts {
                group.addTask {
                    guard let url = URL(string: "https://\(host):\(self.computer.port)/api/state") else { return nil }
                    var request = URLRequest(url: url)
                    request.timeoutInterval = 3
                    self.identify(&request, token: self.computer.token)
                    guard let (response, _) = try? await self.pinned.data(for: request), response.statusCode == 200 else { return nil }
                    return host
                }
            }
            for await host in group {
                if let host { group.cancelAll(); return host }
            }
            return nil
        }
    }

    private func remember(_ host: String) {
        lock.lock()
        let changed = knownHost != host
        knownHost = host
        lock.unlock()
        if changed { UserDefaults.standard.set(host, forKey: hostKey) }
    }

    private func forget(_ host: String) {
        lock.lock()
        let was = knownHost == host
        if was { knownHost = nil }
        lock.unlock()
        if was { UserDefaults.standard.removeObject(forKey: hostKey) }
    }

    var lastRoute: String {
        lock.lock()
        defer { lock.unlock() }
        return route
    }

    private func setRoute(_ value: String) {
        lock.lock()
        route = value
        lock.unlock()
    }

    /// Opens `/api/stream` (server-sent events): the cable, then the Wi-Fi address chosen as for requests. Returns the
    /// route and the open body, or the HTTP status of a refusal (nil status: nothing answered).
    func openStream(path: String = "/api/stream") async -> Result<(route: String, bytes: URLSession.AsyncBytes), StreamRefusal> {
        var endpoints = [(host: Self.usbHost, port: Int(USBLink.proxyPort))]
        if let host = await wifiHost(excluding: []) { endpoints.append((host: host, port: computer.port)) }
        for endpoint in endpoints {
            guard !Task.isCancelled else { break }
            guard let url = URL(string: "https://\(endpoint.host):\(endpoint.port)\(path)") else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            identify(&request, token: computer.token)
            let response: HTTPURLResponse
            let bytes: URLSession.AsyncBytes
            do {
                (response, bytes) = try await streamSession.bytes(for: request)
            } catch {
                if endpoint.host != Self.usbHost, HostChoice.isUnreachable(error) { forget(endpoint.host) }
                continue
            }
            guard response.statusCode == 200 else {
                bytes.task.cancel()
                return .failure(StreamRefusal(status: response.statusCode))
            }
            return .success((endpoint.host == Self.usbHost ? "usb" : "wifi", bytes))
        }
        return .failure(StreamRefusal(status: nil))
    }

    struct StreamRefusal: Error {
        let status: Int?
    }

    private func identify(_ request: inout URLRequest, token: String) {
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(appVersion, forHTTPHeaderField: "X-PhoneBox-App")
        request.setValue("ios", forHTTPHeaderField: "X-PhoneBox-Platform")
        request.setValue(deviceID, forHTTPHeaderField: "X-PhoneBox-Device")
        request.setValue(model, forHTTPHeaderField: "X-PhoneBox-Model")
    }

    // MARK: - Another paired computer

    private func activeAnswered() {
        lock.lock()
        activeAnswers &+= 1
        failover.answered()
        let pick = preferred
        let check = pick != nil && !invalidated && !checkingPreferred && failover.shouldCheckPreferred(at: Date())
        if check { checkingPreferred = true }
        lock.unlock()
        guard check, let pick else { return }

        Task.detached(priority: .utility) { [self] in
            let back = await answers(pick)
            if finishPreferredCheck(), back { await onSwitch(computer.id, pick) }
        }
    }

    /// Ends a check of the user's pick; false when this client was invalidated meanwhile.
    private func finishPreferredCheck() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        checkingPreferred = false
        return !invalidated
    }

    private func activeFailed() {
        lock.lock()
        guard !others.isEmpty, !invalidated, !probing, failover.failed(at: Date()) else { lock.unlock(); return }
        probing = true
        let startedAt = activeAnswers
        lock.unlock()

        Task.detached(priority: .utility) { [self] in
            let found = await withTaskGroup(of: PairedComputer?.self) { group -> PairedComputer? in
                for candidate in others {
                    group.addTask { await self.answers(candidate) ? candidate : nil }
                }
                for await result in group {
                    if let result { group.cancelAll(); return result }
                }
                return nil
            }
            // A panel that went away meanwhile (the user picked another computer, or the pairings changed) must not be
            // overruled, and neither may a computer on screen that answered again while the probe ran.
            if finishProbe(found: found != nil, startedAt: startedAt), let found { await onSwitch(computer.id, found) }
        }
    }

    /// Ends a probe; false when its result must be dropped: this client was invalidated, or the computer on screen
    /// answered after the probe started.
    private func finishProbe(found: Bool, startedAt: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        probing = false
        failover.probeFinished(found: found, at: Date())
        return !invalidated && activeAnswers == startedAt
    }

    /// Whether a paired computer answers on one of its Wi-Fi/Tailscale addresses with its own certificate and
    /// accepts its token. The USB relay is left out: it belongs to the active computer's pairing.
    private func answers(_ candidate: PairedComputer) async -> Bool {
        let session = PinnedSession(pin: candidate.fingerprint, timeout: 4)
        defer { session.invalidate() }
        for host in candidate.hosts {
            guard !Task.isCancelled,
                  let url = URL(string: "https://\(host):\(candidate.port)/api/state") else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 4
            identify(&request, token: candidate.token)
            if let (response, _) = try? await session.data(for: request), response.statusCode == 200 { return true }
        }
        return false
    }

    /// The app came back to the foreground: requests that failed before it was suspended don't count any more.
    func appResumed() {
        lock.lock()
        failover.resumed()
        lock.unlock()
    }

    func invalidate() {
        lock.lock()
        invalidated = true
        lock.unlock()
        pinned.invalidate()
        streamSession.invalidate()
    }
}
