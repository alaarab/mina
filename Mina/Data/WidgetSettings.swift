import Foundation
import UIKit

/// What the widgets and controls show that isn't in the log: which baby, which
/// unit, the bottle button's amount, the next side, the goals. Changing one saves no
/// entry, so nothing else redraws them. After switching to Olivia in Settings
/// the widget went on showing Mina while its buttons logged for Olivia.
enum WidgetSettings {
    struct Shown: Equatable {
        var babyID = Prefs.selectedBabyID
        var unit = Prefs.unit
        var bottleML = Prefs.lastBottleML
        var bottles = Prefs.lastBottles
        var side = Prefs.lastNursingSide
        var goals = Prefs.defaults.data(forKey: Goals.customKey)
    }

    private static let changes = Throttle(interval: 1)
    private static var shown = Shown()
    private static var observers: [NSObjectProtocol] = []

    static func start() {
        guard observers.isEmpty else { return }
        shown = Shown()
        // After a flight "today" starts at another hour, and so do the totals.
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.significantTimeChangeNotification, object: nil, queue: nil) { _ in
            Logbook.widgetsChanged()
        })
        // Posted for every default the app writes, so compare before reloading.
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            changes.call {
                let current = Shown()
                guard current != shown else { return }
                shown = current
                Logbook.widgetsChanged()
            }
        })
    }
}
