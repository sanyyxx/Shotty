import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import VisionKit

// Картинки для README: настоящие окна Shotty поверх стоковых обоев macOS.
// Запуск: scripts/make-screenshots.sh — он подменяет домашнюю папку, поэтому история и настройки тестовые.
//
// Окна рисуются на «виртуальный рабочий стол» V (экран MacBook Pro 16"), а не на настоящий экран.
// Стекло в офскрин-рендере не рисуется, поэтому оно подменено: размытые обои под окном + тонировка + блик.

let outDir = CommandLine.arguments[1]
let framesDir = CommandLine.arguments[2]
let wallpaperPath = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "/System/Library/Desktop Pictures/Sonoma.heic"

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
NSApp.appearance = NSAppearance(named: .darkAqua)

let d = UserDefaults.standard
d.set("en", forKey: "language")
d.set(true, forKey: "useSystemCombos")
d.set(true, forKey: "migratedFromLocalShotty")
NSApp.applicationIconImage = NSImage(contentsOfFile: "Icon/icon-1024.png")

let V = NSRect(x: 0, y: 0, width: 1728, height: 1117)
let real = NSScreen.main!.frame
let S: CGFloat = 2 // пикселей на точку при рендере

// MARK: - обои

func cgImage(_ path: String) -> CGImage {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(src, 0, nil)!
}

func fitted(_ img: CGImage, to size: CGSize) -> CGImage {
    let W = Int(size.width * S), H = Int(size.height * S)
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = max(CGFloat(W) / CGFloat(img.width), CGFloat(H) / CGFloat(img.height))
    let w = CGFloat(img.width) * k, h = CGFloat(img.height) * k
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: (CGFloat(W) - w) / 2, y: (CGFloat(H) - h) / 2, width: w, height: h))
    return ctx.makeImage()!
}

let wallCG = fitted(cgImage(wallpaperPath), to: V.size)
let wall = NSImage(cgImage: wallCG, size: V.size)
let wallBlur: NSImage = {
    let ci = CIImage(cgImage: wallCG).clampedToExtent()
        .applyingGaussianBlur(sigma: 40)
        .cropped(to: CGRect(x: 0, y: 0, width: wallCG.width, height: wallCG.height))
    return NSImage(cgImage: CIContext().createCGImage(ci, from: ci.extent)!, size: V.size)
}()

// MARK: - где окно стоит на виртуальном столе

var placers: [ObjectIdentifier: (NSWindow) -> NSPoint] = [:]

func place(_ w: NSWindow, at p: NSPoint) { placers[ObjectIdentifier(w)] = { _ in p } }
/// Окно, прижатое к правому нижнему углу экрана (история): сохраняем его отступы от угла.
func anchorBottomRight(_ w: NSWindow) {
    placers[ObjectIdentifier(w)] = { w in NSPoint(x: V.maxX - (real.maxX - w.frame.minX), y: w.frame.minY - real.minY) }
}
func vframe(_ w: NSWindow) -> NSRect {
    let o = placers[ObjectIdentifier(w)]?(w) ?? NSPoint(x: (V.midX - w.frame.width / 2).rounded(), y: (V.midY - w.frame.height / 2).rounded())
    return NSRect(origin: o, size: w.frame.size)
}

// MARK: - подменённое стекло

final class PreviewGlass: NSView {
    let radius: CGFloat
    init(radius: CGFloat) { self.radius = radius; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        guard let w = window else { return }
        let vf = vframe(w)
        let r = convert(bounds, to: nil).offsetBy(dx: vf.minX, dy: vf.minY)
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).addClip()
        wallBlur.draw(in: bounds, from: r, operation: .copy, fraction: 1)
        (dark ? NSColor(white: 0.1, alpha: 0.38) : NSColor(white: 1, alpha: 0.45)).setFill()
        bounds.fill()
        NSGradient(colors: [NSColor(white: 1, alpha: dark ? 0.09 : 0.25), NSColor(white: 1, alpha: 0)])!
            .draw(in: NSRect(x: 0, y: bounds.midY, width: bounds.width, height: bounds.height / 2), angle: -90)
        NSGraphicsContext.restoreGraphicsState()
        let rr = max(radius - 0.5, 0)
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: rr, yRadius: rr)
        edge.lineWidth = 1
        NSColor(white: 1, alpha: dark ? 0.2 : 0.6).setStroke()
        edge.stroke()
    }
}

