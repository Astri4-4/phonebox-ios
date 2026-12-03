import AVFoundation
import CoreHaptics
import PhoneBoxKit
import UIKit
import WebKit

/// The iOS side of the panel's `window.Android` bridge (MainActivity.Bridge on Android).
///
/// Android's bridge is synchronous: `Android.battery(key)` returns a value at once. WKWebView has no synchronous
/// message channel except the JavaScript `prompt()` panel, so PanelShim.js defines `window.Android` with one function
/// per method in `methods`, each sending `prompt("phonebox-bridge", {k, m, a})`; PanelView passes those prompts here
/// and answers with the JSON of the result. Only the main frame of the panel's own origin gets an answer, and only with
/// the per-launch key (the same fail-closed rule as Android).
///
/// Android-only features with no iOS equivalent are left out of `methods`, so the panel shows them as unavailable:
/// light/proximity sensors, volume-key paging, screen pinning, the home-screen role, the phone's own media session,
/// alarms, the phone bridge screen and Wake-on-LAN (it needs Apple's multicast entitlement).
@MainActor
final class NativeBridge {
    static let promptTag = "phonebox-bridge"
    static let methods = [
        "battery", "buzz", "haptic", "is24Hour", "pcs", "connectionSettings", "selectPc", "forgetPc", "setBrightness",
        "setOrientation", "setStandby", "transport", "sensors", "version", "canListen", "listen", "stopListening",
        "cancelListening", "trackpad", "openGitHubPullRequest", "setTorch",
    ]

    /// What the bridge needs from the app around the panel.
    struct Host {
        var computers: @MainActor () -> [(id: String, name: String, active: Bool)]
        var select: @MainActor (String) -> Void
        var forget: @MainActor (String) -> Void
        var showOptions: @MainActor () -> Void
    }

    weak var webView: WKWebView?
    private let client: AgentClient
    private let host: Host
    private lazy var dictation = Dictation { [weak self] kind, text, id in
        self?.js("window.onAndroidSpeech && window.onAndroidSpeech(\(Self.quote(kind)), \(Self.quote(text)), \(id))")
    }

