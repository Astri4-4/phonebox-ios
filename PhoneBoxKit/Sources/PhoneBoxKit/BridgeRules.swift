import Foundation

/// Input checks for the native `window.Android` bridge. The panel is trusted less than native code: every value it
/// passes is checked here before it reaches a system API (the same rules as MainActivity.Bridge on Android).
public enum BridgeRules {
    /// `owner/name` as GitHub allows it; the address is built natively, so the page can open nothing but a pull request.
    public static func gitHubPullRequestURL(repo: String, number: Int) -> String? {
        guard number > 0, repo.count <= 140 else { return nil }
        let parts = repo.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        for part in parts {
            guard !part.isEmpty, part != ".", part != "..", part.allSatisfy(allowed.contains) else { return nil }
        }
        return "https://github.com/\(repo)/pull/\(number)"
    }

    /// A "wait,vibrate,wait,vibrate…" list of milliseconds as (start, duration) pulses in seconds. At most 32 pulses and
    /// 10 s in all, so a page cannot keep the motor running.
    public static func buzzPulses(_ pattern: String) -> [(start: Double, duration: Double)] {
        let values = pattern.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        var pulses: [(start: Double, duration: Double)] = []
        var t = 0
        for (index, ms) in values.enumerated() where ms >= 0 {
            if index % 2 == 1, ms > 0 { pulses.append((Double(t) / 1000, Double(min(ms, 2000)) / 1000)) }
            t += ms
            if t > 10_000 || pulses.count >= 32 { break }
        }
        return pulses
    }

    /// A BCP 47 tag for the speech recognizer, cut like Android's (letters, digits and dashes, 20 characters).
    public static func languageTag(_ raw: String) -> String {
        String(raw.prefix(20).filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
    }

    /// The standby modes the agent sends; anything else is "off" (keep the screen on).
    public static func standbyMode(_ raw: String) -> String {
        let mode = raw.trimmingCharacters(in: .whitespaces).lowercased()
        return mode == "power" || mode == "data" ? mode : "off"
    }
}
