import ActivityKit
import Foundation

/// Starts, updates and ends the Lock Screen countdown from what the page sends: the next countdown within 8 hours and
/// your crew rest. Nothing to show (or switched off in Settings): it ends.
@available(iOS 16.2, *)
@MainActor
enum LiveFlight {
    static func update(route: String, items raw: [[String: Any]]) {
        let items = raw.compactMap(item(from:))
        let running = Activity<FlightActivityAttributes>.activities
        guard !items.isEmpty else {
            for activity in running { Task { await activity.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let content = ActivityContent(state: FlightActivityAttributes.ContentState(route: route, items: items),
                                      staleDate: nextChange(items))
        if let activity = running.first {
            Task { await activity.update(content) }
            for extra in running.dropFirst() { Task { await extra.end(nil, dismissalPolicy: .immediate) } }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity.request(attributes: FlightActivityAttributes(), content: content, pushType: nil)
        }
    }

    /// When the view must change by itself (a rest starting, a countdown ending): iOS redraws it then.
    private static func nextChange(_ items: [FlightActivityAttributes.Item]) -> Date? {
        let now = Date()
        return items.flatMap { [$0.start, $0.end].compactMap { $0 } }.filter { $0 > now }.min()
    }

    private static func item(from d: [String: Any]) -> FlightActivityAttributes.Item? {
        guard let title = d["title"] as? String, let end = (d["end"] as? NSNumber)?.doubleValue else { return nil }
        let start = (d["start"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return FlightActivityAttributes.Item(kind: d["kind"] as? String ?? "cd", title: title, sub: d["sub"] as? String ?? "",
                                             start: start, end: Date(timeIntervalSince1970: end / 1000))
    }
}
