import AppKit
import Vision

// MARK: - Всплывашка-уведомление

enum Toast {
    private static var window: NSPanel?
    private static var work: DispatchWorkItem?

    private enum Kind { case success, error, progress, info }

    /// Значок подбирается по тексту: ✓ — успех, «Не удалось…» — ошибка, «…» в конце — процесс.
    private static func classify(_ raw: String) -> (Kind, String) {
        var t = raw.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("✓") { t = String(t.dropFirst()).trimmingCharacters(in: .whitespaces); return (.success, t) }
        let low = t.lowercased()
        let errors = ["не удалось", "не записалось", "не пропускает", "занято", "не найден",
                      "couldn't", "wasn't", "blocks", "taken by", "no text found"]
        if errors.contains(where: { low.contains($0) }) {
            return (.error, t)
        }
        if t.hasSuffix("…") { return (.progress, t) }
        let ok = ["скопирован", "сохранено", "сохранён", "теперь у shotty", "возвращены", "выдано",
                  "copied", "saved", "ready", "now belong", "restored", "granted"]
        if ok.contains(where: { low.contains($0) }) { return (.success, t) }
        return (.info, t)
    }

    static func show(_ text: String, seconds: Double = 1.8) {
        let old = window
        old?.orderOut(nil)
        let (kind, msg) = classify(text)

        let label = NSTextField(wrappingLabelWithString: msg)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .labelColor
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byWordWrapping
        label.cell?.truncatesLastVisibleLine = true
        label.preferredMaxLayoutWidth = 360
        label.isSelectable = false
        // размер текста считаем сами: до 360 pt в ширину, дальше перенос на вторую строку
        let textSize = (msg as NSString).boundingRect(with: NSSize(width: 360, height: 100),
                                                      options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                      attributes: [.font: label.font!]).size
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: ceil(textSize.width) + 4).isActive = true
        label.heightAnchor.constraint(equalToConstant: ceil(textSize.height)).isActive = true

        let iconView: NSView
        switch kind {
        case .progress:
            let sp = NSProgressIndicator()
            sp.style = .spinning; sp.controlSize = .small; sp.startAnimation(nil)
            iconView = sp
        default:
            let (sym, color): (String, NSColor) = kind == .success ? ("checkmark.circle.fill", .systemGreen)
                : kind == .error ? ("exclamationmark.triangle.fill", .systemOrange) : ("info.circle.fill", .controlAccentColor)
            let iv = NSImageView(image: NSImage(systemSymbolName: sym, accessibilityDescription: nil)!
                .withSymbolConfiguration(.init(pointSize: 16, weight: .semibold))!)
            iv.contentTintColor = color
            iconView = iv
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 20).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 20).isActive = true

        let stack = NSStackView(views: [iconView, label])
        stack.spacing = 9
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 11, left: 14, bottom: 11, right: 18)
        let fit = stack.fittingSize
        let w = fit.width, h = max(ceil(textSize.height) + 22, 42)
        stack.frame = NSRect(x: 0, y: 0, width: w, height: h)
        stack.autoresizingMask = [.width, .height]
        let glass = makeGlass(cornerRadius: min(h / 2, 21), content: stack)
        glass.frame = stack.frame

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let vf = screen.visibleFrame
        let (host, final) = shadowed(glass, radius: min(h / 2, 21),
                                     card: NSRect(x: (vf.midX - w / 2).rounded(), y: vf.minY + 80, width: w, height: h))
        let p = NonActivatingPanel(contentRect: final.offsetBy(dx: 0, dy: -14),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        // если тост сменил другой — без анимации появления, чтобы не мигало
        p.alphaValue = old == nil ? 0 : 1
        if old != nil { p.setFrame(final, display: false) }
        p.orderFrontRegardless()
        window = p
        if old == nil {
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.32
                c.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                p.animator().alphaValue = 1
                p.animator().setFrame(final, display: true)
            }
        }

        work?.cancel()
        let item = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup({ c in
                c.duration = 0.22
                c.timingFunction = CAMediaTimingFunction(name: .easeIn)
                p.animator().alphaValue = 0
                p.animator().setFrame(final.offsetBy(dx: 0, dy: -8), display: true)
            }, completionHandler: {
                p.orderOut(nil)
                if window === p { window = nil }
            })
        }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }
}

// MARK: - Закреплённый скриншот поверх всех окон

final class PinWindow: NSPanel, NSWindowDelegate {
    private static var all: [PinWindow] = []
    private let url: URL
    private let aspect: CGFloat
    /// Отступ стеклянной рамки вокруг снимка.
    static let pad: CGFloat = 6

