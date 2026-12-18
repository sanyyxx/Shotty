<div align="center">

<img src="docs/icon.png" width="128" alt="Shotty icon">

# Shotty

**A free, open-source screenshot & screen-recording app for macOS — built for Liquid Glass.**

Screenshots straight to the clipboard, a floating history you can drag from, scrolling captures, an annotation editor, Live Text, GIF and MP4 recording.

[![Download](https://img.shields.io/github/v/release/sanyyxx/Shotty?label=Download&color=2f6bff)](https://github.com/sanyyxx/Shotty/releases/latest)
![macOS](https://img.shields.io/badge/macOS-15%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-native-F05138?logo=swift&logoColor=white)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

[Website](https://sanyyxx.github.io/Shotty/) · [Русская версия](README.ru.md)

<img src="docs/screenshots/hero.jpg" alt="Shotty on the macOS desktop: menu bar menu and the floating history">

</div>

## Why Shotty

The built-in macOS screenshot tool saves files to the desktop and forgets them. Paid apps fix that with a subscription or a license. Shotty fixes it for free: captures go to the clipboard, recent shots stay one hover away, and scrolling screenshots, blur, OCR, GIF and MP4 are built in. No account, no ads, no network code. [Compare with the built-in tool →](https://sanyyxx.github.io/Shotty/compare.html)

## Features

- **Clipboard first** — every capture lands in the clipboard, ready to paste. Saving a copy to a folder is optional.
- **Floating history** — a compact glass card in the corner of the screen. Hover to expand, drag any shot into Telegram, Slack, Finder or anywhere else, the way you'd drag a file.
- **Scrolling screenshots** — select an area, scroll, and Shotty stitches a single long image. Sticky headers and footers are detected automatically.
- **Annotation editor** — arrows, rectangles, highlighter, blur / pixelate, pen, text and numbered steps. Undo/redo, three widths, eight colors.
- **Viewer with Live Text** — click a shot to open it, select text right on the image, copy all recognized text in one click. Links and QR codes work too.
- **Screen recording to GIF** — select an area, record, get a GIF that pastes with animation in messengers.
- **Screen recording to MP4** — up to 60 fps, with system audio and/or microphone.
- **Text recognition (OCR)** — select an area of the screen, the text goes to the clipboard (Russian, English, Ukrainian).
- **Pin to screen** — keep a screenshot floating above all windows. Scroll to zoom, ⌥ + scroll to change opacity.
- **Your shortcuts** — use the standard ⌘⇧3 / ⌘⇧4 / ⌘⇧5 (Shotty can take them over from macOS for you) or set your own.
- **Native & light** — pure Swift + AppKit, no Electron, no dependencies, universal binary (Apple Silicon + Intel), a download of about 1 MB.
- **Private** — no network code at all. Your screenshots never leave your Mac.
- **English and Russian** — switch the language in Settings → General.

## In action

<p align="center"><img src="docs/screenshots/demo.gif" width="760" alt="Capture an area, the shot appears in the history card, hover to expand it, drag the shot out"></p>

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/editor.jpg" alt="Annotation editor"><p align="center">Annotation editor</p></td>
    <td width="50%"><img src="docs/screenshots/viewer.jpg" alt="Viewer with Live Text"><p align="center">Viewer with Live Text</p></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/settings.jpg" alt="Settings"><p align="center">Settings</p></td>
    <td><img src="docs/screenshots/history.jpg" alt="Floating history"><p align="center">Floating history</p></td>
  </tr>
</table>

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask sanyyxx/tap/shotty
```

Or manually:

1. Download **Shotty-x.y.z.dmg** from the [latest release](https://github.com/sanyyxx/Shotty/releases/latest).
2. Drag **Shotty** to **Applications**.
3. The app is not notarized yet, so macOS will block the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.

   Or from Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Shotty.app
   ```
4. Allow **Screen & System Audio Recording** for Shotty when asked (System Settings → Privacy & Security), then relaunch it.

Shotty lives in the menu bar. Launch it again from Applications or Spotlight to open Settings.

## Shortcuts

| Action | Default |
| --- | --- |
| Capture area | ⌘⇧4 (or ⌃⇧1) |
| Capture window | ⌃⇧2 |
| Capture full screen | ⌘⇧3 (or ⌃⇧3) |
| Scrolling screenshot | ⌘⇧5 (or ⌃⇧4) |
| Record GIF | ⌃⇧7 |
| Record MP4 | ⌃⇧8 |
| Recognize text | ⌃⇧5 |
| Edit last shot | ⌃⇧E |
| Pin last shot | ⌃⇧6 |
| Show / hide history | ⌃⇧H |

On first launch Shotty offers to take over ⌘⇧3 / ⌘⇧4 / ⌘⇧5 from the system screenshot tool. You can switch back at any time in **Settings → Shortcuts**, and every shortcut can be changed there.

## Requirements

- macOS 15 Sequoia or later
- Liquid Glass look on macOS 26 Tahoe; on macOS 15 Shotty falls back to the classic blur materials

## Build from source

No Xcode project needed — just the Command Line Tools with the macOS 26 SDK (Xcode 26).

```bash
git clone https://github.com/sanyyxx/Shotty.git
cd Shotty
./build.sh                 # → build/Shotty.app
open build/Shotty.app
```

`build.sh` signs the app with your *Apple Development* or *Developer ID* certificate if you have one, otherwise ad-hoc. With an ad-hoc signature macOS asks for the screen recording permission again after every rebuild.

Other scripts:

```bash
scripts/make-dmg.sh        # release build → build/Shotty-<version>.dmg + .zip
scripts/make-screenshots.sh # redraw README screenshots and demo GIF (needs ffmpeg)
scripts/make-icon.sh       # redraw the app icon from Icon/IconGenerator.swift
```

### Project layout

```
Sources/
  main.swift            app delegate, menu bar item, actions
  Settings.swift        preferences, actions, default shortcuts
  HotKeys.swift         global shortcuts (Carbon)
  Capture.swift         screenshots, clipboard, history storage
  HistoryPanel.swift    floating history card + glass helpers
  ScrollCapture.swift   area selection, scrolling capture & stitching
  Editor.swift          annotation editor
  Viewer.swift          viewer with Live Text
  GifRecorder.swift     GIF / MP4 recording (ScreenCaptureKit)
  MenuPanel.swift       glass menu bar panel
  SettingsWindow.swift  settings window
  Extras.swift          toasts, pinned shots, OCR
  MenuBarIcon.swift     menu bar glyph
Icon/                   app icon and its generator
scripts/                release helpers
```

## Roadmap

- [x] English and Russian interface
- [ ] Notarized builds
- [ ] Homebrew cask
- [ ] Auto-update

Ideas and bug reports are welcome in [Issues](https://github.com/sanyyxx/Shotty/issues).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 sanyyxx