glassOverride = { radius, content in
    let g = PreviewGlass(radius: radius)
    g.frame = content.frame
    content.frame = g.bounds
    content.autoresizingMask = [.width, .height]
    g.addSubview(content)
    return g
}

func allViews(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(allViews) }

/// Системные материалы окна (NSVisualEffectView) — подложить под их содержимое то же стекло.
func glassify(_ w: NSWindow) {
    guard let cv = w.contentView else { return }
    for e in allViews(cv).compactMap({ $0 as? NSVisualEffectView }) {
        let g = PreviewGlass(radius: e === cv ? windowCornerRadius(w) : (e.layer?.cornerRadius ?? 0))
        g.frame = e.bounds
        g.autoresizingMask = [.width, .height]
        e.addSubview(g, positioned: .below, relativeTo: e.subviews.first)
    }
}

// MARK: - рисование кадра

func snapshot(_ w: NSWindow) -> NSImage {
    let v = w.contentView!.superview ?? w.contentView!
    v.layoutSubtreeIfNeeded()
    allViews(v).forEach { $0.needsDisplay = true }
    v.display()
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    let img = NSImage(size: v.bounds.size)
    img.addRepresentation(rep)
    return img
}

func drawShadow(_ r: NSRect, _ radius: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow()
    sh.shadowColor = NSColor.black.withAlphaComponent(0.5)
    sh.shadowBlurRadius = 40
    sh.shadowOffset = NSSize(width: 0, height: -16)
    sh.set()
    NSColor.black.withAlphaComponent(0.3).setFill()
    NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()
}

/// Окно со своей тенью. shape — видимая часть окна (в его координатах), по умолчанию всё окно.
func drawWindow(_ w: NSWindow, shape: NSRect? = nil, radius: CGFloat? = nil, dx: CGFloat = 0, alpha: CGFloat = 1,
                shadow: Bool = true, image: NSImage? = nil) {
    let wf = vframe(w).offsetBy(dx: dx, dy: 0)
    let img = image ?? snapshot(w)
    let sr = (shape ?? NSRect(origin: .zero, size: wf.size)).offsetBy(dx: wf.minX, dy: wf.minY)
    let rad = radius ?? windowCornerRadius(w)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    if shadow { drawShadow(sr, rad) }
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: sr, xRadius: rad, yRadius: rad).addClip()
    img.draw(in: wf)
    NSGraphicsContext.restoreGraphicsState()
    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

func tinted(_ img: NSImage, _ color: NSColor) -> NSImage {
    NSImage(size: img.size, flipped: false) { r in
        img.draw(in: r)
        color.set()
        r.fill(using: .sourceAtop)
        return true
    }
}

func symbol(_ name: String, _ size: CGFloat) -> NSImage {
    tinted(NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: size, weight: .medium))!, .white)
}

let menuBarH: CGFloat = 34

