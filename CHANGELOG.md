# Changelog

All notable changes to PhoneBox for iOS 27. The format follows [Keep a Changelog](https://keepachangelog.com/),
and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.6]

### Fixed
- The Clipboard widget (agent 0.10.14) now works: the panel is updated to upstream `dae76c9`, which brings the widget
  and the other panel changes since `f87e41c`.
- The AI agent prompt keeps its scrolling fix with upstream's new side-column layout (controls on the left or
  right): the button column stays in place while the card scrolls.

## [1.0.5]

### Fixed
- A Custom HTML widget given a web page by address now shows it (a Home Assistant dashboard, a homelab status
  page such as Tower Control's `/phonebox/` tile). The app used to cancel every navigation outside the panel,
  the widget's iframe included. Only https pages load (no App Transport Security exception), only in that
  frame (`FramePolicy`, with tests).

## [1.0.4]

### Changed
- The AI agent prompt's text is about 20 % smaller again (title 14 px, answers 11.5 px, question 10 px), including
  the project and path line.

## [1.0.3]

### Fixed
- The AI agent prompt (Claude Code questions and permission requests) scrolls as a whole, so a long question and
  every answer can be reached on an iPhone in landscape; Allow / Deny stay pinned while a long command scrolls.
- Smaller text and buttons in that prompt, and no iOS text enlargement in landscape (`PanelIOS.css`, injected
  by the app; the vendored panel stays unchanged).

## [1.0.2]

### Changed
- The panel is truly full screen: no app bar, status bar or home indicator. The paired computers sheet opens
  from the panel's overview (long-press a page, then **Wi-Fi**), or with the VoiceOver action "Paired computers".

## [1.0.1]

### Fixed
- Wi-Fi connection after pairing: a computer with a VPN or tunnel address (WireGuard, NordLynx) listed before
  its Wi-Fi address made every request wait out the dead address, longer than the panel waits, so the panel
  stayed offline and commands were lost. The app now remembers the address that answered and searches all of
  them at once when it has none.

## [1.0.0]

First release of the iOS 27 port of [PhoneBox](https://github.com/ersinkoc/phonebox), built on its experimental
iOS companion and its web panel (upstream commit `f87e41c`).

### Added
- Native `window.Android` bridge: battery report, screen brightness, flashlight, haptics and vibration patterns,
  dictation (Speech framework), trackpad, forced orientation, keep-awake standby, 12/24-hour clock, computer
  list and switching, connection settings and GitHub pull request links.
- Live event stream (`/api/stream`) with polling fallback, Wi-Fi rotation to prefer USB, and pause/resume
  notices to the panel.
- `phonebox://pair` links open the app's pairing confirmation from the Camera app, Safari or Messages.
- App icon.
- GitHub Actions pipeline: PhoneBoxKit tests on Linux, unsigned IPA on the `xcode-27` runner, an optional signed
  IPA from repository secrets, and GitHub releases for `v*` tags.
- `scripts/build-ipa.sh`, `scripts/sync-panel.sh` and `tools/make-icon.py`.
- SideStore / AltStore source (`source.json`) published with every release.

### Changed
- iOS 27 minimum, built with Xcode 27. The iOS 15 compatibility layer is removed in favour of `NavigationStack`,
  `LabeledContent` and presentation detents.
- The panel is a folder resource in the app bundle instead of a copy script.
