import AppKit
import Carbon

/// Горячая клавиша в формате Carbon (keyCode + модификаторы cmdKey/shiftKey/optionKey/controlKey).
struct HotKey: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    var asArray: [Int] { [Int(keyCode), Int(modifiers)] }
    init(keyCode: UInt32, modifiers: UInt32) { self.keyCode = keyCode; self.modifiers = modifiers }
    init?(array: [Int]?) {
        guard let a = array, a.count == 2 else { return nil }
        keyCode = UInt32(a[0]); modifiers = UInt32(a[1])
    }

    var displayString: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + KeyNames.name(for: keyCode)
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        return m
    }

    /// macOS 15+ блокирует глобальные сочетания, где из модификаторов только ⌥ и/или ⇧.
    var isBlockedBySystem: Bool {
        modifiers & UInt32(cmdKey | controlKey) == 0 && modifiers & UInt32(optionKey) != 0
    }

    var cocoaModifiers: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if modifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        if modifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        if modifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if modifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        return f
    }
}

enum Action: String, CaseIterable {
    case region, window, fullscreen, scrolling, recordGif, recordVideo, ocr, editLast, pinLast, toggleHistory

    var title: String {
        switch self {
        case .region: return L("Скриншот области")
        case .window: return L("Скриншот окна")
        case .fullscreen: return L("Весь экран")
        case .scrolling: return L("Длинный скриншот (со скроллом)")
        case .recordGif: return L("Запись экрана в GIF")
        case .recordVideo: return L("Запись экрана в видео (MP4)")
        case .ocr: return L("Распознать текст с экрана")
        case .editLast: return L("Редактировать последний")
        case .pinLast: return L("Закрепить последний поверх окон")
        case .toggleHistory: return L("Показать / скрыть историю")
        }
    }

    var symbol: String {
        switch self {
        case .region: return "crop"
        case .window: return "macwindow"
        case .fullscreen: return "display"
        case .scrolling: return "arrow.up.and.down.text.horizontal"
        case .recordGif: return "record.circle"
        case .recordVideo: return "video"
        case .ocr: return "text.viewfinder"
        case .editLast: return "pencil.and.outline"
        case .pinLast: return "pin"
        case .toggleHistory: return "photo.stack"
        }
    }

    /// По умолчанию: ⌃⇧ + цифра (не пересекается с системными ⌘⇧3/4/5).
    /// ⌥ или ⌥⇧ без ⌘/⌃ macOS 15+ молча не пропускает в глобальные хоткеи.
    /// Сочетания, которые заменяют системные снимки экрана.
    static let systemReplacing: [Action] = [.fullscreen, .region, .scrolling]

    var defaultHotKey: HotKey {
        let m = UInt32(controlKey | shiftKey)
        // ⌘⇧3/4/5 — когда пользователь разрешил заменить системные снимки экрана
        if Settings.shared.useSystemCombos == true {
            let cs = UInt32(cmdKey | shiftKey)
            switch self {
            case .fullscreen: return HotKey(keyCode: UInt32(kVK_ANSI_3), modifiers: cs)
            case .region: return HotKey(keyCode: UInt32(kVK_ANSI_4), modifiers: cs)
            case .scrolling: return HotKey(keyCode: UInt32(kVK_ANSI_5), modifiers: cs)
            default: break
            }
        }
        switch self {
        case .region: return HotKey(keyCode: UInt32(kVK_ANSI_1), modifiers: m)
        case .window: return HotKey(keyCode: UInt32(kVK_ANSI_2), modifiers: m)
        case .fullscreen: return HotKey(keyCode: UInt32(kVK_ANSI_3), modifiers: m)
        case .scrolling: return HotKey(keyCode: UInt32(kVK_ANSI_4), modifiers: m)
        case .recordGif: return HotKey(keyCode: UInt32(kVK_ANSI_7), modifiers: m)
        case .recordVideo: return HotKey(keyCode: UInt32(kVK_ANSI_8), modifiers: m)
        case .ocr: return HotKey(keyCode: UInt32(kVK_ANSI_5), modifiers: m)
        case .editLast: return HotKey(keyCode: UInt32(kVK_ANSI_E), modifiers: m)
        case .pinLast: return HotKey(keyCode: UInt32(kVK_ANSI_6), modifiers: m)
        case .toggleHistory: return HotKey(keyCode: UInt32(kVK_ANSI_H), modifiers: m)
        }
    }
}

