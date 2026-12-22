import AppKit
import ImageIO
import AVFoundation

final class FlippedView: NSView { override var isFlipped: Bool { true } }

/// Прозрачный контейнер, который сообщает о входе/выходе мыши (для автоскрытия).
final class HoverView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    private var area: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area!)
    }
    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
}

final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Стеклянная подложка: Liquid Glass на macOS 26+, иначе обычный HUD-блюр.
/// Подмена стекла для рендера картинок в документацию (scripts/docs). В обычной работе — nil.
var glassOverride: ((CGFloat, NSView) -> NSView)?

func makeGlass(cornerRadius: CGFloat, content: NSView) -> NSView {
    let content = centeredRow(content)
    if let glassOverride { return glassOverride(cornerRadius, content) }
    if #available(macOS 26.0, *) {
        let g = NSGlassEffectView()
        g.cornerRadius = cornerRadius
        g.style = .regular
        g.contentView = content
        return g
    }
    let v = NSVisualEffectView()
    v.material = .hudWindow; v.state = .active; v.blendingMode = .behindWindow
    v.wantsLayer = true; v.layer?.cornerRadius = cornerRadius; v.layer?.masksToBounds = true
    content.autoresizingMask = [.width, .height]
    v.addSubview(content)
    return v
}

/// Тень вокруг скруглённой карточки, нарисованная вручную.
/// Системная (`hasShadow`) обводит окно со стеклом чёрной рамкой, а у активного окна ещё и с прямыми углами:
/// стекло само отбрасывает мягкую тень, и без полей она обрезается прямоугольником окна. Под самой карточкой не рисуем, чтобы стекло не темнело.
final class GlassShadowView: NSView {
    /// Запас вокруг карточки, в который помещается тень.
    static let margin: CGFloat = 28
    private let radius: CGFloat
    private let insets: NSEdgeInsets
    /// Клик по прозрачному полю вокруг карточки.
    var onOutsideClick: (() -> Void)?

    init(frame: NSRect, radius: CGFloat, insets: NSEdgeInsets) {
        self.radius = radius
        self.insets = insets
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
    }
    required init?(coder: NSCoder) { fatalError() }

    var cardRect: NSRect {
        NSRect(x: insets.left, y: insets.bottom,
               width: bounds.width - insets.left - insets.right, height: bounds.height - insets.top - insets.bottom)
    }

    override func draw(_ dirtyRect: NSRect) {
        let card = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
        let outside = NSBezierPath(rect: bounds)
        outside.append(card)
        outside.windingRule = .evenOdd
        outside.addClip()
        let sh = NSShadow()
        sh.shadowColor = NSColor.black.withAlphaComponent(0.3)
        sh.shadowBlurRadius = 20
        sh.shadowOffset = NSSize(width: 0, height: -5)
        sh.set()
        NSColor.black.setFill()
        // заливка на пункт меньше выреза, иначе она просвечивает на сглаженном краю тёмной линией
        NSBezierPath(roundedRect: cardRect.insetBy(dx: 1, dy: 1), xRadius: radius - 1, yRadius: radius - 1).fill()
    }

    override func mouseDown(with event: NSEvent) { onOutsideClick?() }
}

/// Окно больше карточки на поля под тень: возвращает его содержимое и рамку для карточки в `card` (экранные координаты).
func shadowed(_ glass: NSView, radius: CGFloat, card: NSRect, top: CGFloat = GlassShadowView.margin) -> (view: GlassShadowView, frame: NSRect) {
    let m = GlassShadowView.margin
    let frame = NSRect(x: card.minX - m, y: card.minY - m, width: card.width + m * 2, height: card.height + m + top)
    let host = GlassShadowView(frame: NSRect(origin: .zero, size: frame.size), radius: radius,
                               insets: NSEdgeInsets(top: top, left: m, bottom: m, right: m))
    glass.frame = host.cardRect
    glass.autoresizingMask = [.width, .height]
    host.addSubview(glass)
    return (host, frame)
}