/// Строка меню macOS. Возвращает рамку значка Shotty.
@discardableResult
func drawMenuBar(shottyOpen: Bool, draw: Bool = true) -> NSRect {
    let y = V.maxY - menuBarH
    let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.3); shadow.shadowBlurRadius = 3
    func attrs(_ weight: NSFont.Weight, _ size: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor.white, .shadow: shadow]
    }
    func t(_ s: String, _ x: CGFloat, _ weight: NSFont.Weight = .medium, size: CGFloat = 13.5) -> CGFloat {
        let a = attrs(weight, size)
        let sz = (s as NSString).size(withAttributes: a)
        if draw { (s as NSString).draw(at: NSPoint(x: x, y: y + (menuBarH - sz.height) / 2), withAttributes: a) }
        return sz.width
    }
    var x: CGFloat = 20
    x += t("\u{F8FF}", x, .regular, size: 16) + 22
    x += t("Finder", x, .bold) + 22
    for m in ["File", "Edit", "View", "Go", "Window", "Help"] { x += t(m, x) + 22 }

    let clock = "Fri Dec 18  9:41"
    var r = V.maxX - 18 - (clock as NSString).size(withAttributes: attrs(.medium, 13.5)).width
    _ = t(clock, r)
    for name in ["switch.2", "magnifyingglass", "wifi", "battery.100percent"] {
        let img = symbol(name, 14)
        r -= img.size.width + 20
        if draw { img.draw(in: NSRect(x: r, y: y + (menuBarH - img.size.height) / 2, width: img.size.width, height: img.size.height)) }
    }
    let icon = tinted(MenuBarIcon.image, .white)
    r -= icon.size.width + 24
    let iconRect = NSRect(x: r, y: y + (menuBarH - icon.size.height) / 2, width: icon.size.width, height: icon.size.height)
    if draw {
        if shottyOpen {
            NSColor(white: 1, alpha: 0.22).setFill()
            NSBezierPath(roundedRect: iconRect.insetBy(dx: -9, dy: -4), xRadius: 8, yRadius: 8).fill()
        }
        icon.draw(in: iconRect)
    }
    return iconRect
}

let cursorImage = NSCursor.arrow.image
func drawCursor(at p: NSPoint) {
    let hs = NSCursor.arrow.hotSpot
    cursorImage.draw(in: NSRect(x: p.x - hs.x, y: p.y - cursorImage.size.height + hs.y,
                                width: cursorImage.size.width, height: cursorImage.size.height))
}

/// Кадр: обои + body, обрезка до crop, уменьшение до width пикселей.
func frame(crop: NSRect, width: CGFloat, _ body: () -> Void) -> NSBitmapImageRep {
    let full = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(crop.width * S), pixelsHigh: Int(crop.height * S), bitsPerSample: 8,
                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    full.size = crop.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: full)
    let t = NSAffineTransform(); t.translateX(by: -crop.minX, yBy: -crop.minY); t.concat()
    wall.draw(in: V)
    body()
    NSGraphicsContext.restoreGraphicsState()

    let k = width / CGFloat(full.pixelsWide)
    let W = Int(width), H = Int((CGFloat(full.pixelsHigh) * k).rounded())
    let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
    NSGraphicsContext.current?.imageInterpolation = .high
    full.draw(in: NSRect(x: 0, y: 0, width: W, height: H))
    NSGraphicsContext.restoreGraphicsState()
    return out
}

func save(_ rep: NSBitmapImageRep, _ name: String) {
    let data = name.hasSuffix(".jpg")
        ? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88])!
        : rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: outDir + "/" + name))
    print("✓", name, rep.pixelsWide, "×", rep.pixelsHigh, "\(data.count / 1024) KB")
}

// MARK: - тестовая история (вместо личных снимков)

let hist = HistoryStore.shared.dir
let docURL = hist.appendingPathComponent("Screenshot 2026-12-18 at 10.15.31.png")
let chartURL = hist.appendingPathComponent("Screenshot 2026-12-18 at 09.58.44.png")

func renderPNG(_ size: NSSize, to url: URL, _ draw: (NSRect) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    _ = Capturer.writePNG(rep.cgImage!, to: url, scale: 2)
}

