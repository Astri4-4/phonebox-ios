import Foundation

/// Which navigations the panel's WebView lets a frame make, apart from the panel's own origin and `about:srcdoc`.
///
/// A Custom HTML widget given a web page by address (a Home Assistant dashboard, a homelab status page, …) loads
/// it in a sandboxed iframe without `allow-top-navigation`, so the page cannot move the panel itself. Such a frame
/// may load any https page; http is left out because the app has no App Transport Security exception.
/// The main frame never leaves the panel.
public enum FramePolicy {
    public static func allowsSubframe(_ url: URL, isMainFrame: Bool?) -> Bool {
        isMainFrame == false && url.scheme?.lowercased() == "https" && url.host?.isEmpty == false
    }
}
