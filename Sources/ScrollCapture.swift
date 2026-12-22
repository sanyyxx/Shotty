import AppKit

// MARK: - Выделение области (своё, потому что потом надо снимать эту область много раз)

final class SelectionWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

final class SelectionView: NSView {
    var onDone: ((NSRect?) -> Void)?
    private var start: NSPoint?
    private var current: NSPoint?
    var tint: NSColor = .controlAccentColor
    var hint = "" { didSet { buildHint() } }
    private var hintView: NSView?
    private let sizeLabel = NSTextField(labelWithString: "")
    private var sizeView: NSView!

    override init(frame: NSRect) {
        super.init(frame: frame)
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        sizeLabel.textColor = .labelColor
        sizeLabel.alignment = .center
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 28))
        sizeLabel.frame = NSRect(x: 0, y: 6, width: 100, height: 16)
        sizeLabel.autoresizingMask = [.width]
        holder.addSubview(sizeLabel)
        sizeView = makeGlass(cornerRadius: 14, content: holder)
        sizeView.frame = holder.frame
        holder.autoresizingMask = [.width, .height]
        sizeView.isHidden = true
        sizeView.alphaValue = 0
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    /// Подсказка — стеклянная капсула сверху по центру: текст + клавиша Esc.
    private func buildHint() {
        hintView?.removeFromSuperview(); hintView = nil
        guard !hint.isEmpty else { return }
        let icon = NSImageView(image: NSImage(systemSymbolName: "rectangle.dashed", accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold))!)
        icon.contentTintColor = tint
        let text = NSTextField(labelWithString: hint)
        text.font = .systemFont(ofSize: 14, weight: .semibold)
        text.textColor = .labelColor
        let esc = NSTextField(labelWithString: "esc")
        esc.font = .systemFont(ofSize: 11, weight: .semibold)
        esc.textColor = .secondaryLabelColor
        esc.alignment = .center
        esc.wantsLayer = true
        esc.layer?.cornerRadius = 5
        esc.layer?.borderWidth = 1
        esc.layer?.borderColor = NSColor.secondaryLabelColor.withAlphaComponent(0.5).cgColor
        esc.translatesAutoresizingMaskIntoConstraints = false
        esc.widthAnchor.constraint(equalToConstant: 34).isActive = true
        let cancel = NSTextField(labelWithString: L("отмена"))
        cancel.font = .systemFont(ofSize: 12, weight: .medium)
        cancel.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [icon, text, esc, cancel])
        stack.spacing = 10
        stack.setCustomSpacing(18, after: text)
        stack.setCustomSpacing(6, after: esc)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 18)
        let sz = NSSize(width: stack.fittingSize.width, height: 44)
        stack.frame = NSRect(origin: .zero, size: sz)
        stack.autoresizingMask = [.width, .height]
        let g = makeGlass(cornerRadius: 22, content: stack)
        g.frame = NSRect(x: ((bounds.width - sz.width) / 2).rounded(), y: bounds.height - sz.height - 90, width: sz.width, height: sz.height)
        g.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        addSubview(g)
        hintView = g
    }

    private var selRect: NSRect? {
        guard let s = start, let c = current else { return nil }
        return NSRect(x: min(s.x, c.x), y: min(s.y, c.y), width: abs(s.x - c.x), height: abs(s.y - c.y)).integral
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.32).setFill()
        bounds.fill()
        guard let r = selRect, r.width > 0, r.height > 0 else { return }
        NSColor.clear.setFill()
        r.fill(using: .copy)
        // контур: тёмная подложка + белая линия
        let o = NSBezierPath(rect: r.insetBy(dx: -1, dy: -1))
        NSColor.black.withAlphaComponent(0.35).setStroke(); o.lineWidth = 3; o.stroke()
        NSColor.white.setStroke(); o.lineWidth = 1.5; o.stroke()
        // уголки цвета режима (снаружи области, в кадр не попадают)
        let c = r.insetBy(dx: -4, dy: -4)
        let L = min(22, c.width / 3, c.height / 3)
        let p = NSBezierPath()
        for (x, y, dx, dy) in [(c.minX, c.maxY, 1.0, -1.0), (c.maxX, c.maxY, -1.0, -1.0), (c.minX, c.minY, 1.0, 1.0), (c.maxX, c.minY, -1.0, 1.0)] {
            p.move(to: NSPoint(x: x, y: y + CGFloat(dy) * L)); p.line(to: NSPoint(x: x, y: y)); p.line(to: NSPoint(x: x + CGFloat(dx) * L, y: y))
        }
        p.lineWidth = 4; p.lineCapStyle = .round; p.lineJoinStyle = .round
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.35); sh.shadowBlurRadius = 4; sh.set()
        tint.setStroke(); p.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Выделение без мыши — для рендера картинок в документацию (scripts/docs).
    func previewSelect(from a: NSPoint, to b: NSPoint) {
        start = a; current = b; updateSizeBadge(); needsDisplay = true
    }

    private func updateSizeBadge() {
        guard let r = selRect, r.width > 0 else { sizeView.isHidden = true; sizeView.alphaValue = 0; sizeView.removeFromSuperview(); return }
        if sizeView.superview == nil { addSubview(sizeView) }
        sizeView.alphaValue = 1
        let scale = window?.backingScaleFactor ?? 2
        sizeLabel.stringValue = "\(Int(r.width * scale)) × \(Int(r.height * scale))"
        let w = max(sizeLabel.fittingSize.width + 24, 80)
        var y = r.minY - 28 - 12
        if y < 8 { y = r.minY + 10 }
        sizeView.frame = NSRect(x: (r.midX - w / 2).rounded(), y: y.rounded(), width: w, height: 28)
        sizeView.isHidden = false
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil); current = start
        if let h = hintView { NSAnimationContext.runAnimationGroup { $0.duration = 0.15; h.animator().alphaValue = 0 } }
        updateSizeBadge(); needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) { current = convert(event.locationInWindow, from: nil); updateSizeBadge(); needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        guard let r = selRect, r.width >= 20, r.height >= 20, let w = window else {
            start = nil; current = nil; updateSizeBadge(); needsDisplay = true
            if let h = hintView { NSAnimationContext.runAnimationGroup { $0.duration = 0.15; h.animator().alphaValue = 1 } }
            return
        }
        onDone?(NSRect(x: r.minX + w.frame.minX, y: r.minY + w.frame.minY, width: r.width, height: r.height))
    }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { onDone?(nil) } }
    override func cancelOperation(_ sender: Any?) { onDone?(nil) }
}