func text(_ s: String, _ p: NSPoint, _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = .black) {
    (s as NSString).draw(at: p, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
}

func drawChart(_ r: NSRect) {
    NSColor(white: 0.12, alpha: 1).setFill(); r.fill()
    text("Weekly downloads", NSPoint(x: 32, y: r.height - 56), 22, .bold, .white)
    text("+38% vs last week", NSPoint(x: 32, y: r.height - 82), 14, .medium, .systemGreen)
    let vals: [CGFloat] = [0.32, 0.45, 0.40, 0.58, 0.66, 0.74, 0.92]
    for (i, v) in vals.enumerated() {
        let b = NSRect(x: 40 + CGFloat(i) * 82, y: 40, width: 52, height: (r.height - 160) * v)
        NSGradient(colors: [NSColor.systemBlue, NSColor.systemTeal])!.draw(in: NSBezierPath(roundedRect: b, xRadius: 8, yRadius: 8), angle: 90)
    }
}

func makeHistory() {
    try? FileManager.default.removeItem(at: hist)
    try? FileManager.default.createDirectory(at: hist, withIntermediateDirectories: true)
    func pause() { Thread.sleep(forTimeInterval: 0.05) }

    let crop = CGRect(x: wallCG.width / 5, y: wallCG.height / 3, width: wallCG.width / 2, height: wallCG.height / 3)
    _ = Capturer.writePNG(wallCG.cropping(to: crop)!, to: hist.appendingPathComponent("Screenshot 2026-12-18 at 09.41.07.png"), scale: 2)
    pause()
    renderPNG(NSSize(width: 640, height: 400), to: chartURL, drawChart)
    pause()
    let gifURL = hist.appendingPathComponent("Recording 2026-12-18 at 10.02.19.gif")
    if let dest = CGImageDestinationCreateWithURL(gifURL as CFURL, UTType.gif.identifier as CFString, 2, nil) {
        for hue in [0.58, 0.75] as [CGFloat] {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 380, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGradient(colors: [NSColor(hue: hue, saturation: 0.7, brightness: 0.95, alpha: 1),
                                NSColor(hue: hue + 0.1, saturation: 0.8, brightness: 0.6, alpha: 1)])!
                .draw(in: NSRect(x: 0, y: 0, width: 600, height: 380), angle: -45)
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: 240, y: 130, width: 120, height: 120)).fill()
            NSGraphicsContext.restoreGraphicsState()
            CGImageDestinationAddImage(dest, rep.cgImage!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.5]] as CFDictionary)
        }
        CGImageDestinationFinalize(dest)
    }
    pause()
    renderPNG(NSSize(width: 760, height: 480), to: docURL) { r in
        NSColor.white.setFill(); r.fill()
        text("Q1 Launch Plan", NSPoint(x: 48, y: 400), 34, .bold)
        text("Updated Dec 18 · Product team", NSPoint(x: 50, y: 372), 15, .medium, .secondaryLabelColor)
        let lines = ["1.  Finish onboarding flow and empty states",
                     "2.  Record the demo video for the landing page",
                     "3.  Submit the build for notarization",
                     "4.  Announce on Product Hunt — Tuesday 9:00 AM"]
        for (i, l) in lines.enumerated() { text(l, NSPoint(x: 50, y: 300 - CGFloat(i) * 42), 19) }
        NSColor(white: 0.95, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 48, y: 44, width: 664, height: 64), xRadius: 10, yRadius: 10).fill()
        text("Staging token:  st_8f3a29c177deb0e4a91c55f2", NSPoint(x: 66, y: 64), 18, .medium, NSColor(white: 0.25, alpha: 1))
    }
    HistoryStore.shared.reload()
}

// MARK: - окна

func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }

func menuPanelWindow() -> NSWindow {
    let content = MenuPanel.shared.previewContent()
    let size = content.frame.size
    let g = makeGlass(cornerRadius: 22, content: content)
    g.frame = NSRect(origin: .zero, size: size)
    content.frame = g.bounds
    let w = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    w.isOpaque = false; w.backgroundColor = .clear
    w.contentView = g
    return w
}

/// Окно истории, рамка видимой карточки в нём и область наведения.
func historyCard() -> (NSWindow, NSRect, HoverView)? {
    for w in NSApp.windows where w.isVisible {
        if let hv = allViews(w.contentView!).compactMap({ $0 as? HoverView }).first {
            return (w, hv.convert(hv.bounds, to: nil), hv)
        }
    }
    return nil
}

/// Обычное окно приложения с картинкой — то, что «снимаем» в демо.
func appWindow(_ image: NSImage, title: String) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: image.size), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                     backing: .buffered, defer: false)
    w.title = title
    let iv = NSImageView(image: image)
    iv.imageScaling = .scaleAxesIndependently
    w.contentView = iv
    return w
}