/// Горизонтальный стек, растянутый через frame, сжимается до своей высоты и прилипает к низу капсулы.
/// Кладём его в подложку и центрируем по вертикали ограничениями.
private func centeredRow(_ view: NSView) -> NSView {
    guard let stack = view as? NSStackView, stack.orientation == .horizontal else { return view }
    let host = NSView(frame: stack.frame)
    host.autoresizingMask = [.width, .height]
    stack.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(stack)
    NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: host.leadingAnchor),
        stack.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        stack.centerYAnchor.constraint(equalTo: host.centerYAnchor),
    ])
    return host
}

/// Ячейка, которая рисует текст по центру по вертикали (обычная прижимает его к верху).
final class VCenteredTextCell: NSTextFieldCell {
    override func titleRect(forBounds rect: NSRect) -> NSRect {
        var r = super.titleRect(forBounds: rect)
        let h = cellSize(forBounds: rect).height
        r.origin.y = rect.minY + ((rect.height - h) / 2).rounded()
        r.size.height = h
        return r
    }
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        super.drawInterior(withFrame: titleRect(forBounds: cellFrame), in: controlView)
    }
}

/// Надпись для счётчиков-«пилюль»: текст по центру и по горизонтали, и по вертикали.
func pillLabel() -> NSTextField {
    let f = NSTextField(frame: .zero)
    f.cell = VCenteredTextCell(textCell: "")
    f.isEditable = false; f.isSelectable = false
    f.isBordered = false; f.drawsBackground = false
    return f
}

/// Настоящий радиус скругления окна — чтобы стекло внутри совпадало с рамкой окна.
func windowCornerRadius(_ w: NSWindow) -> CGFloat {
    let sel = Selector(("_cornerRadius"))
    if w.responds(to: sel), let v = w.value(forKey: "_cornerRadius") as? CGFloat, v > 0 { return v }
    return 16
}

/// Круглая кнопка-иконка в стиле системы (стеклянная на macOS 26+).
func glassIconButton(_ symbol: String, _ tip: String, size: CGFloat = 28, pointSize: CGFloat = 12,
                     target: AnyObject?, action: Selector) -> NSButton {
    let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
    let img = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!.withSymbolConfiguration(cfg)!
    let b = NSButton(image: img, target: target, action: action)
    b.toolTip = tip
    b.imagePosition = .imageOnly
    if #available(macOS 26.0, *) {
        b.bezelStyle = .glass
        b.borderShape = .circle
    } else {
        b.isBordered = false
        b.contentTintColor = .secondaryLabelColor
    }
    b.frame = NSRect(x: 0, y: 0, width: size, height: size)
    return b
}

/// Подложка свёрнутого вида: «стопка» карточек за последним скриншотом.
final class StackBackView: NSView {
    var depth = 0 { didSet { needsDisplay = true } }
    var cardRect: NSRect = .zero
    override func draw(_ dirtyRect: NSRect) {
        for i in stride(from: depth, to: 0, by: -1) {
            let r = cardRect.insetBy(dx: CGFloat(i) * 7, dy: 0).offsetBy(dx: 0, dy: CGFloat(i) * 6)
            let p = NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12)
            NSColor.white.withAlphaComponent(0.10 + 0.05 * CGFloat(depth - i)).setFill()
            p.fill()
            NSColor.white.withAlphaComponent(0.18).setStroke()
            p.lineWidth = 0.5; p.stroke()
        }
    }
}

/// Панель истории в правом нижнем углу.
/// Свёрнута: маленькая карточка последнего скрина. Наведение — раскрывается в список.
final class HistoryPanel: NSObject {
    static let shared = HistoryPanel()

