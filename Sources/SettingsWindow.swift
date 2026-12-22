import AppKit
import ServiceManagement
import AVFoundation

final class HotKeyRecorder: NSButton {
    var hotKey: HotKey? { didSet { updateTitle() } }
    var onChange: ((HotKey?) -> Void)?
    var onRecordingChange: ((Bool) -> Void)?
    private var recording = false

    init(hotKey: HotKey?) {
        self.hotKey = hotKey
        super.init(frame: NSRect(x: 0, y: 0, width: 130, height: 26))
        if #available(macOS 26.0, *) { bezelStyle = .glass } else { bezelStyle = .rounded }
        font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        target = self
        action = #selector(clicked)
        updateTitle()
        widthAnchor.constraint(equalToConstant: 130).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    private func updateTitle() {
        title = recording ? L("Нажми сочетание…") : (hotKey?.displayString ?? L("— нет —"))
    }

    @objc private func clicked() {
        recording = true
        updateTitle()
        window?.makeFirstResponder(self)
        onRecordingChange?(true)
    }

    private func end() {
        guard recording else { return }
        recording = false
        updateTitle()
        onRecordingChange?(false)
    }

    override func resignFirstResponder() -> Bool { end(); return super.resignFirstResponder() }

    override func keyDown(with event: NSEvent) {
        if recording { handle(event) } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if recording && event.type == .keyDown { handle(event); return true }
        return super.performKeyEquivalent(with: event)
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let mods = HotKey.carbonModifiers(from: flags)
        let code = Int(event.keyCode)
        if mods == 0 && code == 53 { end(); return }                       // Esc — отмена
        if mods == 0 && (code == 51 || code == 117) {                      // ⌫ — убрать сочетание
            hotKey = nil; onChange?(nil); end(); return
        }
        guard mods != 0 || KeyNames.functionKeys.contains(code) else { NSSound.beep(); return }
        let candidate = HotKey(keyCode: UInt32(code), modifiers: mods)
        if candidate.isBlockedBySystem {
            NSSound.beep()
            Toast.show(L("macOS не пропускает сочетания только с ⌥ — добавь ⌘ или ⌃"))
            return
        }
        hotKey = candidate
        onChange?(hotKey)
        end()
    }
}

// MARK: - Окно настроек (Liquid Glass: карточки-группы, переключатели, вкладки)

final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    var onHotKeysChanged: (() -> Void)?
    var onMenuBarIconChanged: (() -> Void)?
    var onRecording: ((Bool) -> Void)?
    private var folderLabel: NSTextField!
    private var tabs: NSSegmentedControl!
    private var pages: [NSView] = []
    private var pageHost: NSView!
    private var pageHeight: NSLayoutConstraint?
    private let contentWidth: CGFloat = 500
    private var recorders: [Action: HotKeyRecorder] = [:]

    func show(tab: Int? = nil) {
        if window == nil { build() }
        if let tab { select(tab) }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible == false { window?.center() }
        window?.makeKeyAndOrderFront(nil)
    }

    /// Убрать настройки, оставшиеся открытыми позади: когда закрывается редактор, просмотр или выделение области,
    /// macOS поднимает следующее окно приложения, и настройки выскакивали бы поверх всего.
    func dismiss() {
        guard let window, window.isVisible else { return }
        window.close()
    }

    // MARK: строительные блоки

