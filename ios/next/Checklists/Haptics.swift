import UIKit

/// The taps you feel: a light one when you tick an item or finish a gesture, a stronger one when an alert goes off.
@MainActor
enum Haptics {
    private static let impact = UIImpactFeedbackGenerator(style: .light)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notice = UINotificationFeedbackGenerator()

    static func play(_ kind: String) {
        switch kind {
        case "tick": impact.impactOccurred()
        case "alert": notice.notificationOccurred(.warning)
        default: selection.selectionChanged()
        }
    }
}