enum RegionSelector {
    private static var windows: [SelectionWindow] = []

    static func select(hint: String, tint: NSColor = .controlAccentColor, _ completion: @escaping (NSRect?) -> Void) {
        guard windows.isEmpty else { return }
        let mouse = NSEvent.mouseLocation
        var done = false
        let finish: (NSRect?) -> Void = { r in
            guard !done else { return }
            done = true
            windows.forEach { $0.orderOut(nil) }
            windows = []
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { completion(r) } // дать оверлею исчезнуть
        }
        SettingsWindowController.shared.dismiss()
        for screen in NSScreen.screens {
            let w = SelectionWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.backgroundColor = .clear
            w.isOpaque = false
            w.hasShadow = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let v = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            v.tint = tint
            v.hint = NSMouseInRect(mouse, screen.frame, false) ? hint : ""
            v.onDone = finish
            w.contentView = v
            w.setFrame(screen.frame, display: true)
            windows.append(w)
            w.orderFrontRegardless()
            if NSMouseInRect(mouse, screen.frame, false) { w.makeKeyAndOrderFront(nil); w.makeFirstResponder(v) }
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Склейка кадров

final class Stitcher {
    enum Result { case first, same, appended(Int), noMatch, full }

    private(set) var width = 0
    private(set) var frameH = 0
    private var bpr: Int { width * 4 }
    private var buffer: [UInt8] = []
    private var rows = 0
    private var prev: [UInt8] = []
    private var prevHash: [UInt64] = []
    private var top = 0, bottom = 0, fixedKnown = false
    let maxHeight = 40_000

    var totalHeight: Int { rows + (fixedKnown ? bottom : 0) }

    func add(_ img: CGImage) -> Result {
        if width == 0 { width = img.width; frameH = img.height }
        guard let px = render(img) else { return .noMatch }
        let h = rowHashes(px)
        if prev.isEmpty {
            buffer = px; rows = frameH; prev = px; prevHash = h
            return .first
        }
        if h == prevHash { return .same }
        if rows >= maxHeight { return .full }

        var t = top, b = bottom
        if !fixedKnown {
            // Неподвижные шапка/подвал (липкие заголовки, тулбары) — строки, совпавшие на тех же местах.
            t = 0; while t < frameH / 4 && h[t] == prevHash[t] { t += 1 }
            b = 0; while b < frameH / 4 && h[frameH - 1 - b] == prevHash[frameH - 1 - b] { b += 1 }
        }
        guard let s = bestShift(prev: prevHash, new: h, top: t, bottom: b) else { return .noMatch }
        if !fixedKnown {
            fixedKnown = true; top = t; bottom = b
            rows = frameH - bottom
            buffer.removeSubrange(rows * bpr ..< buffer.count)
        }
        let start = (frameH - bottom - s) * bpr
        buffer.append(contentsOf: px[start ..< start + s * bpr])
        rows += s
        prev = px; prevHash = h
        return .appended(s)
    }

    func makeImage() -> CGImage? {
        guard width > 0 else { return nil }
        var data = buffer
        if fixedKnown && bottom > 0 {
            let start = (frameH - bottom) * bpr
            data.append(contentsOf: prev[start ..< start + bottom * bpr])
        }
        let height = data.count / bpr
        guard let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bpr,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func render(_ img: CGImage) -> [UInt8]? {
        var px = [UInt8](repeating: 0, count: bpr * frameH)
        let ok = px.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: frameH, bitsPerComponent: 8, bytesPerRow: bpr,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: frameH))
            return true
        }
        return ok ? px : nil
    }

    private func rowHashes(_ px: [UInt8]) -> [UInt64] {
        var out = [UInt64](repeating: 0, count: frameH)
        px.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: UInt32.self)
            for y in 0..<frameH {
                var hash: UInt64 = 0xcbf2_9ce4_8422_2325
                let base = y * width
                for x in 0..<width { hash = (hash ^ UInt64(p[base + x])) &* 0x100_0000_01b3 }
                out[y] = hash
            }
        }
        return out
    }

    /// Ищем сдвиг s: new[y] == prev[y + s] (контент уехал вверх на s строк).
    private func bestShift(prev: [UInt64], new: [UInt64], top: Int, bottom: Int) -> Int? {
        let lo = top, hi = frameH - bottom
        let n = hi - lo
        guard n > 40 else { return nil }
        var bestS = -1
        var bestScore = 0.0
        for s in 1..<(n - 16) {
            var match = 0, total = 0
            var y = lo
            while y < hi - s {
                let p = prev[y + s]
                if y + s - 1 >= lo, p == prev[y + s - 1] { y += 1; continue } // однотонные строки ничего не говорят
                total += 1
                if new[y] == p { match += 1 }
                y += 1
            }
            guard total >= 12 else { continue }
            let score = Double(match) / Double(total)
            if score > bestScore + 1e-9 { bestScore = score; bestS = s }
            if score == 1 { break }
        }
        return bestScore >= 0.85 ? bestS : nil
    }
}

