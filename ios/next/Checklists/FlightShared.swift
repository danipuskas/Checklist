import ActivityKit
import Foundation
import SwiftUI
import UIKit

// The same file is in the app (Checklists/) and in the widgets (ChecklistsWidgets/): keep the two copies the same.

enum Shared {
    /// Where the app leaves the next flights for the widgets
    static let appGroup = "group.com.danipuskas.checklists"
    static let tripsKey = "trips"
    /// The app's teal (lighter in dark mode) and the green of crew rest
    static let accent = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.30, green: 0.78, blue: 0.90, alpha: 1) : UIColor(red: 0.04, green: 0.46, blue: 0.60, alpha: 1) })
    static let rest = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.25, green: 0.82, blue: 0.49, alpha: 1) : UIColor(red: 0.07, green: 0.51, blue: 0.24, alpha: 1) })
}

/// The Lock Screen and Dynamic Island countdown. It holds only times, so it keeps counting with the app closed.
struct FlightActivityAttributes: ActivityAttributes {
    struct Item: Codable, Hashable {
        /// "cd": a countdown to `end`. "rest": your break, from `start` to `end`.
        var kind: String
        var title: String
        var sub: String
        var start: Date?
        var end: Date
    }

    struct ContentState: Codable, Hashable {
        var route: String
        var items: [Item]
    }
}

/// One flight from the roster in Layover, as the app hands it to the widgets. Times in ms since 1970, 0 when unknown.
struct Trip: Codable, Hashable {
    var fno: String
    var dep: String
    var dest: String
    var depCity: String
    var city: String
    var std: Double
    var sta: Double
    var rep: Double
    var pick: Double
    var depTz: String

    var departs: Date { Date(timeIntervalSince1970: std / 1000) }
    var report: Date? { rep > 0 ? Date(timeIntervalSince1970: rep / 1000) : nil }
    var pickup: Date? { pick > 0 ? Date(timeIntervalSince1970: pick / 1000) : nil }
    /// Local time where it departs from
    var zone: TimeZone { TimeZone(identifier: depTz) ?? TimeZone(secondsFromGMT: 0)! }

    static let sample = Trip(fno: "EK185", dep: "DXB", dest: "BCN", depCity: "Dubai", city: "Barcelona",
                             std: (Date().timeIntervalSince1970 + 86_400) * 1000, sta: 0,
                             rep: (Date().timeIntervalSince1970 + 81_300) * 1000, pick: 0, depTz: "Asia/Dubai")
}
