import AppKit
import CoreImage

// MARK: - Модель

enum Tool: Int, CaseIterable {
    case arrow, rect, highlight, blur, pen, text, counter

    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .highlight: return "highlighter"
        case .blur: return "square.grid.3x3.fill"
        case .pen: return "pencil.tip"
        case .text: return "textformat"
        case .counter: return "1.circle"
        }
    }
    var title: String {
        switch self {
        case .arrow: return L("Стрелка (A)")
        case .rect: return L("Рамка (R)")
        case .highlight: return L("Маркер (H)")
        case .blur: return L("Размытие (B)")
        case .pen: return L("Карандаш (P)")
        case .text: return L("Текст (T)")
        case .counter: return L("Номер шага (N)")
        }
    }
    var key: String {
        switch self {
        case .arrow: return "a"
        case .rect: return "r"
        case .highlight: return "h"
        case .blur: return "b"
        case .pen: return "p"
        case .text: return "t"
        case .counter: return "n"
        }
    }
}

struct Annotation {
    enum Kind {
        case arrow(CGPoint, CGPoint)
        case rect(CGRect)
        case highlight(CGRect)
        case blur(CGRect)
        case pen([CGPoint])
        case text(CGPoint, String)   // точка — левый верхний угол текста
        case counter(CGPoint, Int)
    }
    var kind: Kind
    var color: NSColor
    var width: CGFloat // толщина в «пунктах», умножается на масштаб картинки
}

func rectFrom(_ a: CGPoint, _ b: CGPoint) -> CGRect {
    CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
}

// MARK: - Отрисовка (одна и та же для экрана и для итоговой картинки, всё в пикселях картинки)

final class AnnotationRenderer {
    let base: CGImage
    let blurred: CGImage
    let s: CGFloat // пикселей на пункт (2 на Retina)
    var size: CGSize { CGSize(width: base.width, height: base.height) }

    init(base: CGImage, scale: CGFloat) {
        self.base = base
        s = scale
        let ci = CIImage(cgImage: base)
        let px = ci.clampedToExtent()
            .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: 12 * scale, kCIInputCenterKey: CIVector(x: 0, y: 0)])
            .applyingGaussianBlur(sigma: 3 * scale)
            .cropped(to: ci.extent)
        blurred = CIContext().createCGImage(px, from: ci.extent) ?? base
    }

    static func textAttributes(color: NSColor, width: CGFloat, scale: CGFloat) -> [NSAttributedString.Key: Any] {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowBlurRadius = 3 * scale
        shadow.shadowOffset = NSSize(width: 0, height: -1 * scale)
        return [.font: NSFont.systemFont(ofSize: (12 + width * 3) * scale, weight: .bold),
                .foregroundColor: color, .shadow: shadow]
    }

    func drawBase(_ ctx: CGContext) {
        ctx.interpolationQuality = .high
        ctx.draw(base, in: CGRect(origin: .zero, size: size))
    }

    func draw(_ a: Annotation, in ctx: CGContext) {
        let w = a.width * s
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(a.color.cgColor)
        ctx.setFillColor(a.color.cgColor)
        let shadow = { ctx.setShadow(offset: CGSize(width: 0, height: -1 * self.s), blur: 3 * self.s,
                                     color: NSColor.black.withAlphaComponent(0.35).cgColor) }

        switch a.kind {
        case let .arrow(from, to):
            let dx = to.x - from.x, dy = to.y - from.y
            let len = max(hypot(dx, dy), 0.001)
            let ux = dx / len, uy = dy / len
            let head = min(max(w * 4.2, 14 * s), len * 0.8)
            let baseP = CGPoint(x: to.x - ux * head * 0.85, y: to.y - uy * head * 0.85)
            shadow()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.setLineWidth(w)
            ctx.move(to: from); ctx.addLine(to: baseP); ctx.strokePath()
            let px = -uy * head * 0.55, py = ux * head * 0.55
            let back = CGPoint(x: to.x - ux * head, y: to.y - uy * head)
            ctx.move(to: to)
            ctx.addLine(to: CGPoint(x: back.x + px, y: back.y + py))
            ctx.addLine(to: CGPoint(x: back.x - px, y: back.y - py))
            ctx.closePath(); ctx.fillPath()
            ctx.endTransparencyLayer()

        case let .rect(r):
            shadow()
            ctx.setLineWidth(w)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 3 * s, cornerHeight: 3 * s, transform: nil))
            ctx.strokePath()

        case let .highlight(r):
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(a.color.withAlphaComponent(0.45).cgColor)
            ctx.fill(r)

        case let .blur(r):
            ctx.clip(to: r)
            ctx.draw(blurred, in: CGRect(origin: .zero, size: size))

        case let .pen(pts):
            guard pts.count > 1 else { return }
            shadow()
            ctx.setLineWidth(w)
            ctx.move(to: pts[0])
            for i in 1..<pts.count {
                let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
                ctx.addQuadCurve(to: mid, control: pts[i - 1])
            }
            ctx.addLine(to: pts.last!)
            ctx.strokePath()

        case let .text(p, str):
            let attrs = Self.textAttributes(color: a.color, width: a.width, scale: s)
            let ns = str as NSString
            let sz = ns.size(withAttributes: attrs)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ns.draw(at: CGPoint(x: p.x, y: p.y - sz.height), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()

        case let .counter(c, n):
            let r = (11 + a.width * 2) * s
            shadow()
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            ctx.setShadow(offset: .zero, blur: 0)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.5 * s)
            ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            let fg: NSColor = a.color.isLight ? .black : .white
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: r * 1.1, weight: .bold), .foregroundColor: fg]
            let ns = "\(n)" as NSString
            let sz = ns.size(withAttributes: attrs)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ns.draw(at: CGPoint(x: c.x - sz.width / 2, y: c.y - sz.height / 2), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    func render(_ list: [Annotation]) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        drawBase(ctx)
        list.forEach { draw($0, in: ctx) }
        return ctx.makeImage()
    }
}

