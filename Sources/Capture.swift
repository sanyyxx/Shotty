import AppKit
import UniformTypeIdentifiers

enum CaptureMode { case region, window, fullscreen }

/// Хранилище истории: ~/Library/Application Support/Shotty/History
final class HistoryStore {
    static let shared = HistoryStore()
    let dir: URL
    private(set) var items: [URL] = []
    var onChange: (() -> Void)?

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("Shotty/History", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey])) ?? []
        items = files.filter { ["png", "gif", "mp4"].contains($0.pathExtension.lowercased()) }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return da > db
            }
        trim()
        ThumbCache.warm(items)
    }

    func newFileURL(prefix: String = L("Скриншот"), ext: String = "png") -> URL {
        let f = DateFormatter()
        f.dateFormat = L("yyyy-MM-dd 'в' HH.mm.ss")
        var url = dir.appendingPathComponent("\(prefix) \(f.string(from: Date())).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(prefix) \(f.string(from: Date())) (\(n)).\(ext)"); n += 1
        }
        return url
    }

    func add(_ url: URL) {
        items.removeAll { $0 == url }
        items.insert(url, at: 0)
        trim()
        ThumbCache.warm(items)
        onChange?()
    }

    func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        items.removeAll { $0 == url }
        onChange?()
    }

    func clear() {
        items.forEach { try? FileManager.default.removeItem(at: $0) }
        items = []
        onChange?()
    }

    private func trim() {
        let limit = Settings.shared.historyLimit
        while items.count > limit {
            let u = items.removeLast()
            try? FileManager.default.removeItem(at: u)
        }
    }
}

enum Clipboard {
    static func copyImage(at url: URL) {
        if url.pathExtension.lowercased() == "mp4" {
            // Видео — только файлом (в Telegram/Slack/Finder вставляется как файл).
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([url as NSURL])
            return
        }
        guard let data = try? Data(contentsOf: url) else { return }
        if url.pathExtension.lowercased() == "gif" {
            // GIF кладём файлом + gif-данными, иначе анимация теряется.
            let pb = NSPasteboard.general
            pb.clearContents()
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .fileURL)
            item.setData(data, forType: NSPasteboard.PasteboardType("com.compuserve.gif"))
            pb.writeObjects([item])
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setData(data, forType: .png)
        if let img = NSImage(data: data), let tiff = img.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        pb.writeObjects([item])
    }

    static func copyText(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }
}

enum Capturer {
    private static var busy = false

    /// Снимок через системный screencapture (родное выделение, пробел переключает на окно, Esc отмена).
    static func capture(_ mode: CaptureMode) {
        guard !busy else { Log.w("busy, skip"); return }
        if !Permission.granted { Log.w("preflight=false, пробую всё равно") }
        let url = HistoryStore.shared.newFileURL()
        var args: [String] = []
        if !Settings.shared.playSound { args.append("-x") }
        switch mode {
        case .region:
            args += ["-i"]
        case .window:
            args += ["-i", "-W"]
            if !Settings.shared.windowShadow { args.append("-o") }
        case .fullscreen:
            args += ["-D", "\(displayIndexUnderMouse())"]
        }
        args.append(url.path)
        run(args) {
            guard FileManager.default.fileExists(atPath: url.path) else { return } // отменили
            finish(url)
        }
    }

    /// Интерактивный выбор области во временный файл (для OCR).
    static func captureTemp(_ done: @escaping (URL?) -> Void) {
        guard !busy else { Log.w("busy, skip"); return }
        if !Permission.granted { Log.w("preflight=false, пробую всё равно") }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shotty-ocr-\(UUID().uuidString).png")
        run(["-i", "-s", "-x", url.path]) {
            done(FileManager.default.fileExists(atPath: url.path) ? url : nil)
        }
    }

    static func run(_ args: [String], completion: @escaping () -> Void) {
        busy = true
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = args
        Log.w("screencapture \(args.joined(separator: " "))")
        p.terminationHandler = { proc in
            Log.w("screencapture exit=\(proc.terminationStatus)")
            DispatchQueue.main.async { busy = false; completion() }
        }
        do { try p.run() } catch { busy = false; Log.w("screencapture failed: \(error)") }
    }

    /// Общая пост-обработка: буфер, копия в папку, история, панель.
    static func finish(_ url: URL, toast: String? = nil) {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? -1
        Log.w("saved \(url.lastPathComponent) bytes=\(size)")
        let s = Settings.shared
        if s.copyToClipboard { Clipboard.copyImage(at: url) }
        if s.saveToFolder {
            let dest = uniqueURL(in: s.saveFolder, name: url.lastPathComponent)
            try? FileManager.default.copyItem(at: url, to: dest)
        }
        HistoryStore.shared.add(url)
        if s.openEditorAfterCapture && url.pathExtension.lowercased() == "png" {
            EditorController.open(url)
        } else if s.showPanelOnCapture {
            HistoryPanel.shared.show(autoHide: true)
        }
        if let toast { Toast.show(toast) }
        else if s.copyToClipboard && !s.showPanelOnCapture { Toast.show(L("Скопировано в буфер")) }
    }

    static func uniqueURL(in dir: URL, name: String) -> URL {
        var url = dir.appendingPathComponent(name)
        let base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) (\(n)).\(ext)"); n += 1
        }
        return url
    }

    static func displayIndexUnderMouse() -> Int {
        let mouse = NSEvent.mouseLocation
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
              let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let idx = ids.firstIndex(of: num) else { return 1 }
        return idx + 1
    }

    /// Сохранить CGImage в PNG с пометкой DPI (чтобы Retina-скрин не выглядел вдвое больше).
    static func writePNG(_ image: CGImage, to url: URL, scale: CGFloat) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        let dpi = 72 * scale
        CGImageDestinationAddImage(dest, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }
}

enum Permission {
    static var granted: Bool { CGPreflightScreenCaptureAccess() }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open \"\(Bundle.main.bundlePath)\""]
        try? p.run()
        NSApp.terminate(nil)
    }

    /// true — можно снимать. Иначе объясняем, что делать.
    @discardableResult
    static func ensure() -> Bool {
        if granted { return true }
        CGRequestScreenCaptureAccess()
        let a = NSAlert()
        a.messageText = L("Нужно разрешение «Запись экрана»")
        a.informativeText = L("Системные настройки → Конфиденциальность и безопасность → Запись экрана → включи Shotty ") +
            L("(если он там уже есть — удали кнопкой «−» и добавь заново). Потом перезапусти Shotty.")
        a.addButton(withTitle: L("Открыть настройки"))
        a.addButton(withTitle: L("Перезапустить Shotty"))
        a.addButton(withTitle: L("Отмена"))
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn: openSettings()
        case .alertSecondButtonReturn: relaunch()
        default: break
        }
        return false
    }
}

enum Log {
    static let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/Shotty.log")
    static func w(_ s: String) {
        let line = "\(Date()) \(s)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: url, atomically: true, encoding: .utf8) }
    }
}