    private let width: CGFloat = 272
    private let compactWidth: CGFloat = 176
    private let pad: CGFloat = 14
    private let cpad: CGFloat = 10
    private let headerH: CGFloat = 50
    private let margin: CGFloat = 14
    private var panel: NonActivatingPanel!
    private var root: HoverView!      // сама стеклянная карточка; анимируется её frame, окно стоит на месте
    private var glass: NSView!
    private var inner: NSView!
    private var expandedHost: NSView!
    private var compactHost: NSView!
    private var stackBack: StackBackView!
    private var compactCount: NSTextField!
    private var header: NSView!
    private var scroll: NSScrollView!
    private let doc = FlippedView()
    private var countBadge: NSTextField!
    private var hideTimer: Timer?
    private var hoverTimer: Timer?
    private var autoHide = false
    private var mouseInside = false
    private(set) var expanded = false
    private var listBuiltFor: [URL] = []
    private var animating = false

    var isVisible: Bool { panel?.isVisible ?? false }

    private override init() {
        super.init()
        build()
        HistoryStore.shared.onChange = { [weak self] in
            guard let self else { return }
            self.listBuiltFor = [] // файл мог измениться (редактор) — пересобрать
            guard self.isVisible else { return }
            if self.expanded { self.rebuildList(); self.placeWindow(); self.scrollToNewest() }
            else { self.layoutCompact(); self.rebuildList(); self.placeWindow() }
        }
    }

    private func build() {
        panel = NonActivatingPanel(contentRect: NSRect(x: 0, y: 0, width: compactWidth, height: 120),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false // тень рисует сама карточка — окно прозрачное и больше неё

        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 300))
        panel.contentView = host
        root = HoverView(frame: NSRect(x: 0, y: 0, width: compactWidth, height: 120))
        root.wantsLayer = true
        let sh = NSShadow()
        sh.shadowColor = NSColor.black.withAlphaComponent(0.28)
        sh.shadowBlurRadius = 16
        sh.shadowOffset = NSSize(width: 0, height: -4)
        root.shadow = sh
        root.onEnter = { [weak self] in self?.mouseEntered() }
        root.onExit = { [weak self] in self?.mouseExited() }
        host.addSubview(root)

        inner = NSView(frame: root.bounds)
        inner.autoresizingMask = [.width, .height]
        glass = makeGlass(cornerRadius: 20, content: inner)
        glass.frame = root.bounds
        glass.autoresizingMask = [.width, .height]
        root.addSubview(glass)

        // --- развёрнутый вид ---
        expandedHost = NSView(frame: inner.bounds)
        expandedHost.autoresizingMask = [.width, .height]
        inner.addSubview(expandedHost)

        header = NSView()
        header.autoresizingMask = [.width, .minYMargin]
        let title = NSTextField(labelWithString: L("История"))
        title.font = .systemFont(ofSize: 15, weight: .bold)
        title.sizeToFit()
        title.frame.origin = NSPoint(x: 4, y: (28 - title.frame.height) / 2)
        header.addSubview(title)

        countBadge = pillLabel()
        countBadge.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        countBadge.textColor = .secondaryLabelColor
        countBadge.alignment = .center
        countBadge.wantsLayer = true
        countBadge.layer?.cornerRadius = 9
        countBadge.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor
        countBadge.frame = NSRect(x: title.frame.maxX + 6, y: 5, width: 24, height: 18)
        header.addSubview(countBadge)