    static func pin(_ url: URL) {
        guard let img = NSImage(contentsOf: url) else { return }
        let w = PinWindow(url: url, image: img)
        all.append(w)
        SettingsWindowController.shared.dismiss()
        w.makeKeyAndOrderFront(nil)
        w.attachShadow()
        NSApp.activate(ignoringOtherApps: true)
    }

    init(url: URL, image: NSImage) {
        self.url = url
        let screen = NSScreen.main!.visibleFrame
        var size = image.size
        let k = min(1, screen.width * 0.6 / size.width, screen.height * 0.6 / size.height)
        size = NSSize(width: size.width * k, height: size.height * k)
        aspect = size.width / max(size.height, 1)
        size.width += Self.pad * 2; size.height += Self.pad * 2
        let mouse = NSEvent.mouseLocation
        super.init(contentRect: NSRect(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2, width: size.width, height: size.height),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        level = .floating
        isMovableByWindowBackground = true
        hasShadow = false // тень — отдельным окном под снимком, см. attachShadow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        delegate = self
        minSize = NSSize(width: 100, height: 60)

        // стеклянная рамка, внутри снимок со скруглёнными углами, сверху — кнопки при наведении
        let container = PinContainer(frame: NSRect(origin: .zero, size: size))
        let v = PinImageView(frame: container.bounds.insetBy(dx: Self.pad, dy: Self.pad))
        v.image = image
        v.imageScaling = .scaleProportionallyUpOrDown
        v.autoresizingMask = [.width, .height]
        v.wantsLayer = true
        v.layer?.cornerRadius = 12
        v.layer?.cornerCurve = .continuous
        v.layer?.masksToBounds = true
        v.owner = self
        container.addSubview(v)

        func btn(_ sym: String, _ tip: String, _ sel: Selector) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: sym, accessibilityDescription: tip)!
                .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))!, target: self, action: sel)
            b.isBordered = false; b.imagePosition = .imageOnly; b.contentTintColor = .labelColor; b.toolTip = tip
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 28).isActive = true
            b.heightAnchor.constraint(equalToConstant: 28).isActive = true
            return b
        }
        let stack = NSStackView(views: [
            btn("doc.on.doc", L("Копировать (⌘C)"), #selector(copyAction)),
            btn("pencil", L("Редактировать"), #selector(editAction)),
            btn("eye", L("Открыть"), #selector(openAction)),
            btn("xmark", L("Закрыть (Esc)"), #selector(closeAction)),
        ])
        stack.spacing = 0
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        let bsz = NSSize(width: stack.fittingSize.width, height: 34)
        stack.frame = NSRect(origin: .zero, size: bsz)
        stack.autoresizingMask = [.width, .height]
        let bar = makeGlass(cornerRadius: 17, content: stack)
        bar.frame = NSRect(x: size.width - bsz.width - 14, y: size.height - bsz.height - 14, width: bsz.width, height: bsz.height)
        bar.autoresizingMask = [.minXMargin, .minYMargin]
        bar.alphaValue = 0
        container.addSubview(bar)
        container.bar = bar

        let glass = makeGlass(cornerRadius: 12 + Self.pad, content: container)
        container.frame = NSRect(origin: .zero, size: size)
        container.autoresizingMask = [.width, .height]
        // у стекла своя мягкая тень; без полей окно режет её прямоугольником и за скруглением видны серые углы
        let host = NSView(frame: container.frame)
        host.wantsLayer = true
        host.layer?.cornerRadius = 12 + Self.pad
        host.layer?.masksToBounds = true
        glass.frame = host.bounds
        glass.autoresizingMask = [.width, .height]
        host.addSubview(glass)
        contentView = host
        v.toolTip = L("Тащи — двигать · Колёсико — размер · ⌥+колёсико — прозрачность · Двойной клик / Esc — закрыть")
    }

    /// Своё окно под тень: поля в самом окне снимка мешали бы тянуть его за края.
    private var shadowWindow: NSWindow?
    private var shadowFrame: NSRect { frame.insetBy(dx: -GlassShadowView.margin, dy: -GlassShadowView.margin) }

    private func attachShadow() {
        let m = GlassShadowView.margin
        let s = NonActivatingPanel(contentRect: shadowFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        s.level = level
        s.backgroundColor = .clear
        s.isOpaque = false
        s.hasShadow = false
        s.ignoresMouseEvents = true
        s.hidesOnDeactivate = false
        s.isReleasedWhenClosed = false
        s.collectionBehavior = collectionBehavior
        s.contentView = GlassShadowView(frame: NSRect(origin: .zero, size: shadowFrame.size), radius: 12 + Self.pad,
                                        insets: NSEdgeInsets(top: m, left: m, bottom: m, right: m))
        addChildWindow(s, ordered: .below)
        shadowWindow = s
    }

    func windowDidResize(_ notification: Notification) { shadowWindow?.setFrame(shadowFrame, display: true) }

    override var alphaValue: CGFloat { didSet { shadowWindow?.alphaValue = alphaValue } }

    /// При растягивании за край держим пропорции снимка (рамка — сверху).
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let p = Self.pad * 2
        return NSSize(width: frameSize.width, height: ((frameSize.width - p) / aspect + p).rounded())
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { closePin() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { closePin() }
        else if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "c" { Clipboard.copyImage(at: url); Toast.show(L("Скопировано")) }
        else { super.keyDown(with: event) }
    }

    func closePin() {
        if let s = shadowWindow { removeChildWindow(s); s.orderOut(nil); shadowWindow = nil }
        orderOut(nil)
        PinWindow.all.removeAll { $0 === self }
    }

    fileprivate func zoom(by delta: CGFloat) {
        var f = frame
        let p = Self.pad * 2
        let imgW = max(80, (f.width - p) * (1 + delta))
        let newW = imgW + p
        let newH = imgW / aspect + p
        f.origin.x -= (newW - f.width) / 2
        f.origin.y -= (newH - f.height) / 2
        f.size = NSSize(width: newW, height: newH)
        setFrame(f, display: true)
    }

    fileprivate func menu() -> NSMenu {
        let m = NSMenu()
        let c = NSMenuItem(title: L("Копировать"), action: #selector(copyAction), keyEquivalent: ""); c.target = self
        let o = NSMenuItem(title: L("Открыть"), action: #selector(openAction), keyEquivalent: ""); o.target = self
        let e = NSMenuItem(title: L("Редактировать"), action: #selector(editAction), keyEquivalent: ""); e.target = self
        let x = NSMenuItem(title: L("Закрыть"), action: #selector(closeAction), keyEquivalent: ""); x.target = self
        [c, o, e, .separator(), x].forEach(m.addItem)
        return m
    }
    @objc private func copyAction() { Clipboard.copyImage(at: url); Toast.show(L("✓ Скопировано")) }
    @objc private func openAction() { ViewerController.show(url) }
    @objc private func editAction() { EditorController.open(url) }
    @objc private func closeAction() { closePin() }
}

/// Подложка закреплённого окна: показывает кнопки, пока мышь над окном.
final class PinContainer: NSView {
    var bar: NSView?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { setBar(true) }
    override func mouseExited(with event: NSEvent) { setBar(false) }
    private func setBar(_ on: Bool) {
        guard let bar else { return }
        // на совсем маленьком окне кнопки не помещаются — не показываем
        let fits = bounds.width >= bar.frame.width + 40 && bounds.height >= bar.frame.height + 40
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; bar.animator().alphaValue = on && fits ? 1 : 0 }
    }
}

final class PinImageView: NSImageView {
    weak var owner: PinWindow?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { owner?.closePin(); return }
        window?.performDrag(with: event)
    }
    override func scrollWheel(with event: NSEvent) {
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 300 : event.scrollingDeltaY / 30
        if event.modifierFlags.contains(.option) {
            window?.alphaValue = min(1, max(0.2, (window?.alphaValue ?? 1) + dy))
        } else {
            owner?.zoom(by: dy)
        }
    }
    override func menu(for event: NSEvent) -> NSMenu? { owner?.menu() }
}

// MARK: - Распознавание текста (OCR) через Vision

enum OCR {
    static func captureAndRecognize() {
        Capturer.captureTemp { url in
            guard let url else { return }
            recognize(url: url, deleteAfter: true)
        }
    }

    static func recognize(url: URL, deleteAfter: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            defer { if deleteAfter { try? FileManager.default.removeItem(at: url) } }
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            req.recognitionLanguages = ["ru-RU", "en-US", "uk-UA"]
            req.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(cgImage: cg).perform([req])
            let obs = (req.results ?? [])
            // Сортируем сверху вниз, слева направо и склеиваем строки.
            let lines = obs.sorted { a, b in
                abs(a.boundingBox.midY - b.boundingBox.midY) > 0.01 ? a.boundingBox.midY > b.boundingBox.midY
                                                                     : a.boundingBox.minX < b.boundingBox.minX
            }.compactMap { $0.topCandidates(1).first?.string }
            let text = lines.joined(separator: "\n")
            DispatchQueue.main.async {
                if text.isEmpty { Toast.show(L("Текст не найден")); return }
                Clipboard.copyText(text)
                let preview = text.replacingOccurrences(of: "\n", with: " ")
                Toast.show(L("Текст скопирован: ") + (preview.count > 60 ? String(preview.prefix(60)) + "…" : preview), seconds: 2.5)
            }
        }
    }
}
