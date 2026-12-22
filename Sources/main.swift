import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        updateStatusItem()
        SettingsWindowController.shared.onMenuBarIconChanged = { [weak self] in self?.updateStatusItem() }

        _ = HistoryPanel.shared
        MenuPanel.shared.perform = { [weak self] a in self?.perform(a) }
        registerHotKeys()
        SettingsWindowController.shared.onHotKeysChanged = { [weak self] in self?.registerHotKeys() }
        SettingsWindowController.shared.onRecording = { [weak self] rec in
            if rec { HotKeyCenter.shared.unregisterAll() } else { self?.registerHotKeys() }
        }

        Log.w("launch \(Bundle.main.bundlePath) preflight=\(CGPreflightScreenCaptureAccess())")
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        }
        let hk = Settings.shared.hotKey(for: .region)?.displayString ?? ""
        Toast.show(String(format: L("Shotty запущен · %@ — скриншот области"), hk), seconds: 2.5)
        // Настройки сами открываются только когда они нужны: первый запуск, нет разрешения на запись экрана
        // или спрятан значок в строке меню (тогда иначе до них не добраться).
        let firstRun = Settings.shared.useSystemCombos == nil
        decideSystemCombos()
        if !launchedAsLoginItem(), firstRun || !CGPreflightScreenCaptureAccess() || !Settings.shared.showMenuBarIcon {
            SettingsWindowController.shared.show()
        }
    }

    /// ⌘⇧3/4/5 по умолчанию: если системные снимки уже выключены — просто берём их, иначе один раз спрашиваем.
    private func decideSystemCombos() {
        guard Settings.shared.useSystemCombos == nil else { return }
        if !SystemScreenshotShortcuts.areEnabled {
            Settings.shared.useSystemCombos = true
            registerHotKeys()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let a = NSAlert()
            a.messageText = L("Сделать Shotty главным для скриншотов?")
            a.informativeText = L("⌘⇧3 — весь экран, ⌘⇧4 — область, ⌘⇧5 — длинный скриншот.\n\n") +
                L("Системные сочетания снимков экрана будут выключены. Вернуть их можно в любой момент: Настройки Shotty → Горячие клавиши.")
            a.addButton(withTitle: L("Да, ⌘⇧3 / 4 / 5"))
            a.addButton(withTitle: L("Нет, оставить ⌃⇧"))
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() == .alertFirstButtonReturn {
                SystemScreenshotShortcuts.setEnabled(false)
                Settings.shared.useSystemCombos = true
            } else {
                Settings.shared.useSystemCombos = false
            }
            self.registerHotKeys()
        }
    }

    /// Повторный запуск из «Программ»/Spotlight, когда уже работает, — открыть настройки.
    /// Значок в строке меню: показываем или убираем по настройке.
    func updateStatusItem() {
        if Settings.shared.showMenuBarIcon {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = MenuBarIcon.image
            item.button?.toolTip = "Shotty"
            // клик — стеклянная панель, правый клик — обычное меню
            item.button?.target = self
            item.button?.action = #selector(statusClicked(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            statusItem = item
        } else if let item = statusItem {
            MenuPanel.shared.close()
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }

    private func launchedAsLoginItem() -> Bool {
        guard let ev = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return ev.eventID == kAEOpenApplication &&
            ev.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func registerHotKeys() {
        var items: [(Action, HotKey, () -> Void)] = []
        for a in Action.allCases {
            if let hk = Settings.shared.hotKey(for: a) { items.append((a, hk, { [weak self] in self?.perform(a) })) }
        }
        HotKeyCenter.shared.register(items)
        Log.w("hotkeys registered=\(items.count - HotKeyCenter.shared.failed.count) failed=\(HotKeyCenter.shared.failed.map { $0.rawValue })")
        if !HotKeyCenter.shared.failed.isEmpty {
            let names = HotKeyCenter.shared.failed.map { $0.title }.joined(separator: ", ")
            Toast.show(String(format: L("Сочетание занято другой программой: %@"), names), seconds: 3.5)
        }
    }

    func perform(_ a: Action) {
        Log.w("action \(a.rawValue)")
        switch a {
        case .region: Capturer.capture(.region)
        case .window: Capturer.capture(.window)
        case .fullscreen: Capturer.capture(.fullscreen)
        case .scrolling: ScrollSession.toggle()
        case .recordGif: GifRecorder.toggle(.gif)
        case .recordVideo: GifRecorder.toggle(.mp4)
        case .ocr: OCR.captureAndRecognize()
        case .editLast:
            if let u = HistoryStore.shared.items.first { EditorController.open(u) } else { Toast.show(L("История пуста")) }
        case .pinLast:
            if let u = HistoryStore.shared.items.first { PinWindow.pin(u) } else { Toast.show(L("История пуста")) }
        case .toggleHistory: HistoryPanel.shared.toggle()
        }
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let ev = NSApp.currentEvent
        if ev?.type == .rightMouseUp || ev?.modifierFlags.contains(.control) == true {
            MenuPanel.shared.close()
            let menu = NSMenu()
            menu.delegate = self
            statusItem?.menu = menu
            sender.performClick(nil)   // показать обычное меню
            statusItem?.menu = nil
        } else {
            MenuPanel.shared.toggle(from: sender)
        }
    }

    // MARK: меню в строке меню (правый клик; пересобирается при каждом открытии)

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for a in Action.allCases {
            let item = NSMenuItem(title: a.title, action: #selector(menuAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = a.rawValue
            item.image = NSImage(systemSymbolName: a.symbol, accessibilityDescription: nil)
            if let hk = Settings.shared.hotKey(for: a), let ch = KeyNames.character(for: hk.keyCode) {
                item.keyEquivalent = ch.lowercased()
                item.keyEquivalentModifierMask = hk.cocoaModifiers
            }
            if a == .scrolling && ScrollSession.current != nil { item.title = L("Закончить длинный скриншот") }
            if (a == .recordGif || a == .recordVideo) && GifRecorder.current != nil { item.title = L("Остановить запись") }
            menu.addItem(item)
            if a == .ocr { menu.addItem(.separator()) }
        }
        menu.addItem(.separator())
        let s = Settings.shared
        menu.addItem(toggle(L("Сразу копировать в буфер"), s.copyToClipboard, #selector(tCopy)))
        menu.addItem(toggle(L("Показывать историю после снимка"), s.showPanelOnCapture, #selector(tPanel)))
        menu.addItem(toggle(L("Открывать редактор после снимка"), s.openEditorAfterCapture, #selector(tEditor)))
        menu.addItem(toggle(L("Сохранять копию в папку"), s.saveToFolder, #selector(tSave)))
        menu.addItem(.separator())
        menu.addItem(plain(L("Открыть папку истории"), #selector(openHistory)))
        menu.addItem(plain(L("Настройки…"), #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(plain(L("Выйти из Shotty"), #selector(quit), key: "q"))
    }

    private func toggle(_ t: String, _ on: Bool, _ sel: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: sel, keyEquivalent: "")
        i.target = self; i.state = on ? .on : .off
        return i
    }
    private func plain(_ t: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: t, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func menuAction(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let a = Action(rawValue: raw) else { return }
        // Дать меню закрыться, чтобы оно не попало в кадр.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.perform(a) }
    }
    @objc private func tCopy() { Settings.shared.copyToClipboard.toggle() }
    @objc private func tEditor() { Settings.shared.openEditorAfterCapture.toggle() }
    @objc private func tPanel() { Settings.shared.showPanelOnCapture.toggle() }
    @objc private func tSave() { Settings.shared.saveToFolder.toggle() }
    @objc private func openHistory() { NSWorkspace.shared.open(HistoryStore.shared.dir) }
    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func quit() { NSApp.terminate(nil) }
}

Migration.run() // до первого обращения к настройкам
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