        header.frame = NSRect(x: pad, y: 0, width: width - pad * 2, height: 28)
        var x = width - pad * 2 - 28
        for (sym, tip, sel) in [("xmark", L("Скрыть"), #selector(close)),
                                ("folder", L("Открыть папку истории"), #selector(openFolder)),
                                ("trash", L("Очистить историю"), #selector(clearAll))] {
            let b = glassIconButton(sym, tip, target: self, action: sel)
            b.frame.origin = NSPoint(x: x, y: 0)
            b.autoresizingMask = [.minXMargin]
            header.addSubview(b)
            x -= 34
        }
        expandedHost.addSubview(header)

        scroll = NSScrollView()
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = doc
        scroll.contentView.drawsBackground = false
        expandedHost.addSubview(scroll)

        // --- свёрнутый вид ---
        compactHost = NSView(frame: inner.bounds)
        compactHost.autoresizingMask = [.minXMargin, .maxYMargin] // держится правого нижнего угла
        inner.addSubview(compactHost)
        stackBack = StackBackView()
        compactHost.addSubview(stackBack)
        compactCount = pillLabel()
        compactCount.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        compactCount.textColor = .white
        compactCount.alignment = .center
        compactCount.wantsLayer = true
        compactCount.layer?.cornerRadius = 9
        compactCount.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
    }

    // MARK: наведение: раскрыть / свернуть

    private func mouseEntered() {
        mouseInside = true
        hideTimer?.invalidate()
        hoverTimer?.invalidate()
        guard !expanded else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: false) { [weak self] _ in self?.expand() }
    }

    private func mouseExited() {
        mouseInside = false
        hoverTimer?.invalidate()
        guard expanded else { scheduleHide(); return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: false) { [weak self] _ in
            guard let self, !self.mouseInside else { return }
            self.collapse()
        }
    }

    private func setCorner(_ r: CGFloat) {
        if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView { g.cornerRadius = r }
        else { glass.layer?.cornerRadius = r }
    }

    private func expand() {
        guard !expanded, !HistoryStore.shared.items.isEmpty else { return }
        expanded = true
        rebuildList()
        // раскладываем развёрнутый вид под текущий (маленький) размер — дальше его растянет autoresizing
        placeWindow(updateCard: false) // карточка остаётся маленькой — дальше её раскроет анимация
        let cur = root.frame.size
        expandedHost.frame = NSRect(origin: .zero, size: cur)
        header.frame = NSRect(x: pad, y: cur.height - headerH + 8, width: cur.width - pad * 2, height: 28)
        scroll.frame = NSRect(x: pad, y: pad, width: cur.width - pad * 2, height: max(cur.height - headerH - pad + 4, 1))
        expandedHost.alphaValue = 0
        expandedHost.isHidden = false
        scrollToNewest()
        let target = cardRect(expanded: true)
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.38
            $0.allowsImplicitAnimation = true
            $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1) // мягкий ease-out
            root.animator().frame = target
            compactHost.animator().alphaValue = 0
            expandedHost.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            guard let self else { return }
            self.compactHost.isHidden = true
            self.scrollToNewest()
        })
        setCorner(26)
    }

    private func collapse() {
        guard expanded else { return }
        expanded = false
        layoutCompact()
        compactHost.isHidden = false
        compactHost.alphaValue = 0
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.24
            $0.allowsImplicitAnimation = true
            $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
            root.animator().frame = cardRect(expanded: false)
            expandedHost.animator().alphaValue = 0
            compactHost.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            self?.expandedHost.isHidden = true
            self?.scheduleHide()
        })
        setCorner(20)
    }

    // MARK: показ / скрытие

    func show(autoHide: Bool) {
        self.autoHide = autoHide
        if expanded { rebuildList(); placeWindow() }
        else {
            expandedHost.isHidden = true
            compactHost.isHidden = false
            compactHost.alphaValue = 1
            layoutCompact()
            setCorner(20)
            rebuildList() // заранее, чтобы раскрытие было мгновенным
            placeWindow()
        }
        if !panel.isVisible {
            panel.alphaValue = 0
            let final = panel.frame
            panel.setFrame(final.offsetBy(dx: 30, dy: 0), display: false)
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.3
                $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(final, display: true)
            }
        } else {
            panel.orderFrontRegardless()
        }
        scheduleHide()
    }

    func toggle() { isVisible ? hide() : show(autoHide: false) }

    func hide() {
        hideTimer?.invalidate()
        hoverTimer?.invalidate()
        guard panel.isVisible else { return }
        let f = panel.frame
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.2
            panel.animator().alphaValue = 0
            panel.animator().setFrame(f.offsetBy(dx: 30, dy: 0), display: true)
        }, completionHandler: { [weak self] in
            guard let self else { return }
            self.panel.orderOut(nil)
            self.expanded = false
            self.expandedHost.isHidden = true
            self.compactHost.isHidden = false
            self.compactHost.alphaValue = 1
        })
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        guard autoHide, !mouseInside, !expanded else { return }
        hideTimer = Timer.scheduledTimer(withTimeInterval: Settings.shared.panelAutoHideSeconds, repeats: false) { [weak self] _ in
            self?.hide()
        }
    }

    @objc private func close() { hide() }
    @objc private func openFolder() { NSWorkspace.shared.open(HistoryStore.shared.dir) }
    @objc private func clearAll() {
        let a = NSAlert()
        a.messageText = L("Очистить историю скриншотов?")
        a.informativeText = L("Файлы из истории будут удалены. Копии в твоей папке сохранения не трогаются.")
        a.addButton(withTitle: L("Очистить")); a.addButton(withTitle: L("Отмена"))
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { HistoryStore.shared.clear(); hide() }
    }

    // MARK: раскладка

    private var itemWidth: CGFloat { width - pad * 2 }

    private var screenFrame: NSRect {
        let mouse = NSEvent.mouseLocation
        return (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!).visibleFrame
    }

    private var expandedHeight: CGFloat { min(headerH + doc.frame.height + pad, screenFrame.height * 0.7) }

    private var compactSize: NSSize = NSSize(width: 176, height: 120)

    /// Окно неподвижно и вмещает развёрнутую карточку; прозрачные места пропускают клики насквозь.
    private func placeWindow(updateCard: Bool = true) {
        let vf = screenFrame
        let h = max(expandedHeight, compactSize.height) + 24
        let f = NSRect(x: vf.maxX - width - margin, y: vf.minY + margin - 12, width: width, height: h)
        if panel.frame != f { panel.setFrame(f, display: false) }
        panel.contentView?.frame = NSRect(origin: .zero, size: f.size)
        if updateCard { root.frame = cardRect(expanded: expanded) }
    }

    /// Где карточка лежит внутри окна (прижата к правому нижнему углу).
    private func cardRect(expanded: Bool) -> NSRect {
        expanded ? NSRect(x: 0, y: 12, width: width, height: expandedHeight)
                 : NSRect(x: width - compactSize.width, y: 12, width: compactSize.width, height: compactSize.height)
    }

    /// Свёрнутый вид: последняя карточка + «стопка» сзади + счётчик.
    private func layoutCompact() {
        compactHost.subviews.filter { $0 is ThumbView || $0 is NSTextField }.forEach { $0.removeFromSuperview() }
        let items = HistoryStore.shared.items
        let thumbW = compactWidth - cpad * 2
        let depth = min(max(items.count - 1, 0), 2)
        var thumbH: CGFloat = 60
        var thumb: ThumbView?
        if let first = items.first {
            let v = ThumbView(url: first, width: thumbW, compact: true)
            thumbH = v.frame.height
            thumb = v
        }
        let stackExtra = CGFloat(depth) * 6
        compactSize = NSSize(width: compactWidth, height: thumbH + cpad * 2 + stackExtra)
        compactHost.frame = NSRect(x: max(root.bounds.width - compactSize.width, 0), y: 0, width: compactSize.width, height: compactSize.height)
        stackBack.frame = compactHost.bounds
        stackBack.cardRect = NSRect(x: cpad, y: cpad, width: thumbW, height: thumbH)
        stackBack.depth = depth
        if let thumb {
            thumb.frame.origin = NSPoint(x: cpad, y: cpad)
            compactHost.addSubview(thumb)
        } else {
            let l = NSTextField(labelWithString: L("Пусто"))
            l.textColor = .secondaryLabelColor
            l.alignment = .center
            l.frame = NSRect(x: 0, y: compactSize.height / 2 - 9, width: compactWidth, height: 18)
            compactHost.addSubview(l)
        }
        if items.count > 1 {
            compactCount.stringValue = "\(items.count)"
            compactCount.sizeToFit()
            let w = max(compactCount.frame.width + 10, 20)
            compactCount.frame = NSRect(x: compactWidth - cpad - w + 6, y: cpad + thumbH - 12, width: w, height: 18)
            compactCount.toolTip = L("Наведи, чтобы увидеть всю историю")
            compactHost.addSubview(compactCount)
        }
    }

    private func scrollToNewest() {
        let y = max(doc.frame.height - scroll.contentView.bounds.height, 0)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func rebuildList() {
        let items = HistoryStore.shared.items
        guard items != listBuiltFor else { return }   // ничего не поменялось — не пересобираем
        listBuiltFor = items
        doc.subviews.forEach { $0.removeFromSuperview() }
        countBadge.stringValue = "\(items.count)"
        countBadge.isHidden = items.isEmpty
        var y: CGFloat = 2
        for url in items.reversed() { // новые снизу — там же, где была свёрнутая карточка
            let v = ThumbView(url: url, width: itemWidth)
            v.frame.origin = NSPoint(x: 0, y: y)
            doc.addSubview(v)
            y += v.frame.height + 14
        }
        doc.frame = NSRect(x: 0, y: 0, width: itemWidth, height: max(y - 12, 0))
    }
}