    /// Растянуть все элементы вертикального стека на его ширину.
    @discardableResult
    private func stretch(_ st: NSStackView) -> NSStackView {
        st.alignment = .leading
        let inset = st.edgeInsets.left + st.edgeInsets.right
        for v in st.arrangedSubviews {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalTo: st.widthAnchor, constant: -inset).isActive = true
        }
        return st
    }

    private func label(_ s: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        return l
    }

    private func toggle(_ on: Bool, _ sel: Selector) -> NSSwitch {
        let t = NSSwitch()
        t.state = on ? .on : .off
        t.target = self
        t.action = sel
        t.controlSize = .small
        return t
    }

    private func popup(_ items: [(String, Int)], selected: Int, fallback: Int, _ sel: Selector) -> NSPopUpButton {
        let p = NSPopUpButton()
        for (t, tag) in items { p.addItem(withTitle: t); p.lastItem?.tag = tag }
        if !p.selectItem(withTag: selected) { p.selectItem(withTag: fallback) }
        p.target = self; p.action = sel
        p.controlSize = .small
        return p
    }

    /// Строка группы: иконка, заголовок (+подпись) слева, контрол справа.
    private func row(_ title: String, _ subtitle: String? = nil, icon: String? = nil, tint: NSColor = .controlAccentColor,
                     _ control: NSView) -> NSView {
        let text = NSStackView(views: [label(title)])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        if let subtitle {
            let sub = label(subtitle, size: 11, color: .secondaryLabelColor)
            sub.lineBreakMode = .byWordWrapping
            sub.maximumNumberOfLines = 2
            sub.preferredMaxLayoutWidth = 280
            text.addArrangedSubview(sub)
        }
        var views: [NSView] = []
        if let icon {
            let bg = NSView()
            bg.wantsLayer = true
            bg.layer?.cornerRadius = 7
            bg.layer?.backgroundColor = tint.cgColor
            let iv = NSImageView(image: NSImage(systemSymbolName: icon, accessibilityDescription: nil)!
                .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))!)
            iv.contentTintColor = .white
            iv.translatesAutoresizingMaskIntoConstraints = false
            bg.addSubview(iv)
            bg.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                bg.widthAnchor.constraint(equalToConstant: 26), bg.heightAnchor.constraint(equalToConstant: 26),
                iv.centerXAnchor.constraint(equalTo: bg.centerXAnchor), iv.centerYAnchor.constraint(equalTo: bg.centerYAnchor),
            ])
            views.append(bg)
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        views += [text, spacer, control]
        let r = NSStackView(views: views)
        r.orientation = .horizontal
        r.alignment = .centerY
        r.spacing = 10
        r.edgeInsets = NSEdgeInsets(top: 9, left: 14, bottom: 9, right: 14)
        r.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return r
    }

    /// Стеклянная карточка с подписью секции сверху и разделителями между строками.
    private func group(_ title: String?, _ rows: [NSView], footer: String? = nil) -> NSView {
        let inner = NSStackView()
        inner.orientation = .vertical
        inner.alignment = .width
        inner.spacing = 0
        for (i, r) in rows.enumerated() {
            if i > 0 {
                let sep = NSBox(); sep.boxType = .separator
                let wrap = NSView()
                sep.translatesAutoresizingMaskIntoConstraints = false
                wrap.addSubview(sep)
                NSLayoutConstraint.activate([
                    sep.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 14),
                    sep.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -14),
                    sep.centerYAnchor.constraint(equalTo: wrap.centerYAnchor),
                    wrap.heightAnchor.constraint(equalToConstant: 1),
                ])
                inner.addArrangedSubview(wrap)
            }
            inner.addArrangedSubview(r)
        }
        stretch(inner)
        let card = makeGlass(cornerRadius: 16, content: NSView())
        card.translatesAutoresizingMaskIntoConstraints = false
        let holder: NSView
        if #available(macOS 26.0, *), let g = card as? NSGlassEffectView {
            holder = NSView(); g.contentView = holder
        } else { holder = card.subviews.first ?? card }
        inner.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: holder.leadingAnchor), inner.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            inner.topAnchor.constraint(equalTo: holder.topAnchor, constant: 2), inner.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -2),
        ])
        if holder !== card {
            holder.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                holder.leadingAnchor.constraint(equalTo: card.leadingAnchor), holder.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                holder.topAnchor.constraint(equalTo: card.topAnchor), holder.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            ])
        }
        let v = NSStackView()
        v.orientation = .vertical
        v.alignment = .width
        v.spacing = 6
        if let title {
            let t = label(title.uppercased(), size: 11, weight: .semibold, color: .secondaryLabelColor)
            let w = NSStackView(views: [t]); w.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 0)
            v.addArrangedSubview(w)
        }
        v.addArrangedSubview(card)
        if let footer {
            let f = label(footer, size: 11, color: .secondaryLabelColor)
            f.lineBreakMode = .byWordWrapping
            f.maximumNumberOfLines = 0
            f.preferredMaxLayoutWidth = contentWidth - 28
            let w = NSStackView(views: [f]); w.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
            v.addArrangedSubview(w)
        }
        return stretch(v)
    }

    private func page(_ groups: [NSView]) -> NSView {
        let st = NSStackView(views: groups)
        st.orientation = .vertical
        st.alignment = .width
        st.spacing = 18
        return stretch(st)
    }

    // MARK: окно

    private func build() {
        let s = Settings.shared
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: contentWidth + 48, height: 600),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = L("Настройки Shotty")
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.delegate = self

        // --- шапка: иконка, имя, статус разрешения ---
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 52).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 52).isActive = true
        let name = label("Shotty", size: 20, weight: .bold)
        let sub = label(L("Живёт в строке меню · скриншоты, GIF и видео"), size: 12, color: .secondaryLabelColor)
        let titles = NSStackView(views: [name, sub]); titles.orientation = .vertical; titles.alignment = .leading; titles.spacing = 2
        let spacer = NSView(); spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let header = NSStackView(views: [icon, titles, spacer, permissionView()])
        titles.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        header.alignment = .centerY
        header.spacing = 12

        tabs = NSSegmentedControl(labels: [L("Основное"), L("Запись"), L("Горячие клавиши")], trackingMode: .selectOne,
                                  target: self, action: #selector(tabChanged(_:)))
        tabs.segmentDistribution = .fillEqually
        tabs.controlSize = .large

        // --- вкладка «Основное» ---
        folderLabel = label((s.saveFolder.path as NSString).abbreviatingWithTildeInPath, size: 12, color: .secondaryLabelColor)
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 170).isActive = true
        let choose = NSButton(title: L("Выбрать…"), target: self, action: #selector(chooseFolder))
        choose.controlSize = .small
        if #available(macOS 26.0, *) { choose.bezelStyle = .glass }
        let folderCtl = NSStackView(views: [folderLabel, choose]); folderCtl.spacing = 8

        let general = page([
            group(L("После снимка"), [
                row(L("Копировать в буфер обмена"), icon: "doc.on.clipboard", tint: .systemBlue, toggle(s.copyToClipboard, #selector(tCopy(_:)))),
                row(L("Показывать историю в углу"), L("Карточка справа внизу, раскрывается при наведении"),
                    icon: "photo.stack", tint: .systemIndigo, toggle(s.showPanelOnCapture, #selector(tPanel(_:)))),
                row(L("Сразу открывать редактор"), L("Вместо карточки истории"), icon: "pencil.tip.crop.circle", tint: .systemOrange,
                    toggle(s.openEditorAfterCapture, #selector(tEditor(_:)))),
                row(L("Звук затвора"), icon: "speaker.wave.2.fill", tint: .systemPink, toggle(s.playSound, #selector(tSound(_:)))),
                row(L("Тень у скриншота окна"), icon: "macwindow", tint: .systemGray, toggle(s.windowShadow, #selector(tShadow(_:)))),
            ]),
            group(L("Сохранение"), [
                row(L("Сохранять копию в папку"), icon: "folder.fill", tint: .systemCyan, toggle(s.saveToFolder, #selector(tSave(_:)))),
                row(L("Папка"), icon: "externaldrive.fill", tint: .systemTeal, folderCtl),
                row(L("Хранить в истории"), icon: "clock.arrow.circlepath", tint: .systemPurple,
                    popup([10, 20, 30, 50, 100, 200].map { (String(format: L("%@ шт."), "\($0)"), $0) }, selected: s.historyLimit, fallback: 30, #selector(limitChanged(_:)))),
                row(L("Прятать карточку через"), icon: "timer", tint: .systemMint,
                    popup([3, 6, 10, 20, 60].map { (String(format: L("%@ сек"), "\($0)"), $0) }, selected: Int(s.panelAutoHideSeconds), fallback: 3, #selector(hideChanged(_:)))),
            ]),
            group(nil, [
                row(L("Язык"), L("Shotty перезапустится"), icon: "globe", tint: .systemCyan,
                    popup(Lang.allCases.enumerated().map { ($1.title, $0) },
                          selected: Lang.allCases.firstIndex(of: Lang.current) ?? 0, fallback: 0, #selector(languageChanged(_:)))),
                row(L("Значок в строке меню"), icon: "menubar.rectangle", tint: .systemBlue,
                    toggle(s.showMenuBarIcon, #selector(tMenuBar(_:)))),
                row(L("Запускать при входе в систему"), icon: "power", tint: .systemGreen,
                    toggle(SMAppService.mainApp.status == .enabled, #selector(tLogin(_:)))),
            ], footer: L("Без значка Shotty работает по горячим клавишам. Чтобы открыть настройки, запусти Shotty ещё раз из «Программ» или Spotlight.")),
        ])

        // --- вкладка «Запись» ---
        let record = page([
            group("GIF", [
                row(L("Кадров в секунду"), L("Больше — плавнее, но тяжелее файл"), icon: "film.stack", tint: .systemOrange,
                    popup([10, 15, 20, 30].map { (String(format: L("%@ к/с"), "\($0)"), $0) }, selected: s.gifFPS, fallback: 15, #selector(fpsChanged(_:)))),
                row(L("Ширина"), icon: "arrow.left.and.right", tint: .systemYellow,
                    popup([480, 640, 800, 1000, 1280, 0].map { ($0 == 0 ? L("исходная") : "\($0) px", $0) },
                          selected: s.gifMaxWidth, fallback: 800, #selector(gifWidthChanged(_:)))),
            ], footer: L("GIF до 2 минут. В буфер кладётся файлом — в Telegram и Slack вставляется с анимацией.")),
            group(L("Видео MP4"), [
                row(L("Звук системы"), L("То, что играет на Mac"), icon: "speaker.wave.3.fill", tint: .systemBlue,
                    toggle(s.recordSystemAudio, #selector(tSysAudio(_:)))),
                row(L("Микрофон"), L("macOS спросит разрешение при первом включении"), icon: "mic.fill", tint: .systemRed,
                    toggle(s.recordMicrophone, #selector(tMic(_:)))),
            ], footer: L("60 кадров/с в разрешении Retina, H.264. Остановка — кнопкой «Стоп» или тем же сочетанием клавиш.")),
        ])

        // --- вкладка «Горячие клавиши» ---
        var hkRows: [NSView] = []
        let tints: [NSColor] = [.systemBlue, .systemIndigo, .systemPurple, .systemTeal, .systemRed, .systemPink,
                                .systemOrange, .systemGreen, .systemYellow, .systemGray]
        for (i, a) in Action.allCases.enumerated() {
            let rec = HotKeyRecorder(hotKey: Settings.shared.hotKey(for: a))
            recorders[a] = rec
            rec.onChange = { [weak self] hk in Settings.shared.setHotKey(hk, for: a); self?.onHotKeysChanged?() }
            rec.onRecordingChange = { [weak self] r in self?.onRecording?(r) }
            let reset = NSButton(image: NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: L("Сбросить"))!,
                                 target: nil, action: nil)
            reset.isBordered = false
            reset.contentTintColor = .secondaryLabelColor
            reset.toolTip = String(format: L("Вернуть по умолчанию (%@)"), a.defaultHotKey.displayString)
            let handler = ResetHandler { [weak self, weak rec] in
                Settings.shared.resetHotKey(for: a)
                rec?.hotKey = a.defaultHotKey
                self?.onHotKeysChanged?()
            }
            reset.target = handler; reset.action = #selector(ResetHandler.fire)
            objc_setAssociatedObject(reset, "handler", handler, .OBJC_ASSOCIATION_RETAIN)
            let ctl = NSStackView(views: [rec, reset]); ctl.spacing = 6
            hkRows.append(row(a.title, icon: a.symbol, tint: tints[i % tints.count], ctl))
        }
        let keys = page([
            group(nil, [row(L("Использовать ⌘⇧3 / ⌘⇧4 / ⌘⇧5"), L("Вместо системных снимков экрана (они выключатся)"),
                            icon: "command", tint: .systemBlue,
                            toggle(Settings.shared.useSystemCombos == true, #selector(tSystemCombos(_:))))]),
            group(nil, hkRows, footer: L("Кликни по сочетанию и нажми новое. ⌫ — отключить, Esc — отмена. ") +
                  L("Чтобы занять ⌘⇧3/4/5, сначала выключи их в Системных настройках → Клавиатура → Сочетания клавиш → Снимки экрана. ") +
                  L("Сочетания только с ⌥ macOS не пропускает.")),
        ])

        pages = [general, record, keys]
        pageHost = NSView()
        pageHost.translatesAutoresizingMaskIntoConstraints = false

        var rootViews: [NSView] = [header]
        if !Permission.granted {
            let allow = NSButton(title: L("Разрешить"), target: self, action: #selector(openPerm))
            let again = NSButton(title: L("Перезапустить"), target: self, action: #selector(relaunch))
            for b in [allow, again] { b.controlSize = .small; if #available(macOS 26.0, *) { b.bezelStyle = .glass } }
            let btns = NSStackView(views: [allow, again]); btns.spacing = 6
            rootViews.append(group(nil, [row(L("Нет доступа к записи экрана"),
                L("Включи Shotty в разделе «Запись экрана» и перезапусти"),
                icon: "exclamationmark.triangle.fill", tint: .systemOrange, btns)]))
        }
        rootViews += [tabs, pageHost]
        let root = NSStackView(views: rootViews)
        root.orientation = .vertical
        root.alignment = .width
        root.spacing = 18
        root.edgeInsets = NSEdgeInsets(top: 44, left: 24, bottom: 24, right: 24)
        root.translatesAutoresizingMaskIntoConstraints = false
        stretch(root)

        let bg = NSVisualEffectView()
        bg.material = .underWindowBackground
        bg.blendingMode = .behindWindow
        bg.state = .followsWindowActiveState
        bg.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: bg.leadingAnchor), root.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            root.topAnchor.constraint(equalTo: bg.topAnchor), root.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: contentWidth + 48),
        ])
        w.contentView = bg
        window = w
        select(0)
    }

    private func permissionView() -> NSView {
        let ok = Permission.granted
        let dot = NSImageView(image: NSImage(systemSymbolName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                                             accessibilityDescription: nil)!)
        dot.contentTintColor = ok ? .systemGreen : .systemOrange
        let t = label(ok ? L("Доступ есть") : L("Нет доступа"), size: 12, weight: .medium)
        t.toolTip = ok ? L("Разрешение «Запись экрана» выдано") : L("Нужно разрешение «Запись экрана»")
        let st = NSStackView(views: [dot, t])
        st.spacing = 6
        st.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 12)
        let pill = makeGlass(cornerRadius: 15, content: NSView())
        let holder: NSView
        if #available(macOS 26.0, *), let g = pill as? NSGlassEffectView { holder = NSView(); g.contentView = holder }
        else { holder = pill.subviews.first ?? pill }
        st.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(st)
        NSLayoutConstraint.activate([
            st.leadingAnchor.constraint(equalTo: holder.leadingAnchor), st.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            st.topAnchor.constraint(equalTo: holder.topAnchor), st.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
        ])
        if holder !== pill {
            holder.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                holder.leadingAnchor.constraint(equalTo: pill.leadingAnchor), holder.trailingAnchor.constraint(equalTo: pill.trailingAnchor),
                holder.topAnchor.constraint(equalTo: pill.topAnchor), holder.bottomAnchor.constraint(equalTo: pill.bottomAnchor),
            ])
        }
        pill.translatesAutoresizingMaskIntoConstraints = false
        return pill
    }

    private func select(_ i: Int) {
        guard let w = window else { return }
        tabs.selectedSegment = i
        pageHost.subviews.forEach { $0.removeFromSuperview() }
        let p = pages[i]
        p.translatesAutoresizingMaskIntoConstraints = false
        pageHost.addSubview(p)
        NSLayoutConstraint.activate([
            p.leadingAnchor.constraint(equalTo: pageHost.leadingAnchor), p.trailingAnchor.constraint(equalTo: pageHost.trailingAnchor),
            p.topAnchor.constraint(equalTo: pageHost.topAnchor), p.bottomAnchor.constraint(equalTo: pageHost.bottomAnchor),
        ])
        w.contentView?.layoutSubtreeIfNeeded()
        let size = w.contentView!.fittingSize
        var f = w.frame
        let newH = w.frameRect(forContentRect: NSRect(origin: .zero, size: size)).height
        f.origin.y += f.height - newH
        f.size = NSSize(width: w.frameRect(forContentRect: NSRect(origin: .zero, size: size)).width, height: newH)
        w.setFrame(f, display: true, animate: w.isVisible)
    }

    @objc private func tabChanged(_ s: NSSegmentedControl) { select(s.selectedSegment) }

    // MARK: действия

    @objc private func tCopy(_ b: NSSwitch) { Settings.shared.copyToClipboard = b.state == .on }
    @objc private func tPanel(_ b: NSSwitch) { Settings.shared.showPanelOnCapture = b.state == .on }
    @objc private func tEditor(_ b: NSSwitch) { Settings.shared.openEditorAfterCapture = b.state == .on }
    @objc private func tSound(_ b: NSSwitch) { Settings.shared.playSound = b.state == .on }
    @objc private func tShadow(_ b: NSSwitch) { Settings.shared.windowShadow = b.state == .on }
    @objc private func tSave(_ b: NSSwitch) { Settings.shared.saveToFolder = b.state == .on }
    @objc private func tSystemCombos(_ b: NSSwitch) {
        let on = b.state == .on
        SystemScreenshotShortcuts.setEnabled(!on)
        Settings.shared.useSystemCombos = on
        // для трёх «системных» действий возвращаем умолчание под новый режим
        for a in Action.systemReplacing {
            Settings.shared.resetHotKey(for: a)
            recorders[a]?.hotKey = Settings.shared.hotKey(for: a)
        }
        onHotKeysChanged?()
        Toast.show(on ? L("⌘⇧3 / 4 / 5 теперь у Shotty") : L("Системные снимки экрана возвращены"))
    }
    @objc private func tSysAudio(_ b: NSSwitch) { Settings.shared.recordSystemAudio = b.state == .on }
    @objc private func tMic(_ b: NSSwitch) {
        Settings.shared.recordMicrophone = b.state == .on
        if b.state == .on { AVCaptureDevice.requestAccess(for: .audio) { _ in } }
    }
    @objc private func fpsChanged(_ p: NSPopUpButton) { Settings.shared.gifFPS = p.selectedTag() }
    @objc private func gifWidthChanged(_ p: NSPopUpButton) { Settings.shared.gifMaxWidth = p.selectedTag() }
    @objc private func limitChanged(_ p: NSPopUpButton) { Settings.shared.historyLimit = p.selectedTag(); HistoryStore.shared.reload() }
    @objc private func hideChanged(_ p: NSPopUpButton) { Settings.shared.panelAutoHideSeconds = Double(p.selectedTag()) }
    @objc private func tMenuBar(_ b: NSSwitch) {
        Settings.shared.showMenuBarIcon = b.state == .on
        onMenuBarIconChanged?()
    }
    @objc private func tLogin(_ b: NSSwitch) {
        do {
            if b.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            b.state = b.state == .on ? .off : .on
            let a = NSAlert(); a.messageText = L("Не получилось изменить автозапуск"); a.informativeText = error.localizedDescription; a.runModal()
        }
    }
    @objc private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.directoryURL = Settings.shared.saveFolder
        if p.runModal() == .OK, let u = p.url {
            Settings.shared.saveFolder = u
            folderLabel.stringValue = (u.path as NSString).abbreviatingWithTildeInPath
        }
    }
    @objc private func openPerm() { Permission.openSettings() }
    @objc private func relaunch() { Permission.relaunch() }
    @objc private func languageChanged(_ p: NSPopUpButton) {
        let l = Lang.allCases[p.selectedTag()]
        guard l != Lang.current else { return }
        Lang.set(l)
        Permission.relaunch()
    }

    func windowWillClose(_ notification: Notification) { onRecording?(false) }
}

final class ResetHandler: NSObject {
    let block: () -> Void
    init(_ b: @escaping () -> Void) { block = b }
    @objc func fire() { block() }
}