extension NSColor {
    var isLight: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.7
    }
}

// MARK: - Холст

final class CanvasView: NSView, NSTextFieldDelegate {
    weak var editor: EditorController?
    private var start: CGPoint?
    private var textField: NSTextField?
    private var textPoint: CGPoint = .zero

    /// Место снизу под стеклянную панель кнопок.
    var bottomInset: CGFloat = 68
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(imageRect, cursor: .crosshair) }

    var imageRect: NSRect {
        guard let r = editor?.renderer else { return .zero }
        let pad: CGFloat = 16
        var avail = bounds.insetBy(dx: pad, dy: 0)
        avail.origin.y += bottomInset; avail.size.height -= bottomInset + 6
        let ptSize = CGSize(width: r.size.width / r.s, height: r.size.height / r.s)
        let k = min(1, avail.width / ptSize.width, avail.height / ptSize.height)
        let w = ptSize.width * k, h = ptSize.height * k
        return NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h).integral
    }
    private var k: CGFloat { guard let r = editor?.renderer else { return 1 }; return imageRect.width / r.size.width }

    func toImage(_ p: NSPoint) -> CGPoint {
        let ir = imageRect
        return CGPoint(x: (p.x - ir.minX) / k, y: (p.y - ir.minY) / k)
    }
    func toView(_ p: CGPoint) -> NSPoint {
        let ir = imageRect
        return NSPoint(x: ir.minX + p.x * k, y: ir.minY + p.y * k)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ed = editor, let r = ed.renderer, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let ir = imageRect
        let rounded = CGPath(roundedRect: ir, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 14, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.addPath(rounded); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(rounded); ctx.clip()
        ctx.translateBy(x: ir.minX, y: ir.minY)
        ctx.scaleBy(x: k, y: k)
        r.drawBase(ctx)
        for a in ed.annotations { r.draw(a, in: ctx) }
        if let c = ed.current { r.draw(c, in: ctx) }
        ctx.restoreGState()
    }

    // MARK: мышь

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let ed = editor else { return }
        commitText()
        let p = toImage(convert(event.locationInWindow, from: nil))
        start = p
        switch ed.tool {
        case .text:
            beginText(at: convert(event.locationInWindow, from: nil)); start = nil
        case .counter:
            ed.add(Annotation(kind: .counter(p, ed.nextCounter), color: ed.color, width: ed.width)); start = nil
        case .pen:
            ed.current = Annotation(kind: .pen([p]), color: ed.color, width: ed.width)
        default:
            ed.current = nil
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let ed = editor, let s = start else { return }
        var p = toImage(convert(event.locationInWindow, from: nil))
        let shift = event.modifierFlags.contains(.shift)
        switch ed.tool {
        case .arrow:
            if shift { p = snap45(from: s, to: p) }
            ed.current = Annotation(kind: .arrow(s, p), color: ed.color, width: ed.width)
        case .rect:
            ed.current = Annotation(kind: .rect(square(s, p, shift)), color: ed.color, width: ed.width)
        case .highlight:
            ed.current = Annotation(kind: .highlight(square(s, p, shift)), color: ed.color, width: ed.width)
        case .blur:
            ed.current = Annotation(kind: .blur(square(s, p, shift)), color: ed.color, width: ed.width)
        case .pen:
            if case var .pen(pts) = ed.current?.kind { pts.append(p); ed.current?.kind = .pen(pts) }
        default: break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let ed = editor, let c = ed.current else { start = nil; return }
        ed.current = nil
        start = nil
        let minSize = 4 * (ed.renderer?.s ?? 1)
        switch c.kind {
        case let .arrow(a, b): if hypot(a.x - b.x, a.y - b.y) >= minSize { ed.add(c) }
        case let .rect(r), let .highlight(r), let .blur(r): if r.width >= minSize && r.height >= minSize { ed.add(c) }
        case let .pen(pts): if pts.count > 1 { ed.add(c) }
        default: ed.add(c)
        }
        needsDisplay = true
    }

    private func square(_ a: CGPoint, _ b: CGPoint, _ on: Bool) -> CGRect {
        guard on else { return rectFrom(a, b) }
        let d = max(abs(b.x - a.x), abs(b.y - a.y))
        return rectFrom(a, CGPoint(x: a.x + (b.x >= a.x ? d : -d), y: a.y + (b.y >= a.y ? d : -d)))
    }
    private func snap45(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let ang = atan2(b.y - a.y, b.x - a.x)
        let snapped = (ang / (.pi / 4)).rounded() * (.pi / 4)
        let len = hypot(b.x - a.x, b.y - a.y)
        return CGPoint(x: a.x + cos(snapped) * len, y: a.y + sin(snapped) * len)
    }

    // MARK: текст

    private func beginText(at viewPoint: NSPoint) {
        guard let ed = editor, let r = ed.renderer else { return }
        textPoint = toImage(viewPoint)
        let attrs = AnnotationRenderer.textAttributes(color: ed.color, width: ed.width, scale: r.s * k)
        let font = attrs[.font] as! NSFont
        let h = font.boundingRectForFont.height + 6
        let f = NSTextField(frame: NSRect(x: viewPoint.x - 3, y: viewPoint.y - h + 3, width: 280, height: h))
        f.font = font
        f.textColor = ed.color
        f.drawsBackground = true
        f.backgroundColor = NSColor.black.withAlphaComponent(0.25)
        f.isBordered = false
        f.focusRingType = .none
        f.placeholderString = L("Текст…")
        f.delegate = self
        f.target = self
        f.action = #selector(textEntered)
        addSubview(f)
        window?.makeFirstResponder(f)
        textField = f
    }

    @objc private func textEntered() { commitText(); window?.makeFirstResponder(self) }

    func controlTextDidChange(_ obj: Notification) {
        guard let f = textField else { return }
        f.frame.size.width = max(280, f.attributedStringValue.size().width + 30)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            textField?.removeFromSuperview(); textField = nil; window?.makeFirstResponder(self); return true
        }
        return false
    }

    func commitText() {
        guard let f = textField, let ed = editor else { return }
        textField = nil
        let s = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        f.removeFromSuperview()
        if !s.isEmpty { ed.add(Annotation(kind: .text(textPoint, s), color: ed.color, width: ed.width)) }
    }

    // MARK: клавиатура

    override func keyDown(with event: NSEvent) {
        guard let ed = editor else { return }
        let ch = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.isEmpty || flags == .shift {
            if let t = Tool.allCases.first(where: { $0.key == ch }) { ed.select(tool: t); return }
            switch event.keyCode {
            case 36, 76: ed.done(); return                // Enter
            case 53: ed.window.performClose(nil); return  // Esc
            case 51, 117: ed.undo(); return               // ⌫
            default: break
            }
        }
        super.keyDown(with: event)
    }
}