/// Кэш превью: картинка грузится с диска один раз, дальше панель строится мгновенно.
enum ThumbCache {
    struct Info { let thumb: NSImage?; let pixelSize: CGSize; let badge: String?; let date: Date }
    private static var cache: [URL: (mtime: Date, info: Info)] = [:]

    static func info(for url: URL) -> Info {
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        if let c = cache[url], c.mtime == mtime { return c.info }
        let info = load(url)
        cache[url] = (mtime, info)
        if cache.count > 400 { cache = cache.filter { FileManager.default.fileExists(atPath: $0.key.path) } }
        return info
    }

    /// Подгрузить превью заранее (в фоне), чтобы раскрытие панели не тормозило.
    static func warm(_ urls: [URL]) {
        let missing = urls.filter { cache[$0] == nil }
        guard !missing.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            let loaded = missing.map { u -> (URL, Date, Info) in
                let m = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return (u, m, load(u))
            }
            DispatchQueue.main.async { for (u, m, i) in loaded where cache[u] == nil { cache[u] = (m, i) } }
        }
    }

    private static func load(_ url: URL) -> Info {
        var px = CGSize(width: 1, height: 1)
        var th: NSImage?
        var badge: String?
        let ext = url.pathExtension.lowercased()
        if ext == "mp4" {
            let asset = AVURLAsset(url: url)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 520, height: 520)
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: 0.2, preferredTimescale: 600), actualTime: nil) {
                th = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
            if let t = asset.tracks(withMediaType: .video).first { px = t.naturalSize }
            let d = Int(asset.duration.seconds.isFinite ? asset.duration.seconds.rounded() : 0)
            badge = String(format: "▶ %d:%02d", d / 60, d % 60)
        } else if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
            if ext == "gif" { badge = "GIF" }
            if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
                px = CGSize(width: w, height: h)
            }
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: 520,
                                         kCGImageSourceCreateThumbnailWithTransform: true]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                th = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
        let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
        return Info(thumb: th, pixelSize: px, badge: badge, date: date)
    }
}

