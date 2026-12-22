import AppKit
import AVFoundation
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Запись области экрана через ScreenCaptureKit.
/// MP4 пишется сразу в историю; для GIF пишем временное видео и конвертируем.
final class GifRecorder: NSObject, SCStreamDelegate, SCStreamOutput, SCRecordingOutputDelegate {
    enum Format { case gif, mp4 }
    static private(set) var current: GifRecorder?
    var maxSeconds: Double { format == .gif ? 120 : 3600 }

    /// Любой из хоткеев записи во время записи — останавливает её.
    static func toggle(_ format: Format = .gif) {
        if let c = current { c.stop(); return }
        guard ScrollSession.current == nil else { return }
        HistoryPanel.shared.hide()
        let what = format == .gif ? "GIF" : L("видео")
        RegionSelector.select(hint: String(format: L("Выдели область для записи %@"), what), tint: .systemRed) { rect in
            guard let rect else { return }
            let r = GifRecorder(rect: rect, format: format)
            current = r
            r.start()
        }
    }

    private let format: Format
    private let rect: NSRect
    private let screen: NSScreen
    private var stream: SCStream?
    private var recording: SCRecordingOutput?
    private let movURL: URL
    private var startDate: Date?
    private var ticker: Timer?
    private var cancelled = false
    private var finished = false
    private var border: NSWindow?
    private var controls: NSPanel?
    private var timeLabel: NSTextField!

    private init(rect: NSRect, format: Format) {
        self.rect = rect
        self.format = format
        movURL = format == .mp4
            ? HistoryStore.shared.newFileURL(prefix: L("Видео"), ext: "mp4")
            : FileManager.default.temporaryDirectory.appendingPathComponent("shotty-rec-\(UUID().uuidString).mov")
        screen = NSScreen.screens.first { $0.frame.intersects(rect) } ?? NSScreen.main!
    }

    // MARK: старт / стоп

