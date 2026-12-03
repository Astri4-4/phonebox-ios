# Contributing

Thanks for helping. This repository is the iOS app only. Report panel, widget and desktop agent issues to
[upstream PhoneBox](https://github.com/ersinkoc/phonebox/issues), and fix them there: `www/` is vendored from
upstream and is never edited here, only refreshed with `scripts/sync-panel.sh`.

## Workflow

1. Branch from `main` (`feature/…`, `fix/…`).
2. Keep logic that can be tested without UIKit in `PhoneBoxKit`, with tests: `swift test --package-path PhoneBoxKit`.
3. Build on a Mac with Xcode 27: `scripts/build-ipa.sh`, or run it from Xcode on a device.
4. Add a line under **Unreleased** in `CHANGELOG.md`.
5. Open a pull request. CI must pass: the tests and the IPA build on the `xcode-27` runner.

## Rules

- The token and the certificate pin stay in native code. Never hand either to the WebView, and never log them.
- Check every value that crosses the bridge or the proxy before it reaches a system API (`BridgeRules`,
  `PanelProxyPolicy`).
- A bridge method goes in `NativeBridge.methods` only if it really works on iOS. Otherwise leave it out, so the
  panel shows the feature as unavailable.
- Commit messages: imperative mood, short subject (`Add …`, `Fix …`), with the reason in the body when it isn't
  obvious.
