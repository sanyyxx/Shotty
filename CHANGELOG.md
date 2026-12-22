# Changelog

All notable changes to this project are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project follows [Semantic Versioning](https://semver.org/).

## [1.1.4] — 2026-12-22

### Fixed
- Settings no longer pops up after you close the editor, the viewer or a pinned screenshot.

### Changed
- Settings opens at launch only on the first run, when the Screen Recording permission is missing, or when the menu bar icon is hidden. Launching Shotty again still opens it.

## [1.1.3] — 2026-12-22

### Fixed
- No more black rectangular frame around the menu bar panel, notifications, pinned screenshots and the recording and scrolling controls.

## [1.1.2] — 2026-12-18

### Fixed
- Buttons in the viewer and editor toolbars and in other glass panels are vertically centered again instead of sitting at the bottom of the capsule.
- The screenshot count in the history header is centered in its badge.

## [1.1.1] — 2026-12-18

### Changed
- New bundle identifier: `io.github.sanyyxx.Shotty`. Settings and shortcuts move over automatically; macOS asks for the Screen Recording permission once more.

## [1.1.0] — 2026-12-18

### Added
- English interface, now the default.
- Language picker in Settings → General (English / Русский).

### Changed
- Permission prompts in English.

## [1.0.0] — 2026-12-18

First public release.

### Added
- Area, window and full-screen screenshots straight to the clipboard, with an optional copy to a folder.
- Floating history card: collapsed by default, expands on hover, drag shots out as files.
- Scrolling screenshots with automatic stitching and sticky header/footer detection.
- Annotation editor: arrow, rectangle, highlighter, blur, pen, text, numbered steps.
- Viewer with Live Text: select and copy text, links and QR codes right on the image.
- Screen recording to GIF and to MP4 (system audio and microphone).
- Text recognition from a screen area.
- Pin a screenshot above all windows.
- Configurable global shortcuts; optional takeover of ⌘⇧3 / ⌘⇧4 / ⌘⇧5.
- Liquid Glass interface on macOS 26: menu bar panel, settings, history, viewer, editor, recording controls, toasts.

[1.1.4]: https://github.com/sanyyxx/Shotty/releases/tag/v1.1.4
[1.1.3]: https://github.com/sanyyxx/Shotty/releases/tag/v1.1.3
[1.1.2]: https://github.com/sanyyxx/Shotty/releases/tag/v1.1.2
[1.1.1]: https://github.com/sanyyxx/Shotty/releases/tag/v1.1.1
[1.1.0]: https://github.com/sanyyxx/Shotty/releases/tag/v1.1.0
[1.0.0]: https://github.com/sanyyxx/Shotty/releases/tag/v1.0.0
