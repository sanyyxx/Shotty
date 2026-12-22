import AppKit
import VisionKit

/// Просмотр снимка с Live Text: текст выделяется прямо на картинке, как в «Просмотре».
final class ViewerController: NSWindowController, NSWindowDelegate {
    private static var open: [URL: ViewerController] = [:]

    static func show(_ url: URL) {
        if let c = open[url] {
            c.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        guard url.pathExtension.lowercased() == "png", let img = NSImage(contentsOf: url) else {
            NSWorkspace.shared.open(url)
            return
        }
        let c = ViewerController(url: url, image: img)
        open[url] = c
        SettingsWindowController.shared.dismiss()
        c.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private let url: URL
    private let image: NSImage
    private let imageView = NSImageView()
    private let overlay = ImageAnalysisOverlayView()
    private var analysis: ImageAnalysis?
    private let textButton = NSButton()
    private var keyMonitor: Any?

    private init(url: URL, image: NSImage) {
        self.url = url
        self.image = image
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let barH: CGFloat = 52 + 66
        var size = image.size
        let k = min(1, screen.width * 0.8 / max(size.width, 1), (screen.height * 0.85 - barH) / max(size.height, 1))
        size = NSSize(width: max(size.width * k, 420), height: max(size.height * k, 160))

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height + barH),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = url.deletingPathExtension().lastPathComponent
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.center()
        super.init(window: w)
        w.delegate = self
        build(barH: barH)
        analyze()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build(barH: CGFloat) {
        guard let w = window else { return }
        // Окно целиком из стекла: прозрачное окно + стеклянная подложка.
        w.isOpaque = false
        w.backgroundColor = .clear
        w.titleVisibility = .hidden
        // Пустая панель инструментов: macOS 26 тогда даёт крупное скругление окна и ставит кнопки окна с отступом.
        let glassBar = NSToolbar(identifier: "shotty.glass")
        glassBar.showsBaselineSeparator = false
        w.toolbar = glassBar
        w.toolbarStyle = .unified
        w.isMovableByWindowBackground = true
        let canvas = ViewerCanvas(imageView: imageView, imageSize: image.size)
        let root = makeGlass(cornerRadius: windowCornerRadius(w), content: canvas)
        w.contentView = root
        canvas.frame = root.bounds
        canvas.autoresizingMask = [.width, .height]

        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 16
        imageView.layer?.cornerCurve = .continuous
        imageView.layer?.masksToBounds = true
        canvas.addSubview(imageView)

        overlay.frame = imageView.bounds
        overlay.autoresizingMask = [.width, .height]
        overlay.trackingImageView = imageView
        overlay.preferredInteractionTypes = .automatic
        imageView.addSubview(overlay)

        func button(_ title: String, _ symbol: String, _ sel: Selector) -> NSButton {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let b = NSButton(title: title, image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!.withSymbolConfiguration(cfg)!,
                             target: self, action: sel)
            b.imagePosition = .imageLeading
            b.isBordered = false
            b.font = .systemFont(ofSize: 13, weight: .medium)
            b.contentTintColor = .labelColor
            return b
        }
        let copy = button(L("Копировать"), "doc.on.doc", #selector(copyImage))
        copy.keyEquivalent = "c"; copy.keyEquivalentModifierMask = .command
        let tb = button(L("Копировать текст"), "text.viewfinder", #selector(copyText))
        textButton.title = tb.title; textButton.image = tb.image
        textButton.imagePosition = .imageLeading; textButton.isBordered = false
        textButton.font = tb.font; textButton.contentTintColor = .labelColor
        textButton.target = self; textButton.action = #selector(copyText)
        textButton.isEnabled = false

        func sep() -> NSView {
            let v = NSBox(); v.boxType = .separator
            v.translatesAutoresizingMaskIntoConstraints = false
            v.heightAnchor.constraint(equalToConstant: 18).isActive = true
            return v
        }
        let stack = NSStackView(views: [
            copy, textButton, sep(),
            button(L("Редактировать"), "pencil", #selector(edit)),
            button(L("Закрепить"), "pin", #selector(pin)),
        ])
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 20)
        stack.frame.size = NSSize(width: stack.fittingSize.width, height: 42)
        textButton.title = L("Ищу текст…")
        let bar = makeGlass(cornerRadius: 21, content: stack)
        bar.frame.size = stack.frame.size
        stack.frame = bar.bounds
        stack.autoresizingMask = [.width, .height]
        canvas.addSubview(bar)
        canvas.bar = bar
        w.minSize = NSSize(width: bar.frame.width + 40, height: 220)

        // Esc закрывает
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.window else { return e }
            if e.keyCode == 53 { self.close(); return nil }
            return e
        }
    }

    private func analyze() {
        guard ImageAnalyzer.isSupported else { textButton.title = L("Текст недоступен"); return }
        let img = image
        Task { @MainActor in
            do {
                let a = try await ImageAnalyzer().analyze(img, orientation: .up,
                                                          configuration: .init([.text, .machineReadableCode]))
                self.analysis = a
                self.overlay.analysis = a
                let has = !a.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                self.textButton.title = has ? L("Копировать текст") : L("Текста нет")
                self.textButton.isEnabled = has
            } catch {
                Log.w("viewer analyze failed: \(error)")
                self.textButton.title = L("Текст недоступен")
            }
        }
    }

    @objc private func copyImage() {
        // если в картинке выделен текст — ⌘C копирует его, иначе весь снимок
        if overlay.hasActiveTextSelection, !overlay.selectedText.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(overlay.selectedText, forType: .string)
            Toast.show(L("✓ Текст скопирован"))
            return
        }
        Clipboard.copyImage(at: url)
        Toast.show(L("✓ Снимок скопирован"))
    }
    @objc private func copyText() {
        guard let t = analysis?.transcript, !t.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(t, forType: .string)
        Toast.show(L("✓ Весь текст скопирован"))
    }
    @objc private func edit() { close(); EditorController.open(url) }
    @objc private func pin() { PinWindow.pin(url) }

    func windowWillClose(_ notification: Notification) {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
        Self.open[url] = nil
    }
}

/// Раскладка окна просмотра: снимок вписан с отступами, панель кнопок плавает снизу поверх него.
final class ViewerCanvas: NSView {
    let imageView: NSImageView
    let imageSize: NSSize
    var bar: NSView?
    init(imageView: NSImageView, imageSize: NSSize) {
        self.imageView = imageView
        self.imageSize = imageSize
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { false }
    override func resizeSubviews(withOldSize oldSize: NSSize) { super.resizeSubviews(withOldSize: oldSize); place() }
    override func layout() { super.layout(); place() }

    private func place() {
        let pad: CGFloat = 10, top: CGFloat = 52, bottom: CGFloat = 66
        let area = NSRect(x: pad, y: bottom, width: bounds.width - pad * 2, height: bounds.height - bottom - top)
        let k = min(area.width / max(imageSize.width, 1), area.height / max(imageSize.height, 1))
        let sz = NSSize(width: imageSize.width * k, height: imageSize.height * k)
        imageView.frame = NSRect(x: area.midX - sz.width / 2, y: area.midY - sz.height / 2, width: sz.width, height: sz.height).integral
        if let bar {
            bar.frame.origin = NSPoint(x: ((bounds.width - bar.frame.width) / 2).rounded(), y: 12)
        }
    }
}
