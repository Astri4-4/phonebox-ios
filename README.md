<p align="center"><img src="PhoneBox/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="96" alt="PhoneBox icon"></p>

<h1 align="center">PhoneBox for iOS 27</h1>

<p align="center"><b>Turn an iPhone or iPad into a desk panel for your computer.</b><br>
PC stats, AI coding sessions, music and touch controls, over Wi-Fi, Tailscale or the USB cable.</p>

<p align="center">
  <a href="../../actions/workflows/ios.yml"><img src="../../actions/workflows/ios.yml/badge.svg" alt="Build status"></a>
  <img src="https://img.shields.io/badge/iOS-27%2B-black" alt="iOS 27+">
  <img src="https://img.shields.io/badge/Xcode-27-147EFB" alt="Xcode 27">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
</p>

This is an iOS 27 port of [PhoneBox](https://github.com/ersinkoc/phonebox), which pairs a full-screen phone app
with a small desktop agent. Upstream ships an Android app and an experimental iOS companion. This repository takes
that companion further: an iOS 27-only app that shows the same panel (148 widgets, 30 templates, the visual editor
on the computer) and implements the Android app's native bridge, live event stream and pairing links. A GitHub
Actions pipeline builds the IPA.

The **desktop agent is unchanged**: install it from upstream (Windows, Linux, macOS) and pair this app with it.

## What works

| Feature | Android app | This app |
|---|---|---|
| Pairing by QR code, check code, pinned TLS certificate, token in the Keychain | ✓ | ✓ |
| `phonebox://pair` links opened from the Camera app, Safari or Messages | ✓ | ✓ |
| Several computers, automatic failover, switching from the panel's overview | ✓ | ✓ |
| USB cable (agent dials in through usbmuxd) | ✓ (adb) | ✓ |
| Live event stream (`/api/stream`), polling fallback | ✓ | ✓ |
| Phone battery report (the agent's charge guard) | ✓ | ✓ (iOS gives no temperature or charger type) |
| Screen brightness: night screen and screen torch | ✓ | ✓ |
| Flashlight (night screen) | ✓ | ✓ |
| Haptics and notification vibration patterns | ✓ | ✓ (Core Haptics) |
| Dictation widget | ✓ | ✓ (Speech framework, on-device when asked) |
| Trackpad widget | ✓ | ✓ |
| Forced orientation (landscape, portrait or auto) | ✓ | ✓ |
| Keep the screen on, standby by power or data | ✓ | ✓ (idle timer) |
| 12/24-hour clock from the system setting | ✓ | ✓ |
| Open a GitHub pull request from the panel | ✓ | ✓ |
| Custom HTML widget with a web page by address (Home Assistant, a homelab status page, …) | ✓ | ✓ (https only) |
| Room light and proximity sensors | ✓ | iOS has no public API |
| Volume keys flip pages | ✓ | iOS has no public API |
| Screen pinning, home-screen app | ✓ | Use Guided Access (Settings › Accessibility) |
| The phone's own Now Playing, next alarm | ✓ | iOS has no public API |
| Wake-on-LAN | ✓ | Needs Apple's multicast entitlement |
| Phone bridge (clipboard and notifications to a Mac) | ✓ | Not implemented |

Features without an iOS equivalent are not added to `window.Android`, so the panel shows them as unavailable
rather than pretending they work.

## Install

### SideStore or AltStore (recommended)

Every release publishes a source that SideStore and AltStore can follow. Add it once, and new releases appear as
updates:

1. In SideStore, open **Sources › +** (AltStore: **Browse › Sources › +**).
2. Enter `https://github.com/Astri4-4/phonebox-ios/releases/latest/download/source.json`.
3. Open **PhoneBox** in that source and tap **Free** to install. SideStore signs it with your Apple ID.

Or install the IPA directly: download `PhoneBox-unsigned.ipa` from the [latest release](../../releases/latest)
and open it with SideStore (**My Apps › +**).

### Unsigned IPA (other sideloading tools)

Every build of `main` and every release has **PhoneBox-unsigned.ipa**: download it from the
[latest release](../../releases/latest) or from a [workflow run](../../actions/workflows/ios.yml)'s artifacts,
then install it with a tool that signs it with your own Apple ID: AltStore, SideStore or Sideloadly. A free Apple ID
signature lasts 7 days.

### Signed IPA (your Apple Developer account)

Add these repository secrets (Settings › Secrets and variables › Actions) and the workflow also builds
**PhoneBox.ipa**, signed for your devices:

| Secret | Contents |
|---|---|
| `IOS_CERTIFICATE_P12_BASE64` | Your Apple Distribution (or Development) certificate with its key, exported as .p12, base64-encoded (`base64 -i cert.p12`) |
| `IOS_CERTIFICATE_PASSWORD` | The .p12 password |
| `IOS_PROVISIONING_PROFILE_BASE64` | An Ad Hoc (or Development) provisioning profile for your App ID, base64-encoded |

The bundle identifier, team and profile are read from the provisioning profile. The export method defaults to
`release-testing` (Ad Hoc); set the repository **variable** `IOS_EXPORT_METHOD` to `debugging` for a development
profile, or `app-store-connect` for TestFlight. Install an Ad Hoc IPA with Apple Configurator or Xcode's Devices
window.

## Pair with your computer

The QR code comes from the **desktop agent on your computer**, not from this app.

1. Install the [PhoneBox desktop agent](https://github.com/ersinkoc/phonebox#1-install-the-desktop-agent) on the
   computer.
2. On the computer, open the agent's settings: <http://127.0.0.1:8765> in a browser, or the tray icon on Windows.
3. Open **System › Wi-Fi & Tailscale** (direct link: <http://127.0.0.1:8765/#s/system/wifi>; older agents have it
   under **General**) and turn on **Let the phone connect without the USB cable**.
   Click **Save**, then **Restart to apply** at the top. The line next to **Pair a phone over Wi-Fi** then says
   "Listening on port 8766". Allow the agent through the firewall if asked.
4. Click **Pair a phone over Wi-Fi**. The window shows **two QR codes**: the first downloads the Android app (ignore
   it), the **second pairs**. Scan the second with this app (**Scan the pairing QR code**) or with the Camera app
   (the link opens PhoneBox). You can also copy its link and use **Paste a pairing link**.
5. Check that the code on the phone matches the one in that window, then tap **Pair**. A pairing code works once
   and expires after 5 minutes; click **Pair a phone over Wi-Fi** again for a new one.

The iPhone and the computer must be on the same Wi-Fi network, or both on Tailscale. Allow **Local Network** access when iOS asks: without it every request to a LAN address fails. Only private LAN
addresses (10/8, 172.16/12, 192.168/16) and Tailscale addresses (100.64/10) are accepted from a pairing link.

Edit pages on the computer under **Pages**. Swipe or tap the page dots to move between them. The panel fills the
whole screen, with no status bar or bar of the app's own. To reach the paired computers, their certificate and check
code, the USB state and **Forget this computer**, long-press a page to open the overview, then tap **Wi-Fi**.

### USB cable

iOS has no `adb reverse`, so the direction is inverted. The app listens on loopback, and the agent finds the
iPhone through usbmuxd and dials in. Every pipe must answer a fresh nonce with `HMAC-SHA256(token, nonce)` before it
is used. TLS runs end to end through the pipe, so the agent only moves ciphertext. Pair over Wi-Fi once, keep the
agent's Wi-Fi listener on (it lends its certificate and token to USB), then connect the iPhone, unlock it and tap
**Trust**. The agent needs usbmuxd: Apple Devices or iTunes on Windows, libimobiledevice on Linux, built into macOS.

## Build from source

Requirements: macOS with **Xcode 27** (iOS 27 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open PhoneBox.xcodeproj        # choose your team under Signing & Capabilities, pick a device, Run
scripts/build-ipa.sh           # or: dist/PhoneBox-unsigned.ipa, exactly as CI builds it
```

`project.yml` is the checked-in project definition; the generated `PhoneBox.xcodeproj` and `Support/Info.plist`
are ignored by git.

The pairing, proxy, stream and bridge rules live in the `PhoneBoxKit` Swift package, which builds anywhere Swift
runs, Linux included:

```sh
swift test --package-path PhoneBoxKit
```

### The panel

`www/` is the web panel, vendored unchanged from upstream's `android/app/src/main/assets/www` (the panel's single
source). `www/UPSTREAM` records the commit. To update it:

```sh
scripts/sync-panel.sh          # the pinned commit again
scripts/sync-panel.sh main     # or any upstream tag, branch or commit
```

Review the diff. If the panel starts calling a new `window.Android` method, add it to `NativeBridge.methods`.

## CI and releases

[`.github/workflows/ios.yml`](.github/workflows/ios.yml) runs on every push and pull request:

1. **PhoneBoxKit tests**: `swift test` in the `swift:6.4` container on Linux.
2. **Build IPA** on GitHub's `xcode-27` runner (macOS 27, Xcode 27, iOS 27 SDK): `scripts/build-ipa.sh`
   generates the project, builds for devices, checks that the bundle carries the panel, shim, icon, iOS 27 minimum
   and `phonebox://` scheme, and packages `PhoneBox-unsigned.ipa`. With the signing secrets it also archives
   and exports `PhoneBox.ipa`. Both are uploaded with `SHA256SUMS.txt`.
3. **GitHub release** for tags `v*`: the IPA files, checksums, that version's notes from
   [CHANGELOG.md](CHANGELOG.md), and `source.json` plus `icon.png` for SideStore and AltStore.
   `scripts/make-source.py` writes the source from the IPA's own Info.plist.

To release: update `MARKETING_VERSION` in `project.yml` and `CHANGELOG.md`, then
`git tag v1.0.0 && git push origin v1.0.0`. The tag sets the version and the run number sets the build number.

## How it works

```
PhoneBox/
├── PhoneBoxApp.swift          entry point, phonebox:// links, orientation lock
├── RootView.swift             panel screen and the computers sheet
├── UnpairedView.swift         welcome, QR and paste flows
├── PairConfirmationView.swift
├── Bridge/                    window.Android: NativeBridge (battery, screen, torch, haptics, trackpad, …), Dictation
├── Panel/                     WKWebView host, scheme handler, fetch proxy, live AgentStream
├── Networking/                pinned URLSession, AgentClient (USB first, then Wi-Fi), device headers
├── Pairing/                   claim flow, Keychain-backed store, QR scanner
├── USB/                       loopback relay with nonce-authenticated pipes
├── Storage/                   Keychain
├── Resources/PanelShim.js     fetch('/agent/…') → native proxy; window.Android → native bridge
└── Resources/PanelIOS.css     iPhone-sized fixes to the panel (prompt card scrolling, type size), injected at load
PhoneBoxKit/                   testable rules: pairing links, proxy allowlist, failover, USB handshake, SSE, bridge input
www/                           the panel (vendored)
```

- **Panel files** are served from the app bundle under the private origin `phonebox://localhost/www/…` by a
  `WKURLSchemeHandler`, so ES modules and localStorage behave as on the web.
- **Agent requests**: the panel's `fetch('/agent/api/…')` goes through `PanelShim.js` to a native
  `WKScriptMessageHandlerWithReply`, which adds the Bearer token and pins the certificate. WebKit refuses
  `fetch()` to custom schemes, which is why the shim exists. Images use the scheme handler, limited to the same
  read-only endpoints Android allows.
- **The native bridge**: Android's `window.Android` is synchronous. The only synchronous path from a WKWebView
  page to native code is the `prompt()` panel, so each `window.Android` method sends `prompt("phonebox-bridge",
  call)` and `NativeBridge` answers with JSON. Answers go only to the main frame of the panel's own origin, and
  only with the per-launch key.
- **Live stream**: `AgentStream` holds `/api/stream` open (USB first, then Wi-Fi), parses server-sent events
  with `SSEParser` and calls `window.onAgentStream`. On Wi-Fi it reconnects every minute so a cable plugged in
  meanwhile is used. On a failure it backs off from 2 to 30 seconds. In the background it stops, and
  `window.onAppPause` tells the panel.

## Security

- The agent's certificate is self-signed, so its identity is the SHA-256 pin from the pairing link. There is no
  fallback to the system trust store, and no App Transport Security exception.
- The token and the pin exist only in native code. The WebView never sees either, and the Keychain item is
  `AfterFirstUnlockThisDeviceOnly`, so it is not migrated by backups.
- Pairing happens only after you confirm the computer name and check code, including for links opened from other
  apps.
- The proxy forwards only `/agent/*`, GET and POST, and rejects path traversal and encoded dots or slashes.
- A Custom HTML widget's web page loads in a sandboxed iframe: it may navigate only its own frame, and only to an
  https address. The panel's main frame never leaves `phonebox://localhost`.
- The bridge checks every argument before it reaches a system API: GitHub links are rebuilt from `owner/repo` and
  a number, vibration patterns are capped at 10 s, trackpad events come from a fixed list, and language tags are
  filtered.

## Limitations

- iOS suspends apps in the background. The panel is a foreground app: keep it in front, for example with Guided
  Access, and plugged in.
- The agent lists a USB connection as Wi-Fi, because USB reuses its Wi-Fi listener. The app's own computers sheet
  (overview › **Wi-Fi**) shows the real state.
- There is no App Store build. Use the unsigned IPA with a sideloading tool, or the signed pipeline with your own
  developer account.

## Credits and license

PhoneBox is by [Ersin Koç](https://github.com/ersinkoc) and contributors. The panel and the iOS shell this port
builds on come from [ersinkoc/phonebox](https://github.com/ersinkoc/phonebox). MIT licensed, see
[LICENSE](LICENSE). This port is not affiliated with or endorsed by the upstream project.
