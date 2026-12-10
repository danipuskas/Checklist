import Foundation
import WidgetKit

/// Leaves your next flights where the widgets can read them (the app group) and asks them to redraw when they change.
enum WidgetData {
    static func save(_ trips: [[String: Any]]) {
        guard let defaults = UserDefaults(suiteName: Shared.appGroup),
              let data = try? JSONSerialization.data(withJSONObject: trips, options: [.sortedKeys]) else { return }
        if defaults.data(forKey: Shared.tripsKey) == data { return }
        defaults.set(data, forKey: Shared.tripsKey)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
