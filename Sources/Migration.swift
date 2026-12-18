import Foundation

/// Перенос настроек со старого идентификатора приложения (local.shotty.app → io.github.sanyyxx.Shotty).
/// Запускается до всего остального, один раз.
enum Migration {
    private static let oldDomain = "local.shotty.app"
    private static let doneKey = "migratedFromLocalShotty"

    static func run() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: doneKey) else { return }
        defer { d.set(true, forKey: doneKey) }
        guard let old = d.persistentDomain(forName: oldDomain), !old.isEmpty else { return }
        for (k, v) in old where d.object(forKey: k) == nil { d.set(v, forKey: k) }
        Log.w("migrated \(old.count) settings from \(oldDomain)")
    }
}
