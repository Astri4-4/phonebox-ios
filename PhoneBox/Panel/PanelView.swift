import SwiftUI
import WebKit
import PhoneBoxKit

/// The PhoneBox panel (the same HTML/JS the Android app ships) in a WKWebView.
///
/// The page is served from the app bundle under a private `phonebox://localhost/www/…` origin, so it behaves
/// like a normal web page (modules, localStorage) while no file URL APIs exist. `/agent/*` requests never leave
/// the app as WebView requests: images go through the scheme handler and `fetch()` through the message bridge,
/// and both use the native AgentClient, which adds the Bearer token and pins the certificate.
struct PanelView: UIViewRepresentable {
    let computer: PairedComputer
    /// The other paired computers, asked when this one stops answering.
    let others: [PairedComputer]
    /// The user's own pick when this is another computer: asked now and then, and returned to once it answers.
    let preferred: PairedComputer?
    let usb: USBLink
    /// What the native `window.Android` bridge may do with the pairings and the options sheet.
    let host: NativeBridge.Host
    let onSwitch: @MainActor (_ from: String, _ to: PairedComputer) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(computer: computer, others: others, preferred: preferred, usb: usb, host: host, onSwitch: onSwitch)
    }

    func makeUIView(context: Context) -> WKWebView {
        context.coordinator.makeWebView()
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.shutdown()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let client: AgentClient
        private let usb: USBLink
        private let schemeHandler: PanelSchemeHandler
        private let proxyHandler: PanelProxyHandler
        private let bridgeKey: String
        private let bridge: NativeBridge
        private var stream: AgentStream?
        private var webView: WKWebView?
        private var loaded = false
        private var observers: [NSObjectProtocol] = []

        init(
            computer: PairedComputer,
            others: [PairedComputer],
            preferred: PairedComputer?,
            usb: USBLink,
            host: NativeBridge.Host,
            onSwitch: @escaping @MainActor (_ from: String, _ to: PairedComputer) -> Void
        ) {
            let client = AgentClient(computer: computer, others: others, preferred: preferred, onSwitch: onSwitch)
            let key = UUID().uuidString
            self.client = client
            self.usb = usb
            self.schemeHandler = PanelSchemeHandler(client: client)
            self.proxyHandler = PanelProxyHandler(client: client, bridgeKey: key)
            self.bridgeKey = key
            self.bridge = NativeBridge(client: client, host: host)
            super.init()
            stream = AgentStream(client: client) { [weak self] event, data in
                self?.webView?.evaluateJavaScript(
                    "window.onAgentStream && window.onAgentStream(\(NativeBridge.quote(event)), \(NativeBridge.quote(data)))"
                )
            }
            let center = NotificationCenter.default
            // iOS suspends the app in the background: failures before and after that are not one outage. The panel is
            // told, as Android's onPause/onResume tell it, so it stops polling and catches up at once on return.
            observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resume() }
            })
            observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.pause() }
            })
        }

        private func resume() {
            client.appResumed()
            bridge.resumed()
            stream?.start()
            webView?.evaluateJavaScript("window.onAppPause && window.onAppPause(false)")
        }

        private func pause() {
            stream?.stop()
            bridge.paused()
            webView?.evaluateJavaScript("window.onAppPause && window.onAppPause(true)")
        }

        func makeWebView() -> WKWebView {
            if let webView { return webView }

            let configuration = WKWebViewConfiguration()
            configuration.setURLSchemeHandler(schemeHandler, forURLScheme: PanelSchemeHandler.scheme)
            configuration.websiteDataStore = .default()
            configuration.allowsInlineMediaPlayback = true
            configuration.mediaTypesRequiringUserActionForPlayback = []
            configuration.defaultWebpagePreferences.allowsContentJavaScript = true

            let controller = configuration.userContentController
            let shim = Self.panelShim(bridgeKey: bridgeKey, methods: NativeBridge.methods)
            controller.addUserScript(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            let languages = Self.languagesJSON()
            controller.addUserScript(WKUserScript(
                source: "window.__phoneboxLanguages = \(languages); window.__phoneboxIOS = true;",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
            controller.addScriptMessageHandler(proxyHandler, contentWorld: .page, name: PanelProxyHandler.messageName)
            // iPhone-sized adjustments to the vendored panel, after its own style.css so the same selectors win
            if let css = Self.bundledText("PanelIOS", "css") {
                controller.addUserScript(WKUserScript(
                    source: "(function(){var s=document.createElement('style');s.id='phonebox-ios';s.textContent=\(NativeBridge.quote(css));document.head.appendChild(s);})();",
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                ))
            }

            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.navigationDelegate = self
            webView.uiDelegate = self
            webView.isOpaque = false
            webView.backgroundColor = .black
            webView.scrollView.backgroundColor = .black
            webView.scrollView.bounces = false
            webView.scrollView.contentInsetAdjustmentBehavior = .never
            webView.allowsBackForwardNavigationGestures = false
            webView.allowsLinkPreview = false

            self.webView = webView
            bridge.webView = webView
            bridge.resumed()
            usb.start()
            if UIApplication.shared.applicationState != .background { stream?.start() }
            load(webView)
            return webView
        }

        private func load(_ webView: WKWebView) {
            guard !loaded else { return }
            loaded = true
            guard let url = URL(string: "\(PanelSchemeHandler.scheme)://\(PanelSchemeHandler.host)/www/index.html") else { return }
            webView.load(URLRequest(url: url))
        }

        func shutdown() {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
            stream?.stop()
            stream = nil
            bridge.paused()
            usb.stop()
            client.invalidate()
            webView?.stopLoading()
            webView?.configuration.userContentController.removeScriptMessageHandler(forName: PanelProxyHandler.messageName)
            webView?.navigationDelegate = nil
            webView?.uiDelegate = nil
            webView = nil
        }

        private static func bundledText(_ name: String, _ ext: String) -> String? {
            guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
            return try? String(contentsOf: url, encoding: .utf8)
        }

        private static func panelShim(bridgeKey: String, methods: [String]) -> String {
            let source = bundledText("PanelShim", "js") ?? ""
            let quotedKey = bridgeKey.replacingOccurrences(of: "'", with: "")
            let list = (try? JSONSerialization.data(withJSONObject: methods)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
            return "window.__phoneboxBridgeKey = '\(quotedKey)';\nwindow.__phoneboxBridgeMethods = \(list);\n" + source
        }

        private static func languagesJSON() -> String {
            let data = (try? JSONSerialization.data(withJSONObject: Locale.preferredLanguages)) ?? Data("[]".utf8)
            return String(data: data, encoding: .utf8) ?? "[]"
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if url.scheme == PanelSchemeHandler.scheme, url.host == PanelSchemeHandler.host {
                decisionHandler(.allow)
                return
            }
            if url.absoluteString == "about:srcdoc", navigationAction.targetFrame?.isMainFrame == false {
                decisionHandler(.allow)
                return
            }
            // a web page by address in a Custom HTML widget (see FramePolicy)
            if FramePolicy.allowsSubframe(url, isMainFrame: navigationAction.targetFrame?.isMainFrame) {
                decisionHandler(.allow)
                return
            }
            // Links the panel opens (widget shortcuts, Steam pages, …) belong to the system browser; the panel
            // itself stays on its own origin.
            if navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        /// The synchronous `window.Android` channel (see NativeBridge): answered only for the panel's own main frame.
        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            guard prompt == NativeBridge.promptTag,
                  frame.isMainFrame,
                  frame.securityOrigin.protocol == PanelSchemeHandler.scheme,
                  frame.securityOrigin.host == PanelSchemeHandler.host,
                  let payload = defaultText else {
                completionHandler(nil)
                return
            }
            completionHandler(bridge.answer(payload, key: bridgeKey))
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url { UIApplication.shared.open(url) }
            return nil
        }
    }
}