/// Одна миниатюра: клик — копировать, двойной клик — открыть, перетаскивание — файл, ПКМ — меню.
final class ThumbView: NSView, NSDraggingSource {
    let url: URL
    private let thumb: NSImage?
    private let pixelSize: CGSize
    private let date: Date
    private var hovering = false
    private var flash: String?
    private var downPoint: NSPoint?
    private var dragging = false
    private let imgH: CGFloat
    private let captionH: CGFloat
    private let compact: Bool

    init(url: URL, width: CGFloat, compact: Bool = false) {
        self.url = url
        self.compact = compact
        captionH = compact ? 0 : 16
        let ext = url.pathExtension.lowercased()
        let info = ThumbCache.info(for: url)
        let px = info.pixelSize, th = info.thumb, badge = info.badge
        thumb = th
        self.badge = badge
        isVideo = ext == "mp4"
        pixelSize = px
        date = info.date
        imgH = compact ? min(max(width * px.height / max(px.width, 1), 64), 110)
                       : min(max(width * px.height / max(px.width, 1), 84), 180)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: imgH + (compact ? 0 : captionH + 6)))
        toolTip = L("Клик — открыть · Тащи — перенести файл")

        // Кнопки быстрых действий, появляются при наведении.
        let isGif = ext != "png" // gif или видео — не редактируются
        func icon(_ symbol: String, _ tip: String, _ sel: Selector) -> NSButton {
            let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!.withSymbolConfiguration(cfg)!,
                             target: self, action: sel)
            b.isBordered = false
            b.imagePosition = .imageOnly
            b.contentTintColor = .labelColor
            b.toolTip = tip
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 32).isActive = true
            b.heightAnchor.constraint(equalToConstant: 32).isActive = true
            return b
        }
        let stack = NSStackView(views: [
            icon("doc.on.doc", L("Копировать"), #selector(copyAction)),
            isGif ? icon("play.fill", L("Открыть"), #selector(openAction)) : icon("pencil", L("Редактировать"), #selector(editAction)),
            isVideo ? icon("folder", L("Показать в Finder"), #selector(revealAction)) : icon("pin", L("Закрепить поверх окон"), #selector(pinAction)),
            icon("trash", L("Удалить"), #selector(deleteAction)),
        ])
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 5, bottom: 0, right: 5)
        let sz = NSSize(width: stack.fittingSize.width, height: 38)
        stack.frame.size = sz
        // Стеклянная капсула с кнопками, появляется при наведении.
        let actions = makeGlass(cornerRadius: 19, content: stack)
        stack.frame = NSRect(origin: .zero, size: sz)
        stack.autoresizingMask = [.width, .height]
        actions.frame = NSRect(x: ((width - sz.width) / 2).rounded(), y: 8, width: sz.width, height: sz.height)
        actions.isHidden = true
        actions.alphaValue = 0
        if !compact { addSubview(actions) }
        actionBar = actions
    }
    private var actionBar: NSView!
    private var isGif: Bool { url.pathExtension.lowercased() != "png" }
    private let isVideo: Bool
    private let badge: String?
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { setHover(true); NSCursor.openHand.set() }
    override func mouseExited(with event: NSEvent) { setHover(false); NSCursor.arrow.set() }
    private func setHover(_ on: Bool) {
        hovering = on
        needsDisplay = true
        actionBar.isHidden = false
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; actionBar.animator().alphaValue = on ? 1 : 0 }
    }

    private var imageRect: NSRect { NSRect(x: 0, y: 0, width: bounds.width, height: imgH) }

    override func draw(_ dirtyRect: NSRect) {
        let r = imageRect
        let radius: CGFloat = compact ? 11 : 14
        let card = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)

        // мягкая тень под карточкой
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow()
        sh.shadowColor = NSColor.black.withAlphaComponent(hovering ? 0.35 : 0.2)
        sh.shadowBlurRadius = hovering ? 10 : 5
        sh.shadowOffset = NSSize(width: 0, height: -2)
        sh.set()
        NSColor.black.withAlphaComponent(0.3).setFill()
        card.fill()
        NSGraphicsContext.restoreGraphicsState()

        if let thumb {
            NSGraphicsContext.saveGraphicsState()
            card.addClip()
            let s = thumb.size
            let k = max(r.width / s.width, r.height / s.height)          // заполнение, а не вписывание
            let dr = NSRect(x: r.midX - s.width * k / 2, y: r.minY, width: s.width * k, height: s.height * k)
            thumb.draw(in: dr, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                       hints: [.interpolation: NSImageInterpolation.high])
            NSGraphicsContext.restoreGraphicsState()
        }
        // тонкая светлая кромка, как у стекла
        let edge = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        edge.lineWidth = hovering ? 2 : 1
        (hovering ? NSColor.controlAccentColor : NSColor.white.withAlphaComponent(0.18)).setStroke()
        edge.stroke()

        if let flash {
            NSColor.black.withAlphaComponent(0.5).setFill()
            card.fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white]
            let sz = (flash as NSString).size(withAttributes: attrs)
            (flash as NSString).draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs)
        }

        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "d MMM, HH:mm"
        let left: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor]
        let right: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular), .foregroundColor: NSColor.tertiaryLabelColor]
        if !compact {
        (f.string(from: date) as NSString).draw(at: NSPoint(x: 4, y: imgH + 5), withAttributes: left)
        let dims = "\(Int(pixelSize.width)) × \(Int(pixelSize.height))" as NSString
        dims.draw(at: NSPoint(x: bounds.width - dims.size(withAttributes: right).width - 4, y: imgH + 5.5), withAttributes: right)
        }
        if let badge {
            let ba: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .heavy), .foregroundColor: NSColor.white]
            let t = badge as NSString
            let ts = t.size(withAttributes: ba)
            let br = NSRect(x: 8, y: 8, width: ts.width + 12, height: ts.height + 4)
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: br, xRadius: br.height / 2, yRadius: br.height / 2).fill()
            t.draw(at: NSPoint(x: br.minX + 6, y: br.minY + 2), withAttributes: ba)
        }
    }

    private func showFlash(_ s: String) {
        flash = s; needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.flash = nil; self?.needsDisplay = true }
    }

    // MARK: мышь

    override func mouseDown(with event: NSEvent) {
        downPoint = event.locationInWindow
        dragging = false
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let p = downPoint else { return }
        let d = hypot(event.locationInWindow.x - p.x, event.locationInWindow.y - p.y)
        guard d > 4 else { return }
        dragging = true
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(imageRect, contents: thumb)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.openHand.set()
        defer { downPoint = nil }
        guard !dragging else { return }
        if event.clickCount == 1 { ViewerController.show(url) }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : []
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        func add(_ t: String, _ sym: String, _ sel: Selector) {
            let i = NSMenuItem(title: t, action: sel, keyEquivalent: "")
            i.target = self
            i.image = NSImage(systemSymbolName: sym, accessibilityDescription: nil)
            m.addItem(i)
        }
        if !isGif { add(L("Редактировать (стрелки, размытие…)"), "pencil.and.outline", #selector(editAction)) }
        add(L("Открыть"), "eye", #selector(openAction))
        add(L("Копировать"), "doc.on.doc", #selector(copyAction))
        add(isVideo ? L("Открыть в QuickTime") : L("Открыть в Просмотре"), "eye", #selector(openAction))
        if !isVideo {
            add(L("Закрепить поверх окон"), "pin", #selector(pinAction))
            add(L("Распознать текст"), "text.viewfinder", #selector(ocrAction))
        }
        add(L("Показать в Finder"), "folder", #selector(revealAction))
        add(L("Сохранить как…"), "square.and.arrow.down", #selector(saveAsAction))
        m.addItem(.separator())
        add(L("Удалить из истории"), "trash", #selector(deleteAction))
        return m
    }

    private func copyImage() { Clipboard.copyImage(at: url); showFlash(L("✓ Скопировано")) }
    private func open() { ViewerController.show(url) }

    @objc private func copyAction() { copyImage() }
    @objc private func openAction() { open() }
    @objc private func editAction() { EditorController.open(url) }
    @objc private func pinAction() { PinWindow.pin(url) }
    @objc private func ocrAction() { OCR.recognize(url: url, deleteAfter: false) }
    @objc private func revealAction() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    @objc private func deleteAction() { HistoryStore.shared.remove(url) }
    @objc private func saveAsAction() {
        let p = NSSavePanel()
        p.nameFieldStringValue = url.lastPathComponent
        p.allowedContentTypes = [.png]
        p.directoryURL = Settings.shared.saveFolder
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let dest = p.url {
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: url, to: dest)
        }
    }
}