    private func start() {
        showChrome()
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
                    throw NSError(domain: "Shotty", code: 1, userInfo: [NSLocalizedDescriptionKey: L("Экран не найден")])
                }
                // Свои окна (рамку, кнопку «Стоп», тосты) в запись не пускаем.
                let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])

                let scale = screen.backingScaleFactor
                let cfg = SCStreamConfiguration()
                cfg.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                        width: rect.width, height: rect.height)
                cfg.width = Int(rect.width * scale) / 2 * 2
                cfg.height = Int(rect.height * scale) / 2 * 2
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: format == .mp4 ? 60 : 30)
                cfg.showsCursor = true
                if format == .mp4 {
                    cfg.capturesAudio = Settings.shared.recordSystemAudio
                    cfg.excludesCurrentProcessAudio = true
                    cfg.captureMicrophone = Settings.shared.recordMicrophone
                }
                cfg.queueDepth = 6

                let s = SCStream(filter: filter, configuration: cfg, delegate: self)
                try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "shotty.rec"))
                if cfg.capturesAudio { try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "shotty.rec.a")) }
                if cfg.captureMicrophone { try s.addStreamOutput(self, type: .microphone, sampleHandlerQueue: DispatchQueue(label: "shotty.rec.m")) }
                let rc = SCRecordingOutputConfiguration()
                rc.outputURL = movURL
                rc.outputFileType = format == .mp4 ? .mp4 : .mov
                rc.videoCodecType = .h264
                let ro = SCRecordingOutput(configuration: rc, delegate: self)
                try s.addRecordingOutput(ro)
                try await s.startCapture()
                stream = s
                recording = ro
                startDate = Date()
                Log.w("gif: recording started \(cfg.width)x\(cfg.height)")
                ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
            } catch {
                fail(error)
            }
        }
    }

    private func tick() {
        guard let startDate else { return }
        let t = Date().timeIntervalSince(startDate)
        timeLabel.stringValue = String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
        if t >= maxSeconds { stop() }
    }

    func stop() {
        ticker?.invalidate()
        hideChrome()
        guard let stream else { GifRecorder.current = nil; return }
        if format == .gif { Toast.show(L("Делаю GIF…"), seconds: 30) }
        Task { @MainActor in
            try? await stream.stopCapture()
            // Подстраховка, если делегат не сообщит о завершении записи.
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            self.recordingDone()
        }
    }

    private func cancel() {
        cancelled = true
        ticker?.invalidate()
        hideChrome()
        Task { @MainActor in
            try? await stream?.stopCapture()
            try? FileManager.default.removeItem(at: movURL)
            GifRecorder.current = nil
        }
    }

    private func fail(_ error: Error) {
        Log.w("gif: error \(error)")
        ticker?.invalidate()
        hideChrome()
        GifRecorder.current = nil
        Toast.show(String(format: L("Не удалось записать: %@"), error.localizedDescription), seconds: 3.5)
    }

    // MARK: делегаты

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {}

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { if !self.cancelled && !self.finished { self.fail(error) } }
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        DispatchQueue.main.async { self.recordingDone() }
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        DispatchQueue.main.async { self.fail(error) }
    }

    private func recordingDone() {
        guard !finished, !cancelled else { return }
        finished = true
        let mov = movURL
        if format == .mp4 {
            GifRecorder.current = nil
            guard FileManager.default.fileExists(atPath: mov.path) else { Toast.show(L("Видео не записалось")); return }
            Log.w("video saved \(mov.lastPathComponent)")
            Capturer.finish(mov, toast: L("Видео сохранено"))
            return
        }
        let gif = HistoryStore.shared.newFileURL(prefix: L("Запись"), ext: "gif")
        let fps = Double(Settings.shared.gifFPS)
        let maxW = CGFloat(Settings.shared.gifMaxWidth)
        Task.detached {
            do {
                try await GifRecorder.makeGIF(from: mov, to: gif, fps: fps, maxWidth: maxW)
                try? FileManager.default.removeItem(at: mov)
                await MainActor.run {
                    GifRecorder.current = nil
                    Capturer.finish(gif, toast: Settings.shared.copyToClipboard ? L("GIF готов и скопирован") : L("GIF готов"))
                }
            } catch {
                await MainActor.run { GifRecorder.current = nil; self.fail(error) }
            }
        }
    }

    // MARK: конвертация

    static func makeGIF(from mov: URL, to gif: URL, fps: Double, maxWidth: CGFloat) async throws {
        let asset = AVURLAsset(url: mov)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else {
            throw NSError(domain: "Shotty", code: 2, userInfo: [NSLocalizedDescriptionKey: L("Пустая запись")])
        }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        let tol = CMTime(seconds: 0.5 / fps, preferredTimescale: 600)
        gen.requestedTimeToleranceBefore = tol
        gen.requestedTimeToleranceAfter = tol
        if maxWidth > 0 { gen.maximumSize = CGSize(width: maxWidth, height: 0) }

        let n = max(1, Int(duration * fps))
        let times = (0..<n).map { CMTime(seconds: Double($0) / fps, preferredTimescale: 600) }
        guard let dest = CGImageDestinationCreateWithURL(gif as CFURL, UTType.gif.identifier as CFString, n, nil) else {
            throw NSError(domain: "Shotty", code: 3, userInfo: [NSLocalizedDescriptionKey: L("Не удалось создать GIF")])
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = 1 / fps
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay,
                                                          kCGImagePropertyGIFUnclampedDelayTime: delay]] as CFDictionary
        var added = 0
        var last: CGImage?
        for await result in gen.images(for: times) {
            if let img = try? result.image { last = img }
            if let last { CGImageDestinationAddImage(dest, last, frameProps); added += 1 }
        }
        guard let last else { throw NSError(domain: "Shotty", code: 4, userInfo: [NSLocalizedDescriptionKey: L("Нет кадров")]) }
        while added < n { CGImageDestinationAddImage(dest, last, frameProps); added += 1 }
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Shotty", code: 5, userInfo: [NSLocalizedDescriptionKey: L("Не удалось сохранить GIF")])
        }
    }

    // MARK: интерфейс записи

    private func showChrome() {
        let bw = NSWindow(contentRect: rect.insetBy(dx: -BorderView.outset, dy: -BorderView.outset), styleMask: .borderless, backing: .buffered, defer: false)
        bw.level = .floating
        bw.backgroundColor = .clear
        bw.isOpaque = false
        bw.hasShadow = false
        bw.ignoresMouseEvents = true
        bw.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        bw.contentView = BorderView(frame: NSRect(origin: .zero, size: bw.frame.size))
        bw.orderFrontRegardless()
        border = bw

        // --- стеклянная капсула: ● 0:00 🔊 | ✕ ■
        let h: CGFloat = 50
        let dot = NSImageView(image: NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: 10, weight: .bold))!)
        dot.contentTintColor = .systemRed
        dot.wantsLayer = true
        // мягко «дышит», пока идёт запись
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1; pulse.toValue = 0.35; pulse.duration = 0.8
        pulse.autoreverses = true; pulse.repeatCount = .infinity
        dot.layer?.add(pulse, forKey: "pulse")

        timeLabel = NSTextField(labelWithString: "0:00")
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        timeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        var left: [NSView] = [dot, timeLabel]
        let kind = NSTextField(labelWithString: format == .mp4 ? "MP4" : "GIF")
        kind.font = .systemFont(ofSize: 11, weight: .bold)
        kind.textColor = .secondaryLabelColor
        left.append(kind)
        if format == .mp4 {
            let snd = NSImageView(image: NSImage(systemSymbolName: Settings.shared.recordMicrophone ? "mic.fill"
                                                    : (Settings.shared.recordSystemAudio ? "speaker.wave.2.fill" : "speaker.slash.fill"),
                                                 accessibilityDescription: nil)!
                .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))!)
            snd.contentTintColor = .secondaryLabelColor
            snd.toolTip = L("Звук: настраивается в Настройках")
            left.append(snd)
        }

        func round(_ symbol: String, _ tip: String, _ sel: Selector, tint: NSColor?) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!
                                .withSymbolConfiguration(.init(pointSize: 13, weight: .bold))!,
                             target: self, action: sel)
            b.toolTip = tip
            b.imagePosition = .imageOnly
            if #available(macOS 26.0, *) {
                b.bezelStyle = .glass
                b.borderShape = .circle
                if let tint { b.bezelColor = tint; b.contentTintColor = .white }
            } else {
                b.bezelStyle = .circular
                if let tint { b.bezelColor = tint }
            }
            b.controlSize = .large
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 34).isActive = true
            b.heightAnchor.constraint(equalToConstant: 34).isActive = true
            return b
        }
        let cancelB = round("xmark", L("Отменить запись"), #selector(cancelTapped), tint: nil)
        let stopB = round("stop.fill", L("Остановить и сохранить"), #selector(stopTapped), tint: .systemRed)

        let sep = NSBox(); sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.heightAnchor.constraint(equalToConstant: 22).isActive = true

        let stack = NSStackView(views: left + [sep, cancelB, stopB])
        stack.spacing = 10
        stack.setCustomSpacing(6, after: dot)
        stack.setCustomSpacing(8, after: cancelB)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 18, bottom: 0, right: 8)
        let w = stack.fittingSize.width
        stack.frame = NSRect(x: 0, y: 0, width: w, height: h)

        let vf = screen.visibleFrame
        var origin = NSPoint(x: min(max(rect.midX - w / 2, vf.minX + 8), vf.maxX - w - 8), y: rect.minY - h - 22)
        if origin.y < vf.minY { origin.y = rect.maxY + 22 }
        if origin.y + h > vf.maxY { origin.y = rect.minY + 12 } // в запись не попадёт — свои окна исключены

        let glass = makeGlass(cornerRadius: h / 2, content: stack)
        glass.frame = stack.frame
        stack.autoresizingMask = [.width, .height]
        let (host, frame) = shadowed(glass, radius: h / 2, card: NSRect(origin: origin, size: NSSize(width: w, height: h)))
        let p = NonActivatingPanel(contentRect: frame,
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = host
        p.orderFrontRegardless()
        controls = p
    }

    private func hideChrome() {
        border?.orderOut(nil); border = nil
        controls?.orderOut(nil); controls = nil
    }

    @objc private func stopTapped() { stop() }
    @objc private func cancelTapped() { cancel() }
}