final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    private func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }

    /// Сразу копировать скриншот в буфер обмена.
    var copyToClipboard: Bool { get { bool("copyToClipboard", true) } set { d.set(newValue, forKey: "copyToClipboard") } }
    /// Дополнительно сохранять копию в выбранную папку.
    var saveToFolder: Bool { get { bool("saveToFolder", false) } set { d.set(newValue, forKey: "saveToFolder") } }
    var saveFolder: URL {
        get {
            if let p = d.string(forKey: "saveFolder") { return URL(fileURLWithPath: p) }
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        }
        set { d.set(newValue.path, forKey: "saveFolder") }
    }
    var showPanelOnCapture: Bool { get { bool("showPanelOnCapture", true) } set { d.set(newValue, forKey: "showPanelOnCapture") } }
    /// Сразу открывать редактор после снимка.
    var openEditorAfterCapture: Bool { get { bool("openEditor", false) } set { d.set(newValue, forKey: "openEditor") } }
    /// Кадров в секунду в GIF.
    var gifFPS: Int { get { let v = d.integer(forKey: "gifFPS"); return v > 0 ? v : 15 } set { d.set(newValue, forKey: "gifFPS") } }
    /// Максимальная ширина GIF в пикселях (0 — как есть).
    var gifMaxWidth: Int { get { d.object(forKey: "gifMaxWidth") as? Int ?? 800 } set { d.set(newValue, forKey: "gifMaxWidth") } }
    /// Звук системы в видео.
    var recordSystemAudio: Bool { get { bool("recSysAudio", true) } set { d.set(newValue, forKey: "recSysAudio") } }
    /// Микрофон в видео.
    var recordMicrophone: Bool { get { bool("recMic", false) } set { d.set(newValue, forKey: "recMic") } }
    var showMenuBarIcon: Bool { get { bool("showMenuBarIcon", true) } set { d.set(newValue, forKey: "showMenuBarIcon") } }
    var playSound: Bool { get { bool("playSound", true) } set { d.set(newValue, forKey: "playSound") } }
    var windowShadow: Bool { get { bool("windowShadow", true) } set { d.set(newValue, forKey: "windowShadow") } }
    var historyLimit: Int {
        get { let v = d.integer(forKey: "historyLimit"); return v > 0 ? v : 30 }
        set { d.set(max(1, newValue), forKey: "historyLimit") }
    }
    var panelAutoHideSeconds: Double {
        get { let v = d.double(forKey: "panelAutoHide"); return v > 0 ? v : 3 }
        set { d.set(newValue, forKey: "panelAutoHide") }
    }

    func hotKey(for a: Action) -> HotKey? {
        if d.object(forKey: "hk." + a.rawValue) == nil { return a.defaultHotKey }
        let hk = HotKey(array: d.array(forKey: "hk." + a.rawValue) as? [Int]) // пустой массив = отключено
        if let hk, hk.isBlockedBySystem { return a.defaultHotKey }
        return hk
    }
    func setHotKey(_ hk: HotKey?, for a: Action) {
        d.set(hk?.asArray ?? [], forKey: "hk." + a.rawValue)
    }
    /// Вернуть сочетание по умолчанию (убрать своё).
    func resetHotKey(for a: Action) { d.removeObject(forKey: "hk." + a.rawValue) }

    /// nil — ещё не спрашивали; true — ⌘⇧3/4/5 у Shotty; false — системные остались.
    var useSystemCombos: Bool? {
        get { d.object(forKey: "useSystemCombos") as? Bool }
        set { d.set(newValue, forKey: "useSystemCombos") }
    }
}

/// Имена клавиш с учётом текущей раскладки (берём ASCII-раскладку, чтобы было "1", "A", а не "!" / "Ф").
enum KeyNames {
    static let special: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
    ]
    static let functionKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9,
                                         kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]

    static func name(for keyCode: UInt32) -> String {
        if let s = special[Int(keyCode)] { return s }
        return character(for: keyCode)?.uppercased() ?? "#\(keyCode)"
    }

    static func character(for keyCode: UInt32) -> String? {
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var dead: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var len = 0
            let st = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
            guard st == noErr, len > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: len)
        }
    }
}

/// Системные сочетания «Снимки экрана» (⌘⇧3, ⌘⇧4, ⌘⇧5 и их варианты с ⌃).
enum SystemScreenshotShortcuts {
    private static let domain = "com.apple.symbolichotkeys"
    private static let ids = ["28", "29", "30", "31", "184"]

    static var areEnabled: Bool {
        guard let all = UserDefaults(suiteName: domain)?.dictionary(forKey: "AppleSymbolicHotKeys") else { return true }
        return ["28", "30"].contains { id in
            guard let e = all[id] as? [String: Any] else { return true } // нет записи — значит включено по умолчанию
            if let b = e["enabled"] as? Bool { return b }
            return ((e["enabled"] as? Int) ?? 1) != 0
        }
    }

    static func setEnabled(_ on: Bool) {
        guard let ud = UserDefaults(suiteName: domain) else { return }
        var all = ud.dictionary(forKey: "AppleSymbolicHotKeys") ?? [:]
        let defaults: [String: [Int]] = ["28": [51, 20, 1179648], "29": [51, 20, 1441792], "30": [52, 21, 1179648],
                                         "31": [52, 21, 1441792], "184": [53, 23, 1179648]]
        for id in ids {
            var e = all[id] as? [String: Any] ?? ["value": ["type": "standard", "parameters": defaults[id]!]]
            e["enabled"] = on
            all[id] = e
        }
        ud.set(all, forKey: "AppleSymbolicHotKeys")
        ud.synchronize()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings")
        p.arguments = ["-u"]
        try? p.run(); p.waitUntilExit()
        Log.w("system screenshot shortcuts enabled=\(on)")
    }
}
