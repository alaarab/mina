import ActivityKit
import CoreData
import Foundation

/// Re-read saved state for every change, rather than replaying potentially stale
/// start/end callbacks. Serial jobs prevent a delayed start from undoing an end.
@MainActor
enum CareTimerActivities {
    private static let jobs = SerialTasks()
    /// An iCloud catch-up merges a hundred times in a row, and one logged feed
    /// writes several settings.
    private static let bursts = Throttle(interval: 1)
    private static var observers: [NSObjectProtocol] = []
    private static var expiry: Task<Void, Never>?
    /// Timers whose activity has been put up and not taken down here. One of
    /// these with nothing on screen was swiped away, and stays away.
    private static var shown: Set<UUID>?

    static func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [Notification.Name.NSManagedObjectContextDidSave,
                     .NSManagedObjectContextDidMergeChangesObjectIDs,
                     UserDefaults.didChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: nil) { [bursts] _ in
                bursts.call { Task { @MainActor in refresh() } }
            })
        }
        refresh() // Also dismiss pre-upgrade activities when no baby is selected.
    }

    static func refresh() {
        jobs.enqueue { await reconcile() }
    }

    private static func reconcile() async {
        // Off the screen's thread: it looks through all of her entries, after every save.
        let context = PersistenceController.shared.newBackgroundContext()
        let running = await context.perform {
            CareTimerPolicy(defaults: Prefs.defaults, deviceID: Prefs.deviceID)
                .running(for: Logbook.shared.currentBaby(in: context), in: context)
        }
        let ids = Set(running.map(\.id))
        var shown = (Self.shown ?? Set(Activity<CareTimerAttributes>.activities.map(\.attributes.entryID))).intersection(ids)
        defer { Self.shown = shown }
        for activity in Activity<CareTimerAttributes>.activities where !ids.contains(activity.attributes.entryID) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        for snapshot in running {
            let deadline = snapshot.startedAt.addingTimeInterval(CareTimerPolicy.maximumAge)
            let content = ActivityContent(state: CareTimerAttributes.ContentState(startedAt: snapshot.startedAt, detail: snapshot.detail), staleDate: deadline)
            // An ended activity can still be listed, and takes no more updates.
            // Counting it left nothing on the Lock Screen after Undo set a
            // stopped timer running again.
            let matches = Activity<CareTimerAttributes>.activities.filter {
                $0.attributes.entryID == snapshot.id && $0.activityState != .ended && $0.activityState != .dismissed
            }
            if let activity = matches.first {
                shown.insert(snapshot.id)
                // Each update draws the Lock Screen again.
                if activity.content.state != content.state || activity.content.staleDate != deadline { await activity.update(content) }
                for duplicate in matches.dropFirst() { await duplicate.end(nil, dismissalPolicy: .immediate) }
            } else if !shown.contains(snapshot.id), ActivityAuthorizationInfo().areActivitiesEnabled {
                let attributes = CareTimerAttributes(entryID: snapshot.id, babyName: snapshot.babyName, kind: snapshot.kind.rawValue)
                if (try? Activity.request(attributes: attributes, content: content, pushType: nil)) != nil { shown.insert(snapshot.id) }
            }
        }
        expiry?.cancel()
        if let deadline = running.map({ $0.startedAt.addingTimeInterval(CareTimerPolicy.maximumAge) }).min() {
            expiry = Task {
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
                catch { return }
                refresh()
            }
        }
    }
}
