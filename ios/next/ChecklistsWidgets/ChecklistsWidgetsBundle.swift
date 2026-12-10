import SwiftUI
import WidgetKit

/// Checklists' widgets: your next flight (Home Screen and Lock Screen) and the countdown (Lock Screen and Dynamic Island).
@main
struct ChecklistsWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextFlightWidget()
        FlightLiveActivity()
    }
}
