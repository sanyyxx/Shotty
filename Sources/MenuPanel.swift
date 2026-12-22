import AppKit

/// Стеклянная панель, которая открывается по клику на значок в строке меню (вместо обычного меню).
final class MenuPanel {
    static let shared = MenuPanel()

    /// Выполнить действие (задаёт AppDelegate).
    var perform: ((Action) -> Void)?
    private var panel: KeyPanel?
    private var monitors: [Any] = []
    private let width: CGFloat = 340

    var isShown: Bool { panel?.isVisible == true }

    func toggle(from button: NSStatusBarButton) {
        if isShown { close() } else { show(from: button) }
    }

    func close() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        guard let p = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.14; p.animator().alphaValue = 0 },
                                             completionHandler: { p.orderOut(nil) })
    }

    private func show(from button: NSStatusBarButton) {
        guard let bw = button.window else { return }
        let content = build()
        let size = content.frame.size
        let glass = makeGlass(cornerRadius: 22, content: content)
        glass.frame = NSRect(origin: .zero, size: size)
        content.frame = glass.bounds
        content.autoresizingMask = [.width, .height]

        let b = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: b.midX, y: b.midY)) } ?? NSScreen.main!
        let vf = screen.visibleFrame
        let x = min(max(b.midX - size.width / 2, vf.minX + 8), vf.maxX - size.width - 8)
        let card = NSRect(x: x.rounded(), y: (b.minY - 6 - size.height).rounded(), width: size.width, height: size.height)
        // сверху поле только до строки меню, чтобы окно не перекрывало иконку
        let (host, final) = shadowed(glass, radius: 22, card: card, top: 6)
        host.onOutsideClick = { [weak self] in self?.close() }

        let p = KeyPanel(contentRect: final.offsetBy(dx: 0, dy: 6), styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.contentView = host
        p.alphaValue = 0
        p.onEscape = { [weak self] in self?.close() }
        p.makeKeyAndOrderFront(nil)
        panel = p
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.2
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
            p.animator().alphaValue = 1
            p.animator().setFrame(final, display: true)
        }

        // клик мимо панели — закрыть
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in self?.close() }) {
            monitors.append(m)
        }
    }

    /// Содержимое без окна — для проверки вёрстки.
    func previewContent() -> NSView { build() }

    private func run(_ a: Action) {
        close()
        // дать панели исчезнуть, чтобы она не попала в кадр
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in self?.perform?(a) }
    }

    // MARK: содержимое

    private static let tints: [Action: NSColor] = [
        .region: .systemBlue, .window: .systemIndigo, .fullscreen: .systemPurple, .scrolling: .systemTeal,
        .recordGif: .systemRed, .recordVideo: .systemPink, .ocr: .systemOrange, .editLast: .systemGreen,
        .pinLast: .systemYellow, .toggleHistory: .systemGray,
    ]

    private func hotkey(_ a: Action) -> String { Settings.shared.hotKey(for: a)?.displayString ?? "" }

    private func build() -> NSView {
        let pad: CGFloat = 12
        let inner = width - pad * 2
        let root = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        var y: CGFloat = 12

        // --- шапка
        let title = NSTextField(labelWithString: "Shotty")
        title.font = .systemFont(ofSize: 15, weight: .bold)
        title.frame = NSRect(x: pad + 6, y: y + 6, width: 150, height: 20)
        root.addSubview(title)
        let quit = glassIconButton("power", L("Выйти из Shotty"), size: 28, pointSize: 12, target: self, action: #selector(quitApp))
        let gear = glassIconButton("gearshape", L("Настройки"), size: 28, pointSize: 12, target: self, action: #selector(openSettings))
        let folder = glassIconButton("folder", L("Открыть папку истории"), size: 28, pointSize: 12, target: self, action: #selector(openFolder))
        for (i, b) in [quit, gear, folder].enumerated() {
            b.frame.origin = NSPoint(x: width - pad - 28 - CGFloat(i) * 34, y: y + 2)
            root.addSubview(b)
        }
        y += 40

        // --- плитки основных действий 3×2
        let main: [(Action, String)] = [(.region, L("Область")), (.window, L("Окно")), (.fullscreen, L("Весь экран")),
                                        (.scrolling, L("Длинный")), (.recordGif, "GIF"), (.recordVideo, L("Видео"))]
        let gap: CGFloat = 8
        let tw = ((inner - gap * 2) / 3).rounded(.down), th: CGFloat = 86
        for (i, (a, name)) in main.enumerated() {
            var label = name
            if a == .scrolling && ScrollSession.current != nil { label = L("Готово") }
            if (a == .recordGif || a == .recordVideo) && GifRecorder.current != nil { label = L("Стоп") }
            let t = TileView(frame: NSRect(x: pad + CGFloat(i % 3) * (tw + gap), y: y + CGFloat(i / 3) * (th + gap), width: tw, height: th),
                             symbol: a.symbol, title: label, hotkey: hotkey(a), tint: Self.tints[a] ?? .controlAccentColor)
            t.onClick = { [weak self] in self?.run(a) }
            root.addSubview(t)
        }
        y += th * 2 + gap + 10

        // --- остальные действия списком
        let short: [Action: String] = [.ocr: L("Распознать текст"), .editLast: L("Редактировать последний"),
                                       .pinLast: L("Закрепить последний"), .toggleHistory: L("История")]
        for a in [Action.ocr, .editLast, .pinLast, .toggleHistory] {
            let r = RowView(frame: NSRect(x: pad, y: y, width: inner, height: 32), symbol: a.symbol, title: short[a] ?? a.title,
                            trailing: hotkey(a), tint: Self.tints[a] ?? .controlAccentColor)
            r.onClick = { [weak self] in self?.run(a) }
            root.addSubview(r)
            y += 32
        }

        // --- последние снимки
        let recent = Array(HistoryStore.shared.items.prefix(4))
        if !recent.isEmpty {
            y += 6; root.addSubview(separator(y, pad)); y += 10
            let h = sectionTitle(L("Последние"), y, pad); root.addSubview(h); y += 22
            let tw2 = ((inner - gap * 3) / 4).rounded(.down), th2: CGFloat = 58
            for (i, u) in recent.enumerated() {
                let v = RecentView(frame: NSRect(x: pad + CGFloat(i) * (tw2 + gap), y: y, width: tw2, height: th2), url: u)
                v.onClick = { [weak self] in self?.close(); ViewerController.show(u) }
                root.addSubview(v)
            }
            y += th2 + 6
        }

        // --- переключатели
        y += 6; root.addSubview(separator(y, pad)); y += 8
        let s = Settings.shared
        let toggles: [(String, Bool, (Bool) -> Void)] = [
            (L("Сразу копировать в буфер"), s.copyToClipboard, { Settings.shared.copyToClipboard = $0 }),
            (L("Показывать историю после снимка"), s.showPanelOnCapture, { Settings.shared.showPanelOnCapture = $0 }),
            (L("Открывать редактор после снимка"), s.openEditorAfterCapture, { Settings.shared.openEditorAfterCapture = $0 }),
            (L("Сохранять копию в папку"), s.saveToFolder, { Settings.shared.saveToFolder = $0 }),
        ]
        for (t, on, set) in toggles {
            let r = ToggleRow(frame: NSRect(x: pad, y: y, width: inner, height: 30), title: t, on: on, set: set)
            root.addSubview(r)
            y += 30
        }
        y += 10

        root.frame.size.height = y
        return root
    }

    private func separator(_ y: CGFloat, _ pad: CGFloat) -> NSView {
        let v = NSView(frame: NSRect(x: pad + 6, y: y, width: width - pad * 2 - 12, height: 1))
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor
        return v
    }
    private func sectionTitle(_ s: String, _ y: CGFloat, _ pad: CGFloat) -> NSTextField {
        let t = NSTextField(labelWithString: s)
        t.font = .systemFont(ofSize: 11, weight: .semibold)
        t.textColor = .secondaryLabelColor
        t.frame = NSRect(x: pad + 6, y: y, width: 200, height: 16)
        return t
    }

    @objc private func quitApp() { NSApp.terminate(nil) }
    @objc private func openSettings() { close(); SettingsWindowController.shared.show() }
    @objc private func openFolder() { close(); NSWorkspace.shared.open(HistoryStore.shared.dir) }
}

/// Панель, которая может стать ключевой (для Esc), не активируя приложение.
final class KeyPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { onEscape?() } else { super.keyDown(with: event) } }
}