// MARK: - сценарий

Task { @MainActor in
    makeHistory()
    await wait(0.4)

    // 1. Главный кадр: строка меню, меню Shotty под значком, раскрытая история в углу
    HistoryPanel.shared.show(autoHide: false)
    await wait(0.6)
    if let (_, _, hv) = historyCard() { hv.onEnter?() }
    await wait(1.0)
    let menu = menuPanelWindow()
    if let (hw, card, _) = historyCard() {
        anchorBottomRight(hw)
        let cardV = card.offsetBy(dx: vframe(hw).minX, dy: vframe(hw).minY)
        let icon = drawMenuBar(shottyOpen: true, draw: false)
        var mx = min(icon.midX - menu.frame.width / 2, V.maxX - 10 - menu.frame.width)
        let my = V.maxY - menuBarH - 6 - menu.frame.height
        if my < cardV.maxY + 16 { mx = min(mx, cardV.minX - 28 - menu.frame.width) }
        place(menu, at: NSPoint(x: mx.rounded(), y: my.rounded()))
        save(frame(crop: V, width: 2400) {
            drawWindow(hw, shape: card, radius: 22)
            drawWindow(menu, radius: 22)
            drawMenuBar(shottyOpen: true)
        }, "hero.jpg")
        // карточка прижата к углу экрана: сдвигаем кадр внутрь рабочего стола, чтобы не захватить пустоту за краем
        var hc = cardV.insetBy(dx: -56, dy: -56)
        hc.origin.x = min(max(hc.minX, V.minX), V.maxX - hc.width)
        hc.origin.y = min(max(hc.minY, V.minY), V.maxY - hc.height)
        save(frame(crop: hc, width: 760) {
            drawWindow(hw, shape: card, radius: 22)
        }, "history.jpg")
    }
    HistoryPanel.shared.hide()
    await wait(0.5)

    // 2. Редактор с пометками (координаты — в пикселях картинки, от левого нижнего угла)
    // (без активации приложения: иначе окно редактора снимается пустым)
    if let ed = EditorController(url: docURL) {
        ed.window.orderFrontRegardless()
        await wait(0.6)
        func px(_ v: CGFloat) -> CGFloat { v * 2 }
        ed.annotations = [
            Annotation(kind: .blur(CGRect(x: px(212), y: px(54), width: px(488), height: px(44))), color: .systemRed, width: 4),
            Annotation(kind: .rect(CGRect(x: px(38), y: px(206), width: px(566), height: px(44))), color: .systemRed, width: 4),
            Annotation(kind: .arrow(CGPoint(x: px(706), y: px(350)), CGPoint(x: px(614), y: px(240))), color: .systemRed, width: 4),
            Annotation(kind: .counter(CGPoint(x: px(712), y: px(378)), 1), color: .systemRed, width: 4),
        ]
        await wait(0.4)
        save(frame(crop: vframe(ed.window).insetBy(dx: -64, dy: -64), width: 1600) { drawWindow(ed.window) }, "editor.jpg")
        ed.window.orderOut(nil)
    }

    // 3. Просмотр с Live Text
    ViewerController.show(docURL)
    await wait(3.0)
    if let vw = NSApp.windows.first(where: { $0.isVisible && $0.windowController is ViewerController }) {
        vw.makeKeyAndOrderFront(nil)
        if let ov = allViews(vw.contentView!).compactMap({ $0 as? ImageAnalysisOverlayView }).first {
            ov.selectableItemsHighlighted = true
        }
        await wait(1.0)
        save(frame(crop: vframe(vw).insetBy(dx: -64, dy: -64), width: 1600) { drawWindow(vw) }, "viewer.jpg")
        vw.orderOut(nil)
    }

    // 4. Настройки
    SettingsWindowController.shared.show(tab: 0)
    await wait(0.8)
    if let sw = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) && !($0.windowController is ViewerController) }) {
        glassify(sw)
        // у рендера нет доступа к записи экрана — убираем предупреждение об этом, как у настроенного приложения
        let views = allViews(sw.contentView!)
        func label(_ t: String) -> NSView? { views.first { ($0 as? NSTextField)?.stringValue == t } }
        if let l = label(L("Нет доступа к записи экрана")) {
            var v: NSView? = l, best: NSView?
            while let cur = v, cur !== sw.contentView {
                if let st = cur.superview as? NSStackView, st.arrangedSubviews.contains(cur), cur.frame.height < 120 { best = cur }
                v = cur.superview
            }
            best?.isHidden = true
        }
        if let l = label(L("Нет доступа")) {
            var v: NSView? = l
            while let cur = v, !(cur is PreviewGlass) { v = cur.superview }
            (v ?? l).isHidden = true
        }
        SettingsWindowController.shared.show(tab: 0)
        await wait(0.8)
        save(frame(crop: vframe(sw).insetBy(dx: -64, dy: -64), width: 1100) { drawWindow(sw) }, "settings.jpg")
        sw.orderOut(nil)
    }

    // 5. Демо-GIF: выделил область → снимок в истории → навёл → перетащил на рабочий стол
    await demo()
    exit(0)
}

