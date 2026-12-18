import AppKit

// Генератор иконки Shotty: рисует иконку 1024×1024 по сетке macOS (плашка 824 pt).
// Вариант 3 («Синяя») — текущая иконка приложения. Пересобрать: scripts/make-icon.sh
// IconGenerator <1-3 | sheet> <out.png>

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func withState(_ f: () -> Void) { NSGraphicsContext.saveGraphicsState(); f(); NSGraphicsContext.restoreGraphicsState() }
func oval(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)) }
func outline(_ p: NSBezierPath, _ w: CGFloat) -> NSBezierPath {
    NSBezierPath(cgPath: p.cgPath.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10).normalized())
}

let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
let platePath = NSBezierPath(roundedRect: plate, xRadius: 186, yRadius: 186)

/// Плашка: ровный градиент, очень лёгкий верхний отблеск, тонкая кромка.
func plateBG(_ top: NSColor, _ bottom: NSColor, edgeAlpha: CGFloat = 0.22) {
    withState {
        let s = NSShadow(); s.shadowColor = NSColor.black.withAlphaComponent(0.28); s.shadowBlurRadius = 28; s.shadowOffset = NSSize(width: 0, height: -10); s.set()
        bottom.setFill(); platePath.fill()
    }
    withState {
        platePath.addClip()
        NSGradient(colors: [top, bottom])!.draw(in: plate, angle: -90)
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.12), NSColor.white.withAlphaComponent(0)])!
            .draw(in: NSRect(x: plate.minX, y: plate.midY, width: plate.width, height: plate.height / 2), angle: -90)
    }
    let e = NSBezierPath(roundedRect: plate.insetBy(dx: 1, dy: 1), xRadius: 185, yRadius: 185)
    e.lineWidth = 2
    NSColor.white.withAlphaComponent(edgeAlpha).setStroke(); e.stroke()
}

/// Знак с еле заметной тенью — объём без «глянца».
func mark(_ p: NSBezierPath, _ c: NSColor, shadowAlpha: CGFloat = 0.22) {
    withState {
        let s = NSShadow(); s.shadowColor = NSColor.black.withAlphaComponent(shadowAlpha); s.shadowBlurRadius = 18; s.shadowOffset = NSSize(width: 0, height: -6); s.set()
        c.setFill(); p.fill()
    }
}

func corners(_ r: NSRect, len L: CGFloat) -> NSBezierPath {
    let p = NSBezierPath()
    for (x, y, dx, dy) in [(r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0), (r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0)] {
        p.move(to: NSPoint(x: x, y: y + CGFloat(dy) * L)); p.line(to: NSPoint(x: x, y: y)); p.line(to: NSPoint(x: x + CGFloat(dx) * L, y: y))
    }
    return p
}

// 1. Графит: белые уголки + коралловая точка
func graphite() {
    plateBG(rgb(0x3A3D45), rgb(0x16181D))
    mark(outline(corners(NSRect(x: 286, y: 286, width: 452, height: 452), len: 128), 54), rgb(0xF5F6F8), shadowAlpha: 0.35)
    mark(oval(512, 512, 54), rgb(0xFF6A55), shadowAlpha: 0.3)
}

// 2. Светлая: синее выделение с ручками
func light() {
    plateBG(rgb(0xFFFFFF), rgb(0xE6EAF2), edgeAlpha: 0.9)
    let blue = rgb(0x2F6BFF)
    let r = NSRect(x: 292, y: 322, width: 440, height: 380)
    mark(outline(NSBezierPath(roundedRect: r, xRadius: 36, yRadius: 36), 34), blue, shadowAlpha: 0.12)
    for (x, y) in [(r.minX, r.minY), (r.maxX, r.minY), (r.minX, r.maxY), (r.maxX, r.maxY)] {
        let h = NSBezierPath(roundedRect: NSRect(x: x - 34, y: y - 34, width: 68, height: 68), xRadius: 18, yRadius: 18)
        mark(h, .white, shadowAlpha: 0.15)
        blue.setStroke(); h.lineWidth = 14; h.stroke()
    }
}

// 3. Синяя: белый затвор
func blue() {
    plateBG(rgb(0x4D8DFF), rgb(0x2552D9))
    let ring = NSBezierPath(ovalIn: NSRect(x: 512 - 220, y: 512 - 220, width: 440, height: 440))
    mark(outline(ring, 44), .white, shadowAlpha: 0.25)
    mark(oval(512, 512, 150), .white, shadowAlpha: 0.25)
}

let variants: [(String, () -> Void)] = [("1 · Графит", graphite), ("2 · Светлая", light), ("3 · Синяя", blue)]

func render(_ size: NSSize, _ draw: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let args = CommandLine.arguments
let rep: NSBitmapImageRep
if args[1] == "sheet" {
    let cell: CGFloat = 520, labelH: CGFloat = 70
    rep = render(NSSize(width: cell * 3, height: cell + labelH)) {
        rgb(0x1C1C1E).setFill(); NSRect(x: 0, y: 0, width: cell * 3, height: cell + labelH).fill()
        for (i, v) in variants.enumerated() {
            withState {
                let t = NSAffineTransform(); t.translateX(by: CGFloat(i) * cell + 10, yBy: labelH); t.scale(by: (cell - 20) / 1024); t.concat()
                v.1()
            }
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: NSColor.white]
            let sz = (v.0 as NSString).size(withAttributes: a)
            (v.0 as NSString).draw(at: NSPoint(x: CGFloat(i) * cell + (cell - sz.width) / 2, y: 22), withAttributes: a)
        }
    }
} else {
    rep = render(NSSize(width: 1024, height: 1024)) { variants[Int(args[1])! - 1].1() }
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("ok")