// MARK: - Окно редактора

final class SwatchButton: NSButton {
    let swatch: NSColor
    var selected = false { didSet { needsDisplay = true } }
    init(color: NSColor, target: AnyObject, action: Selector) {
        swatch = color
        super.init(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        self.target = target; self.action = action
        isBordered = false; title = ""
        widthAnchor.constraint(equalToConstant: 22).isActive = true
        heightAnchor.constraint(equalToConstant: 22).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 3, dy: 3)
        swatch.setFill(); NSBezierPath(ovalIn: r).fill()
        NSColor.white.withAlphaComponent(0.5).setStroke()
        let b = NSBezierPath(ovalIn: r); b.lineWidth = 1; b.stroke()
        if selected {
            NSColor.controlAccentColor.setStroke()
            let p = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)); p.lineWidth = 2; p.stroke()
        }
    }
}

final class EditorController: NSObject, NSWindowDelegate {
    private static var open: [EditorController] = []

    let url: URL
    let window: NSWindow
    private(set) var renderer: AnnotationRenderer?
    private let canvas = CanvasView()
    var annotations: [Annotation] = [] { didSet { window.isDocumentEdited = !annotations.isEmpty } }
    var current: Annotation?
    private var redoStack: [Annotation] = []
    private(set) var tool: Tool = .arrow
    private(set) var color: NSColor = .systemRed
    private(set) var width: CGFloat = 4
    private var toolControl: NSSegmentedControl!
    private var swatches: [SwatchButton] = []
    private var saved = false