/// Кликабельная область с подсветкой при наведении.
class HoverControl: NSView {
    var onClick: (() -> Void)?
    var radius: CGFloat = 10
    var baseAlpha: CGFloat = 0
    private(set) var hovered = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        pressed = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func draw(_ dirtyRect: NSRect) {
        let a = pressed ? 0.2 : hovered ? 0.12 : baseAlpha
        guard a > 0 else { return }
        NSColor.labelColor.withAlphaComponent(a).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}

/// Цветной кружок со значком.
func iconBadge(_ symbol: String, tint: NSColor, size: CGFloat, pointSize: CGFloat) -> NSView {
    let v = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
    v.wantsLayer = true
    v.layer?.cornerRadius = size / 2
    v.layer?.backgroundColor = tint.cgColor
    let iv = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!
        .withSymbolConfiguration(.init(pointSize: pointSize, weight: .semibold))!)
    iv.contentTintColor = .white
    iv.frame = v.bounds
    iv.imageScaling = .scaleNone
    v.addSubview(iv)
    return v
}

final class TileView: HoverControl {
    init(frame: NSRect, symbol: String, title: String, hotkey: String, tint: NSColor) {
        super.init(frame: frame)
        radius = 14
        baseAlpha = 0.05
        let icon = iconBadge(symbol, tint: tint, size: 34, pointSize: 15)
        icon.frame.origin = NSPoint(x: (frame.width - 34) / 2, y: 12)
        addSubview(icon)
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 12, weight: .semibold)
        t.alignment = .center
        t.frame = NSRect(x: 2, y: 50, width: frame.width - 4, height: 16)
        addSubview(t)
        let k = NSTextField(labelWithString: hotkey)
        k.font = .systemFont(ofSize: 10, weight: .medium)
        k.textColor = .secondaryLabelColor
        k.alignment = .center
        k.frame = NSRect(x: 2, y: 66, width: frame.width - 4, height: 14)
        addSubview(k)
        toolTip = hotkey.isEmpty ? title : "\(title) · \(hotkey)"
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class RowView: HoverControl {
    init(frame: NSRect, symbol: String, title: String, trailing: String, tint: NSColor) {
        super.init(frame: frame)
        radius = 8
        let icon = iconBadge(symbol, tint: tint, size: 22, pointSize: 11)
        icon.frame.origin = NSPoint(x: 6, y: (frame.height - 22) / 2)
        addSubview(icon)
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 13)
        t.lineBreakMode = .byTruncatingTail
        t.frame = NSRect(x: 36, y: (frame.height - 17) / 2, width: frame.width - 36 - 70, height: 17)
        addSubview(t)
        let k = NSTextField(labelWithString: trailing)
        k.font = .systemFont(ofSize: 12)
        k.textColor = .secondaryLabelColor
        k.alignment = .right
        k.frame = NSRect(x: frame.width - 76, y: (frame.height - 16) / 2, width: 68, height: 16)
        addSubview(k)
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class RecentView: HoverControl {
    init(frame: NSRect, url: URL) {
        super.init(frame: frame)
        radius = 10
        baseAlpha = 0.05
        let info = ThumbCache.info(for: url)
        let iv = NSImageView(frame: bounds.insetBy(dx: 3, dy: 3))
        iv.image = info.thumb
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.wantsLayer = true
        iv.layer?.cornerRadius = 7
        iv.layer?.masksToBounds = true
        addSubview(iv)
        if let b = info.badge {
            let l = NSTextField(labelWithString: b)
            l.font = .systemFont(ofSize: 9, weight: .bold)
            l.textColor = .white
            l.wantsLayer = true
            l.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
            l.layer?.cornerRadius = 4
            l.sizeToFit()
            l.frame = NSRect(x: 6, y: frame.height - l.frame.height - 6, width: l.frame.width + 6, height: l.frame.height)
            addSubview(l)
        }
        toolTip = L("Открыть")
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class ToggleRow: NSView {
    private let set: (Bool) -> Void
    private let sw = NSSwitch()
    init(frame: NSRect, title: String, on: Bool, set: @escaping (Bool) -> Void) {
        self.set = set
        super.init(frame: frame)
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 13)
        t.frame = NSRect(x: 8, y: (frame.height - 17) / 2, width: frame.width - 70, height: 17)
        addSubview(t)
        sw.controlSize = .mini
        sw.state = on ? .on : .off
        sw.target = self
        sw.action = #selector(changed)
        sw.sizeToFit()
        sw.frame.origin = NSPoint(x: frame.width - sw.frame.width - 8, y: (frame.height - sw.frame.height) / 2)
        addSubview(sw)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func changed() { set(sw.state == .on) }
}
