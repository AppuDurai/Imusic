import UIKit

enum Haptics {
    private static let selection = UISelectionFeedbackGenerator()
    private static let impact = UIImpactFeedbackGenerator(style: .light)

    static func prepareDial() { impact.prepare() }
    static func tick() { impact.impactOccurred() }
    static func changed() { selection.selectionChanged() }
    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