@MainActor func demo() async {
    let crop = NSRect(x: V.maxX - 1140, y: 0, width: 1140, height: 760)
    var n = 0
    func emit(_ rep: NSBitmapImageRep, _ seconds: Double) {
        let data = rep.representation(using: .png, properties: [:])!
        for _ in 0..<max(1, Int((seconds * 25).rounded())) {
            try! data.write(to: URL(fileURLWithPath: String(format: "%@/f%04d.png", framesDir, n))); n += 1
        }
    }
    func shot(_ seconds: Double, _ body: () -> Void) { emit(frame(crop: crop, width: 960, body), seconds) }
    func lerp(_ a: NSPoint, _ b: NSPoint, _ t: CGFloat) -> NSPoint {
        let e = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
        return NSPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e)
    }

    // окно «приложения» с графиком — рисуем один раз
    let chart = NSImage(size: NSSize(width: 640, height: 400), flipped: false) { r in drawChart(r); return true }
    let doc = appWindow(chart, title: "Analytics")
    doc.orderFrontRegardless()
    await wait(0.3)
    place(doc, at: NSPoint(x: crop.minX + 70, y: 190))
    let docV = vframe(doc)
    let docImg = snapshot(doc)
    doc.orderOut(nil)
    func drawDoc() { drawWindow(doc, image: docImg) }

    // выделение области поверх
    let sel = NSWindow(contentRect: NSRect(origin: .zero, size: V.size), styleMask: .borderless, backing: .buffered, defer: false)
    sel.isOpaque = false; sel.backgroundColor = .clear
    let sv = SelectionView(frame: NSRect(origin: .zero, size: V.size))
    sel.contentView = sv
    place(sel, at: .zero)
    let a = NSPoint(x: docV.minX + 16, y: docV.maxY - 44), b = NSPoint(x: docV.maxX - 16, y: docV.minY + 14)
    var cur = NSPoint(x: crop.midX + 120, y: crop.minY + 110)

    shot(0.8) { drawDoc(); drawCursor(at: cur) }
    for i in 1...10 { let p = lerp(cur, a, CGFloat(i) / 10); shot(0.04) { drawDoc(); drawCursor(at: p) } }
    for i in 0...16 {
        let p = lerp(a, b, CGFloat(i) / 16)
        sv.previewSelect(from: a, to: p)
        shot(i == 16 ? 0.5 : 0.05) { drawDoc(); drawWindow(sel, radius: 0, shadow: false); drawCursor(at: p) }
    }
    cur = b

    // снимок попал в историю — карточка выезжает справа
    let newURL = hist.appendingPathComponent("Screenshot 2026-12-18 at 10.21.06.png")
    try? FileManager.default.copyItem(at: chartURL, to: newURL)
    HistoryStore.shared.add(newURL)
    HistoryPanel.shared.show(autoHide: false)
    await wait(0.6)
    guard let (hw, _, hv) = historyCard() else { return }
    anchorBottomRight(hw)
    func drawHistory(_ radius: CGFloat, dx: CGFloat = 0, alpha: CGFloat = 1) {
        drawWindow(hw, shape: historyCard()!.1, radius: radius, dx: dx, alpha: alpha)
    }
    for i in 0...6 {
        let t = CGFloat(i) / 6
        shot(0.04) { drawDoc(); drawHistory(20, dx: 30 * (1 - t), alpha: t); drawCursor(at: cur) }
    }
    shot(0.9) { drawDoc(); drawHistory(20); drawCursor(at: cur) }

    // навёл — карточка раскрылась
    let cardV0 = historyCard()!.1.offsetBy(dx: vframe(hw).minX, dy: vframe(hw).minY)
    let over = NSPoint(x: cardV0.midX, y: cardV0.midY)
    for i in 1...10 { let p = lerp(cur, over, CGFloat(i) / 10); shot(0.04) { drawDoc(); drawHistory(20); drawCursor(at: p) } }
    cur = over
    hv.onEnter?()
    for _ in 0..<8 {
        await wait(0.04)
        shot(0.04) { drawDoc(); drawHistory(22); drawCursor(at: cur) }
    }
    await wait(0.4)
    shot(0.8) { drawDoc(); drawHistory(22); drawCursor(at: cur) }

    // перетащил новый снимок на рабочий стол
    let thumbs = allViews(hw.contentView!).filter { String(describing: type(of: $0)) == "ThumbView" }
    // самый свежий снимок — нижний в списке (ближе к углу)
    let cardNow = historyCard()!.1
    guard let tr = thumbs.map({ $0.convert($0.bounds, to: nil) }).filter({ cardNow.contains(NSPoint(x: $0.midX, y: $0.midY)) })
            .min(by: { $0.minY < $1.minY }) else { return }
    let trV = tr.offsetBy(dx: vframe(hw).minX, dy: vframe(hw).minY)
    let grab = NSPoint(x: trV.midX, y: trV.midY)
    for i in 1...8 { let p = lerp(cur, grab, CGFloat(i) / 8); shot(0.04) { drawDoc(); drawHistory(22); drawCursor(at: p) } }
    let thumb = NSImage(contentsOf: newURL)!
    let ts = NSSize(width: trV.width * 0.8, height: trV.width * 0.8 * thumb.size.height / thumb.size.width)
    let drop = NSPoint(x: crop.minX + 300, y: crop.minY + 96)
    for i in 0...16 {
        let p = lerp(grab, drop, CGFloat(i) / 16)
        shot(i == 16 ? 0.25 : 0.04) {
            drawDoc(); drawHistory(22)
            let r = NSRect(x: p.x - ts.width / 2, y: p.y - ts.height / 2, width: ts.width, height: ts.height)
            drawShadow(r, 8)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).addClip()
            thumb.draw(in: r, from: .zero, operation: .sourceOver, fraction: 0.9)
            NSGraphicsContext.restoreGraphicsState()
            drawCursor(at: p)
        }
    }
    // файл лёг на рабочий стол
    shot(1.8) {
        drawDoc(); drawHistory(22)
        // значок файла на рабочем столе — миниатюра в белой рамке, как в Finder
        let iw: CGFloat = 64, ih = iw * thumb.size.height / thumb.size.width
        let ir = NSRect(x: drop.x - iw / 2, y: drop.y - 22 + (64 - ih) / 2, width: iw, height: ih)
        drawShadow(ir, 2)
        NSColor.white.setFill(); ir.insetBy(dx: -2, dy: -2).fill()
        thumb.draw(in: ir)
        let para = NSMutableParagraphStyle(); para.alignment = .center
        let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.7); sh.shadowBlurRadius = 3
        ("Screenshot 2026-12-18\nat 10.21.06" as NSString).draw(in: NSRect(x: drop.x - 80, y: drop.y - 58, width: 160, height: 34),
            withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white, .paragraphStyle: para, .shadow: sh])
        drawCursor(at: NSPoint(x: drop.x + 46, y: drop.y + 34))
    }
    print("✓ demo frames", n)
}

app.run()
