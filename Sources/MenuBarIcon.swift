import AppKit

/// Значок для строки меню в стиле иконки приложения: кольцо затвора и точка. Шаблонный — сам красится под тему.
enum MenuBarIcon {
    static let image: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { r in
            NSColor.black.set()
            let ring = NSBezierPath(ovalIn: r.insetBy(dx: 1.75, dy: 1.75))
            ring.lineWidth = 1.9
            ring.stroke()
            NSBezierPath(ovalIn: r.insetBy(dx: 5.4, dy: 5.4)).fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Shotty"
        return img
    }()
}
