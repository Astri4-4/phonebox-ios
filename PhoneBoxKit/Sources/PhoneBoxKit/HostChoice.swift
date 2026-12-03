import Foundation

/// Which of a paired computer's addresses to use, and when a failed request may move to another one.
///
/// A pairing link lists every private address the computer has, VPN and tunnel adapters included (a WireGuard
/// 10.0.0.2 can come before the real Wi-Fi 192.168.1.x). Trying them in order on every request costs a full timeout
/// per dead address, longer than the panel waits (2.5 s), so the panel looked offline. Like AgentLink.preferredHost on
/// Android, the client remembers the address that answered and searches all of them at once only when it has none.
public enum HostChoice {
    /// The remembered address if it is still one of the computer's, else nil (search).
    public static func preferred(_ remembered: String?, in hosts: [String]) -> String? {
        guard let remembered, hosts.contains(remembered) else { return nil }
        return remembered
    }

    /// The address did not answer at all (as opposed to answering with an error status): forget it and search again.
    public static func isUnreachable(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        switch code {
        case .timedOut, .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet,
             .dnsLookupFailed, .secureConnectionFailed, .serverCertificateUntrusted, .cancelled:
            return true
        default:
            return false
        }
    }

    /// Whether a request that failed with `error` may be sent again to another address. A GET may; a POST only when
    /// the connection was never made, because a POST that reached the computer may already have run its command.
    public static func mayRetry(method: String, after error: Error) -> Bool {
        if method.uppercased() == "GET" { return isUnreachable(error) }
        guard let code = (error as? URLError)?.code else { return false }
        return code == .cannotConnectToHost || code == .cannotFindHost
    }
}
