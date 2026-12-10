import UIKit

/// What you get when you hold the app icon: your next flight, paste the briefing package, crew rest, Timers.
/// The page does each one (window.nativeQuick).
@MainActor
enum QuickActions {

    /// From the next flights the page sends for the widgets; the first one is the next flight's subtitle.
    static func update(trips: [[String: Any]]) {
        var next: String?
        let now = Date().timeIntervalSince1970 * 1000
        if let t = trips.first(where: { (($0["sta"] as? NSNumber)?.doubleValue ?? 0) > now || (($0["std"] as? NSNumber)?.doubleValue ?? 0) > now }) {
            let fno = t["fno"] as? String ?? ""
            let city = (t["city"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (t["dest"] as? String ?? "")
            let rep = (t["rep"] as? NSNumber)?.doubleValue ?? 0
            let std = (t["std"] as? NSNumber)?.doubleValue ?? 0
            var when = ""
            if rep > now { when = "report " + zulu(rep) } else if std > 0 { when = "dep " + zulu(std) }
            next = [[fno, city].filter { !$0.isEmpty }.joined(separator: " "), when].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        UIApplication.shared.shortcutItems = [
            item("next", "Next flight", next, "airplane"),
            item("paste", "Paste briefing package", nil, "doc.on.clipboard"),
            item("rest", "Crew rest", nil, "moon.zzz"),
            item("timers", "Timers", nil, "timer"),
        ]
    }

    /// At launch, from the flights the app last saved for the widgets
    static func updateFromSaved() {
        guard let data = UserDefaults(suiteName: Shared.appGroup)?.data(forKey: Shared.tripsKey),
              let trips = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            update(trips: [])
            return
        }
        update(trips: trips)
    }

    private static func item(_ type: String, _ title: String, _ subtitle: String?, _ symbol: String) -> UIApplicationShortcutItem {
        UIApplicationShortcutItem(type: type, localizedTitle: title, localizedSubtitle: subtitle,
                                  icon: UIApplicationShortcutIcon(systemImageName: symbol), userInfo: nil)
    }

    /// "0815Z"
    private static func zulu(_ ms: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "HHmm'Z'"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
}