    init(client: AgentClient, host: Host) {
        self.client = client
        self.host = host
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    // MARK: - Dispatch

    /// Answers one prompt from PanelShim.js; nil for anything that is not a valid bridge call.
    func answer(_ payload: String, key: String) -> String? {
        guard let data = payload.data(using: .utf8),
              let call = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              call["k"] as? String == key,
              let method = call["m"] as? String else { return nil }
        let args = call["a"] as? [Any] ?? []
        let result = dispatch(method, Args(args))
        guard let json = try? JSONSerialization.data(withJSONObject: result, options: .fragmentsAllowed) else { return "null" }
        return String(data: json, encoding: .utf8)
    }

    private func dispatch(_ method: String, _ a: Args) -> Any {
        switch method {
        case "battery": return battery()
        case "buzz": buzz(a.string(0))
        case "haptic": UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case "is24Hour": return !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
        case "pcs": return pcs()
        case "connectionSettings": host.showOptions()
        case "selectPc": host.select(a.string(0))
        case "forgetPc": host.forget(a.string(0))
        case "setBrightness": setBrightness(a.double(0))
        case "setOrientation": setOrientation(a.string(0))
        case "setStandby": setStandby(a.string(0), grace: a.double(1))
        case "transport": return client.lastRoute
        case "sensors": return "{\"light\":false,\"proximity\":false}"
        case "version": return DeviceIdentity.appVersion
        case "canListen": return dictation.available
        case "listen": return dictation.start(lang: BridgeRules.languageTag(a.string(0)), offline: a.bool(1))
        case "stopListening": dictation.stop(Int(a.double(0)))
        case "cancelListening": dictation.cancel(Int(a.double(0)))
        case "trackpad": trackpad(a.string(0), dx: a.double(1), dy: a.double(2), delta: a.double(3))
        case "openGitHubPullRequest":
            guard let link = BridgeRules.gitHubPullRequestURL(repo: a.string(0), number: Int(a.double(1))),
                  let url = URL(string: link) else { return false }
            UIApplication.shared.open(url)
            return true
        case "setTorch": return setTorch(a.bool(0))
        default: break
        }
        return NSNull()
    }

    /// JSON arguments with Android's coercions: a missing or mistyped argument is "", 0 or false.
    private struct Args {
        let values: [Any]
        init(_ values: [Any]) { self.values = values }
        func string(_ i: Int) -> String { i < values.count ? values[i] as? String ?? "" : "" }
        func double(_ i: Int) -> Double {
            guard i < values.count, let n = values[i] as? NSNumber, n.doubleValue.isFinite else { return 0 }
            return n.doubleValue
        }
        func bool(_ i: Int) -> Bool { i < values.count ? (values[i] as? NSNumber)?.boolValue ?? false : false }
    }

    // MARK: - Lifecycle

    /// The panel went to the background: give back what it borrowed from the system.
    func paused() {
        _ = setTorch(false)
        restoreBrightness()
        dictation.cancelAll()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func resumed() { applyKeepAwake() }

    // MARK: - Battery

    private func battery() -> String {
        let device = UIDevice.current
        let level = device.batteryLevel < 0 ? -1 : Int((device.batteryLevel * 100).rounded())
        let plugged = device.batteryState == .charging || device.batteryState == .full
        // iOS tells neither the charger type nor the temperature; usb stays null like an Android phone that can't tell
        return "{\"level\":\(level),\"plugged\":\(plugged),\"temp\":0,\"source\":\"\",\"usb\":null}"
    }

    // MARK: - Computers

    private func pcs() -> String {
        let list = host.computers().map { ["id": $0.id, "name": $0.name, "active": $0.active] as [String: Any] }
        guard let data = try? JSONSerialization.data(withJSONObject: list) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    // MARK: - Screen

    private var savedBrightness: CGFloat?
    private var screen: UIScreen? { webView?.window?.windowScene?.screen }

    /// 0…1 sets the screen; a negative value gives it back to the system setting.
    private func setBrightness(_ value: Double) {
        guard let screen else { return }
        if value < 0 { restoreBrightness(); return }
        if savedBrightness == nil { savedBrightness = screen.brightness }
        screen.brightness = CGFloat(min(1, max(0.01, value)))
    }

    private func restoreBrightness() {
        guard let saved = savedBrightness else { return }
        screen?.brightness = saved
        savedBrightness = nil
    }

    private func setOrientation(_ mode: String) {
        let mask: UIInterfaceOrientationMask
        switch mode {
        case "portrait": mask = .portrait
        case "auto": mask = UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
        default: mask = .landscape
        }
        guard AppDelegate.orientations != mask else { return }
        AppDelegate.orientations = mask
        guard let scene = webView?.window?.windowScene else { return }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
    }

    // MARK: - Standby (keep the screen on)

    private var standbyMode = "off"
    private var standbyGrace: TimeInterval = 30
    private var downSince: Date?
    private var standbyTimer: Timer?

    /// "off": the screen stays on while the panel is in front. "power": only while charging. "data": only while the
    /// computer answers. Either condition may fail for the grace time before the screen is allowed to sleep.
    private func setStandby(_ mode: String, grace: Double) {
        standbyMode = BridgeRules.standbyMode(mode)
        standbyGrace = min(600, max(3, grace))
        downSince = nil
        standbyTimer?.invalidate()
        standbyTimer = nil
        if standbyMode != "off" {
            standbyTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.applyKeepAwake() }
            }
        }
        applyKeepAwake()
    }

    private func applyKeepAwake() {
        let up: Bool
        switch standbyMode {
        case "power": up = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
        case "data": up = client.lastRoute != "none"
        default: up = true
        }
        if up { downSince = nil } else if downSince == nil { downSince = Date() }
        let awake = downSince.map { Date().timeIntervalSince($0) < standbyGrace } ?? true
        if UIApplication.shared.isIdleTimerDisabled != awake { UIApplication.shared.isIdleTimerDisabled = awake }
    }

    // MARK: - Torch

    private func setTorch(_ on: Bool) -> Bool {
        if on, UIApplication.shared.applicationState != .active { return false }
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch, device.isTorchAvailable else { return false }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if on { try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel) } else { device.torchMode = .off }
            return true
        } catch {
            return false
        }
    }

    // MARK: - Haptics

    private var hapticEngine: CHHapticEngine?

    private func buzz(_ pattern: String) {
        let pulses = BridgeRules.buzzPulses(pattern)
        guard !pulses.isEmpty, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            if hapticEngine == nil {
                let engine = try CHHapticEngine()
                engine.resetHandler = { [weak engine] in try? engine?.start() }
                hapticEngine = engine
            }
            guard let engine = hapticEngine else { return }
            try engine.start()
            let events = pulses.map {
                CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
                ], relativeTime: $0.start, duration: $0.duration)
            }
            try engine.makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: CHHapticTimeImmediate)
        } catch {
            hapticEngine = nil
        }
    }

    // MARK: - Trackpad

    private static let trackpadTypes: Set<String> = [
        "move", "click", "rightClick", "mousedown", "mouseup", "scroll", "hscroll",
        "swipe3up", "swipe3down", "swipe3left", "swipe3right", "swipe4up", "swipe4down", "swipe4left", "swipe4right",
        "spread", "pinch",
    ]
    private var trackpadQueue: [(type: String, dx: Double, dy: Double, delta: Double)] = []
    private var trackpadBusy = false

    /// One request at a time; moves and scrolls that come in meanwhile are added up (AgentLink.coalesceHttpTrackpad).
    private func trackpad(_ type: String, dx: Double, dy: Double, delta: Double) {
        guard Self.trackpadTypes.contains(type) else { return }
        if trackpadBusy {
            if let last = trackpadQueue.last, last.type == type, type == "move" || type == "scroll" {
                trackpadQueue[trackpadQueue.count - 1] = (type, last.dx + dx, last.dy + dy, last.delta + delta)
            } else if trackpadQueue.count < 64 {
                trackpadQueue.append((type, dx, dy, delta))
            }
            return
        }
        trackpadBusy = true
        let body = try? JSONSerialization.data(withJSONObject: ["type": type, "dx": dx, "dy": dy, "delta": delta])
        Task { [weak self, client] in
            _ = await client.request(method: "POST", pathAndQuery: "/api/trackpad", body: body, contentType: "application/json")
            guard let self else { return }
            self.trackpadBusy = false
            if !self.trackpadQueue.isEmpty {
                let next = self.trackpadQueue.removeFirst()
                self.trackpad(next.type, dx: next.dx, dy: next.dy, delta: next.delta)
            }
        }
    }

    // MARK: - JavaScript

    private func js(_ source: String) {
        webView?.evaluateJavaScript(source, completionHandler: nil)
    }

    static func quote(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed),
              let quoted = String(data: data, encoding: .utf8) else { return "\"\"" }
        return quoted
    }
}
