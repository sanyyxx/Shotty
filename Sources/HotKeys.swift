import AppKit
import Carbon

/// Глобальные горячие клавиши через Carbon RegisterEventHotKey — не требует разрешения «Универсальный доступ».
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [EventHotKeyRef] = []
    private var handlers: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false
    private(set) var failed: [Action] = []

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let h = HotKeyCenter.shared.handlers[id.id]
            DispatchQueue.main.async { h?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    func register(_ items: [(Action, HotKey, () -> Void)]) {
        unregisterAll()
        installHandler()
        failed = []
        for (i, item) in items.enumerated() {
            let (action, hk, handler) = item
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x5348_4F54), id: UInt32(i + 1)) // 'SHOT'
            let st = RegisterEventHotKey(hk.keyCode, hk.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if st == noErr, let ref {
                refs.append(ref)
                handlers[UInt32(i + 1)] = handler
            } else {
                failed.append(action)
            }
        }
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        handlers = [:]
    }
}
