import CoreData
import Foundation
import UserNotifications

/// Each phone sets "2-month checkup is coming up" weeks ahead, by what is ticked
/// off by then. So it has to be set again when a visit is ticked off later, on
/// either phone, and for every baby here, whichever is on screen.
enum VisitReminders {
    /// Every visit is looked up in the log, so not once for each of a hundred
    /// entries from iCloud.
    private static let changes = Throttle(interval: 5)

    /// After an entry from either phone. Costs nothing while the reminders are off.
    static func entryLogged() {
        guard CareSchedule.remindersOn else { return }
        changes.call { refresh(in: PersistenceController.shared.container.viewContext) }
    }

    /// Also takes them back once they are turned off.
    static func refresh(in context: NSManagedObjectContext, persistence: PersistenceController = .shared) {
        guard let babies = try? context.fetch(Baby.request()) else { return }
        for baby in reminded(babies, persistence: persistence) { CareSchedule.scheduleReminders(for: baby, in: context) }
        // A log that can't be read isn't one that is gone.
        guard persistence.loadError == nil else { return }
        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            let pending = requests.map(\.identifier)
            context.perform {
                // Who is here now: a child can have come in since, with her reminders.
                guard let babies = try? context.fetch(Baby.request()) else { return }
                let old = leftOver(pending, wanted: Set(reminded(babies, persistence: persistence).flatMap(identifiers)))
                if !old.isEmpty { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: old) }
            }
        }
    }

    /// Whoever kept their own log after joining the partner's has her twice, and
    /// would be told of each visit twice.
    static func reminded(_ babies: [Baby], persistence: PersistenceController) -> [Baby] {
        guard let shown = persistence.preferredBaby(from: babies) else { return [] }
        return FeedAlerts.oneLogEach(babies, shown: shown, isShared: persistence.isShared)
    }

    static func identifiers(for baby: Baby) -> [String] { CareSchedule.items.map { CareSchedule.identifier($0, baby: baby) } }

    /// Those of a log that was merged into another, or is no longer shared.
    static func leftOver(_ pending: [String], wanted: Set<String>) -> [String] {
        pending.filter { $0.hasPrefix("care.") && !wanted.contains($0) }
    }
}