// MARK: - Сессия длинного скриншота

final class ScrollSession {
    static private(set) var current: ScrollSession?

    static func toggle() {
        if let c = current { c.finish(); return }
        HistoryPanel.shared.hide()
        RegionSelector.select(hint: L("Выдели область, которую будешь прокручивать"), tint: .systemBlue) { rect in
            guard let rect else { return }
            let s = ScrollSession(rect: rect)
            current = s
            s.begin()
        }
    }

    private let rect: NSRect
    private let scale: CGFloat
    private let stitcher = Stitcher()
    private var running = true
    private let loopDone = DispatchGroup()
    private var border: NSWindow!
    private var controls: NSPanel!
    private var status: NSTextField!
    private var frames = 0
    private let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("shotty-scroll-\(UUID().uuidString).png")

    private init(rect: NSRect) {
        self.rect = rect
        scale = (NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.main!).backingScaleFactor
    }

    private func begin() {
        showChrome()
        let primaryH = NSScreen.screens[0].frame.height
        let r = "\(Int(rect.minX)),\(Int(primaryH - rect.maxY)),\(Int(rect.width)),\(Int(rect.height))"
        loopDone.enter()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            while running {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                p.arguments = ["-x", "-R" + r, tmp.path]
                do { try p.run(); p.waitUntilExit() } catch { break }
                guard running else { break }
                if let src = CGImageSourceCreateWithURL(tmp as CFURL, nil),
                   let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary) {
                    let res = stitcher.add(img)
                    let h = stitcher.totalHeight
                    DispatchQueue.main.async { self.update(res, height: h) }
                }
                try? FileManager.default.removeItem(at: tmp)
                usleep(60_000)
            }
            loopDone.leave()
        }
    }

    private func update(_ r: Stitcher.Result, height: Int) {
        guard running else { return }
        let h = String(format: L("высота %@ pt"), "\(Int(CGFloat(height) / scale))")
        switch r {
        case .first: status.stringValue = L("Крути вниз колёсиком (не спеша)  ·  ") + h
        case .same: break
        case .appended: frames += 1; status.stringValue = String(format: L("Склеено кадров: %@  ·  "), "\(frames)") + h
        case .noMatch: status.stringValue = L("⚠️ Слишком быстро — прокрути чуть назад  ·  ") + h
        case .full: status.stringValue = L("Достигнут максимум высоты — жми «Готово»")
        }
    }

    private func showChrome() {
        // Рамка вокруг области (снаружи, чтобы не попасть в кадр). Мышь проходит насквозь — можно скроллить.
        let bw = NSWindow(contentRect: rect.insetBy(dx: -BorderView.outset, dy: -BorderView.outset), styleMask: .borderless, backing: .buffered, defer: false)
        bw.level = .floating
        bw.backgroundColor = .clear
        bw.isOpaque = false
        bw.hasShadow = false
        bw.ignoresMouseEvents = true
        bw.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let bv = BorderView(frame: NSRect(origin: .zero, size: bw.frame.size))
        bv.tint = .systemBlue // длинный скриншот — синий, запись — красная
        bw.contentView = bv
        bw.orderFrontRegardless()
        border = bw

        let w: CGFloat = 470, h: CGFloat = 44
        let screen = (NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.main!).visibleFrame
        var origin = NSPoint(x: min(max(rect.midX - w / 2, screen.minX + 8), screen.maxX - w - 8), y: rect.minY - h - 22)
        if origin.y < screen.minY { origin.y = rect.maxY + 22 }
        if origin.y + h > screen.maxY { origin.y = rect.minY + 12 } // нет места — внутри области снизу (попадёт только в последний кадр)
        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        let (host, frame) = shadowed(bg, radius: 12, card: NSRect(origin: origin, size: NSSize(width: w, height: h)))
        let p = NonActivatingPanel(contentRect: frame,
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        bg.material = .hudWindow; bg.state = .active
        bg.wantsLayer = true; bg.layer?.cornerRadius = 12; bg.layer?.masksToBounds = true
        status = NSTextField(labelWithString: L("Начинаю…"))
        status.font = .systemFont(ofSize: 12, weight: .medium)
        status.lineBreakMode = .byTruncatingTail
        status.frame = NSRect(x: 14, y: 13, width: w - 200, height: 18)
        let done = NSButton(title: L("Готово"), target: self, action: #selector(doneTapped))
        done.bezelStyle = .rounded; done.keyEquivalent = "\r"
        done.frame = NSRect(x: w - 96, y: 8, width: 86, height: 28)
        let cancel = NSButton(title: L("Отмена"), target: self, action: #selector(cancelTapped))
        cancel.bezelStyle = .rounded
        cancel.frame = NSRect(x: w - 184, y: 8, width: 86, height: 28)
        [status, cancel, done].forEach { bg.addSubview($0!) }
        p.contentView = host
        p.orderFrontRegardless()
        controls = p
    }

    @objc private func doneTapped() { finish() }
    @objc private func cancelTapped() { stop(); ScrollSession.current = nil }

    private func stop() {
        running = false
        border?.orderOut(nil)
        controls?.orderOut(nil)
    }

    func finish() {
        stop()
        status.stringValue = L("Склеиваю…")
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            loopDone.wait()
            let url = HistoryStore.shared.newFileURL(prefix: L("Длинный скриншот"))
            var ok = false
            if let img = stitcher.makeImage() { ok = Capturer.writePNG(img, to: url, scale: scale) }
            DispatchQueue.main.async {
                ScrollSession.current = nil
                if ok {
                    Capturer.finish(url, toast: Settings.shared.copyToClipboard ? L("Длинный скриншот скопирован") : L("Длинный скриншот сохранён"))
                } else {
                    Toast.show(L("Не удалось снять — проверь разрешение «Запись экрана»"))
                }
            }
        }
    }
}

/// Рамка вокруг области записи: рисуется СНАРУЖИ области, чтобы не попасть в кадр.
/// Тонкий контур со скруглением + яркие уголки, которые мягко «дышат».
final class BorderView: NSView {
    static let outset: CGFloat = 14
    var tint: NSColor = .systemRed { didSet { needsDisplay = true; setupCorners() } }
    private let corners = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(corners)
        setupCorners()
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1; a.toValue = 0.45; a.duration = 1.1
        a.autoreverses = true; a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        corners.add(a, forKey: "breathe")
    }
    required init?(coder: NSCoder) { fatalError() }

    private var inner: NSRect { bounds.insetBy(dx: Self.outset, dy: Self.outset) }

    private func setupCorners() {
        let r = inner.insetBy(dx: -6, dy: -6)
        let L = min(28, r.width / 3, r.height / 3), rad: CGFloat = 10
        let p = CGMutablePath()
        // четыре уголка по скруглённому контуру
        p.move(to: CGPoint(x: r.minX, y: r.maxY - L)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - rad))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX + rad, y: r.maxY), radius: rad)
        p.addLine(to: CGPoint(x: r.minX + L, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX - L, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX - rad, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.maxY - rad), radius: rad)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - L))
        p.move(to: CGPoint(x: r.maxX, y: r.minY + L)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + rad))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX - rad, y: r.minY), radius: rad)
        p.addLine(to: CGPoint(x: r.maxX - L, y: r.minY))
        p.move(to: CGPoint(x: r.minX + L, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + rad, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.minY + rad), radius: rad)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + L))
        corners.frame = bounds
        corners.path = p
        corners.fillColor = nil
        corners.strokeColor = tint.cgColor
        corners.lineWidth = 5
        corners.lineCap = .round
        corners.lineJoin = .round
        corners.shadowColor = tint.cgColor
        corners.shadowOpacity = 0.6
        corners.shadowRadius = 6
        corners.shadowOffset = .zero
    }

    override func draw(_ dirtyRect: NSRect) {
        // тонкий контур: тёмная подложка для контраста на светлом + светлая линия
        let o = NSBezierPath(roundedRect: inner.insetBy(dx: -3, dy: -3), xRadius: 8, yRadius: 8)
        NSColor.black.withAlphaComponent(0.28).setStroke(); o.lineWidth = 3; o.stroke()
        NSColor.white.withAlphaComponent(0.9).setStroke(); o.lineWidth = 1.5; o.stroke()
    }
}