    var nextCounter: Int {
        annotations.filter { if case .counter = $0.kind { return true }; return false }.count + 1
    }

    static func open(_ url: URL) {
        if url.pathExtension.lowercased() != "png" { NSWorkspace.shared.open(url); return }
        if let e = open.first(where: { $0.url == url }) { e.window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        guard let e = EditorController(url: url) else { Toast.show(L("Не удалось открыть картинку")); return }
        open.append(e)
        HistoryPanel.shared.hide()
        SettingsWindowController.shared.dismiss()
        NSApp.activate(ignoringOtherApps: true)
        e.window.makeKeyAndOrderFront(nil)
        e.window.makeFirstResponder(e.canvas)
    }

    init?(url: URL) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        var scale: CGFloat = NSScreen.main?.backingScaleFactor ?? 2
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let dpi = props[kCGImagePropertyDPIWidth] as? Double, dpi > 0 { scale = CGFloat(dpi / 72) }
        self.url = url
        let ptSize = CGSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale)
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let toolbarH: CGFloat = 58
        let w = min(max(ptSize.width + 32, 780), vf.width * 0.9)
        let h = min(max(ptSize.height + toolbarH + 74, 440), vf.height * 0.9)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        renderer = AnnotationRenderer(base: img, scale: scale)
        window.title = L("Редактор — ") + url.deletingPathExtension().lastPathComponent
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 780, height: 380)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Пустая панель инструментов: macOS 26 тогда даёт крупное скругление окна и ставит кнопки окна с отступом.
        let glassBar = NSToolbar(identifier: "shotty.glass")
        glassBar.showsBaselineSeparator = false
        window.toolbar = glassBar
        window.toolbarStyle = .unified
        window.isOpaque = false
        window.backgroundColor = .clear
        window.center()
        buildUI(toolbarH: toolbarH)
    }

    private func buildUI(toolbarH: CGFloat) {
        let root = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        root.autoresizingMask = [.width, .height]

        // --- верхняя капсула: инструменты · цвета · толщина (в строке заголовка, справа от кнопок окна)
        toolControl = NSSegmentedControl(images: Tool.allCases.map { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: $0.title)! },
                                         trackingMode: .selectOne, target: self, action: #selector(toolChanged(_:)))
        for t in Tool.allCases { toolControl.setToolTip(t.title, forSegment: t.rawValue) }
        toolControl.selectedSegment = tool.rawValue
        toolControl.segmentStyle = .automatic

        let colors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple, .black, .white]
        let colorStack = NSStackView()
        colorStack.spacing = 2
        for c in colors {
            let b = SwatchButton(color: c, target: self, action: #selector(colorPicked(_:)))
            b.selected = c == color
            swatches.append(b)
            colorStack.addArrangedSubview(b)
        }

        let widthControl = NSSegmentedControl(labels: ["S", "M", "L"], trackingMode: .selectOne, target: self, action: #selector(widthChanged(_:)))
        widthControl.selectedSegment = 1
        widthControl.setToolTip(L("Толщина линий и размер текста"), forSegment: 0)

        func sep() -> NSView {
            let v = NSBox(); v.boxType = .separator
            v.translatesAutoresizingMaskIntoConstraints = false
            v.heightAnchor.constraint(equalToConstant: 20).isActive = true
            return v
        }
        let top = NSStackView(views: [toolControl, sep(), colorStack, sep(), widthControl])
        top.spacing = 12
        top.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        let topSize = NSSize(width: top.fittingSize.width, height: 40)
        top.frame.size = topSize
        let topGlass = makeGlass(cornerRadius: 20, content: top)
        topGlass.frame = NSRect(x: (root.bounds.width - topSize.width) / 2, y: root.bounds.height - topSize.height - 6,
                                width: topSize.width, height: topSize.height)
        top.frame = topGlass.bounds; top.autoresizingMask = [.width, .height]
        topGlass.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]

        // --- нижняя капсула: отмена/повтор · копировать · готово
        func plain(_ title: String?, _ symbol: String, _ tip: String, _ sel: Selector) -> NSButton {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!.withSymbolConfiguration(cfg)!
            let b = title.map { NSButton(title: $0, image: img, target: self, action: sel) } ?? NSButton(image: img, target: self, action: sel)
            b.imagePosition = title == nil ? .imageOnly : .imageLeading
            b.isBordered = false
            b.font = .systemFont(ofSize: 13, weight: .medium)
            b.contentTintColor = .labelColor
            b.toolTip = tip
            return b
        }
        let undo = plain(nil, "arrow.uturn.backward", L("Отменить (⌘Z)"), #selector(undoAction))
        let redo = plain(nil, "arrow.uturn.forward", L("Повторить (⇧⌘Z)"), #selector(redoAction))
        let copy = plain(L("Копировать"), "doc.on.doc", L("Скопировать результат (⌘C)"), #selector(copyAction))
        let done = NSButton(title: L("Готово"), target: self, action: #selector(doneAction))
        done.keyEquivalent = "\r"
        done.toolTip = L("Сохранить в историю и скопировать (Enter)")
        if #available(macOS 26.0, *) { done.bezelStyle = .glass; done.bezelColor = .controlAccentColor } else { done.bezelStyle = .rounded }
        done.controlSize = .large

        let bottom = NSStackView(views: [undo, redo, sep(), copy, done])
        bottom.spacing = 16
        bottom.edgeInsets = NSEdgeInsets(top: 0, left: 18, bottom: 0, right: 5)
        let bottomSize = NSSize(width: bottom.fittingSize.width, height: 42)
        bottom.frame.size = bottomSize
        let bottomGlass = makeGlass(cornerRadius: 21, content: bottom)
        bottomGlass.frame = NSRect(x: (root.bounds.width - bottomSize.width) / 2, y: 13, width: bottomSize.width, height: bottomSize.height)
        bottom.frame = bottomGlass.bounds; bottom.autoresizingMask = [.width, .height]
        bottomGlass.autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]

        // холст — всё, что ниже строки заголовка; верх оставляем свободным, чтобы окно можно было таскать
        canvas.frame = NSRect(x: 0, y: 0, width: root.bounds.width, height: root.bounds.height - toolbarH)
        canvas.autoresizingMask = [.width, .height]
        canvas.editor = self

        root.addSubview(canvas)
        root.addSubview(topGlass)
        root.addSubview(bottomGlass)
        let glass = makeGlass(cornerRadius: windowCornerRadius(window), content: root)
        window.contentView = glass
        root.frame = glass.bounds
        window.minSize = NSSize(width: max(780, topSize.width + 180), height: 380)

        // ⌘Z / ⇧⌘Z / ⌘C / ⌘S — через локальный монитор (у приложения нет обычного меню «Правка»).
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.window else { return e }
            let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let ch = e.charactersIgnoringModifiers?.lowercased()
            if self.window.firstResponder is NSTextView { return e } // идёт ввод текста
            switch (f, ch) {
            case ([.command], "z"): self.undo(); return nil
            case ([.command, .shift], "z"): self.redo(); return nil
            case ([.command], "c"): self.copyResult(); return nil
            case ([.command], "s"): self.save(); return nil
            case ([.command], "w"): self.window.performClose(nil); return nil
            default: return e
            }
        }
    }
    private var monitor: Any?

    // MARK: действия

    func add(_ a: Annotation) { annotations.append(a); redoStack = []; canvas.needsDisplay = true }
    func undo() { canvas.commitText(); if let a = annotations.popLast() { redoStack.append(a) }; canvas.needsDisplay = true }
    func redo() { if let a = redoStack.popLast() { annotations.append(a) }; canvas.needsDisplay = true }

    func select(tool t: Tool) { canvas.commitText(); tool = t; toolControl.selectedSegment = t.rawValue }

    @objc private func toolChanged(_ s: NSSegmentedControl) { select(tool: Tool(rawValue: s.selectedSegment) ?? .arrow); window.makeFirstResponder(canvas) }
    @objc private func colorPicked(_ b: SwatchButton) {
        color = b.swatch
        swatches.forEach { $0.selected = $0 === b }
        if tool == .blur { select(tool: .arrow) }
        window.makeFirstResponder(canvas)
    }
    @objc private func widthChanged(_ s: NSSegmentedControl) { width = [2.5, 4, 7][s.selectedSegment]; window.makeFirstResponder(canvas) }
    @objc private func undoAction() { undo() }
    @objc private func redoAction() { redo() }
    @objc private func copyAction() { copyResult() }
    @objc private func doneAction() { done() }

    private func renderToFile() -> Bool {
        canvas.commitText()
        guard let r = renderer, let img = r.render(annotations) else { return false }
        return Capturer.writePNG(img, to: url, scale: r.s)
    }

    func copyResult() {
        canvas.commitText()
        guard let r = renderer, let img = r.render(annotations) else { return }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("shotty-edit.png")
        if Capturer.writePNG(img, to: tmp, scale: r.s) { Clipboard.copyImage(at: tmp); Toast.show(L("Скопировано")) }
    }

    @discardableResult
    func save() -> Bool {
        guard renderToFile() else { Toast.show(L("Не удалось сохранить")); return false }
        saved = true
        window.isDocumentEdited = false
        HistoryStore.shared.add(url)
        return true
    }

    func done() {
        guard save() else { return }
        if Settings.shared.copyToClipboard { Clipboard.copyImage(at: url); Toast.show(L("Сохранено и скопировано")) }
        else { Toast.show(L("Сохранено")) }
        close()
    }

    private func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        window.delegate = nil
        window.close()
        EditorController.open.removeAll { $0 === self }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        canvas.commitText()
        if window.isDocumentEdited {
            let a = NSAlert()
            a.messageText = L("Сохранить изменения?")
            a.informativeText = L("Пометки будут наложены на скриншот в истории.")
            a.addButton(withTitle: L("Сохранить"))
            a.addButton(withTitle: L("Не сохранять"))
            a.addButton(withTitle: L("Отмена"))
            switch a.runModal() {
            case .alertFirstButtonReturn: guard save() else { return false }
            case .alertSecondButtonReturn: break
            default: return false
            }
        }
        close()
        return false
    }
}
