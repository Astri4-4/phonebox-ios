import PhoneBoxKit
import SwiftUI

@main
struct PhoneBoxApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var pairing = PairingStore()
    /// A `phonebox://pair?…` link opened from the Camera app, Safari or Messages, waiting for confirmation.
    @State private var incomingLink: PairLink?
    @State private var linkError: String?

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(pairing)
                .preferredColorScheme(.dark)
                .tint(Color(red: 1.0, green: 0.62, blue: 0.24))
                .onOpenURL { url in
                    // only pairing links: anything else under the scheme is ignored, never acted on
                    guard let link = PairLink(url: url) else {
                        linkError = "That is not a PhoneBox pairing link."
                        return
                    }
                    pairing.errorMessage = nil
                    incomingLink = link
                }
                .fullScreenCover(item: $incomingLink) { link in
                    PairConfirmationView(
                        link: link,
                        busy: pairing.isPairing,
                        onCancel: { incomingLink = nil },
                        onConfirm: {
                            Task {
                                await pairing.pair(with: link)
                                if let message = pairing.errorMessage { linkError = message }
                                incomingLink = nil
                            }
                        }
                    )
                }
                .alert("Pairing", isPresented: Binding(get: { linkError != nil }, set: { if !$0 { linkError = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(linkError ?? "")
                }
        }
    }
}

/// Holds the orientations the panel asked for (Android's setOrientation); UIKit asks the app delegate.
final class AppDelegate: NSObject, UIApplicationDelegate {
    @MainActor static var orientations: UIInterfaceOrientationMask = .all

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { Self.orientations }
    }
}
