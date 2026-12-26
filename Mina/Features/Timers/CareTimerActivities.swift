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
    private static var watching: [String: Task<Void, Never>] = [:]
    /// How the last tap on each activity went.
    private static var answers: [UUID: TimerTap.Answer] = [:]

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

    /// Off for Mina, or for every app, in iOS's own Settings.
    static var areAllowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static func refresh() {
        jobs.enqueue { await reconcile() }
    }

    /// Brings them up to date before it returns. iOS lets Mina start one from the
    /// background only while an intent runs, and may suspend it right after.
    static func settle() async {
        refresh()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            jobs.enqueue { done.resume() }
        }
    }

    /// A button on an activity: does `work`, and says there how it went.
    static func tapped(_ timer: UUID, _ work: @MainActor () -> TimerTap.Answer) async {
        // Mina can have been started before the first unlock after a restart, when it
        // couldn't read the log. This tap unlocked the phone.
        let persistence = PersistenceController.shared
        if persistence.loadError != nil { persistence.openMissingStores() }
        // Kept before anything else runs here, or what follows the save would take
        // the activity down without a word.
        let answer = work()
        answers[timer] = answer
        await settle()
        guard answer.logged != nil else { return }
        try? await Task.sleep(for: .seconds(4))
        answers[timer]?.isRead = true
        await settle()
    }

    /// Nobody sees on the phone why there is no card. In the Debug console only.
    private static func note(_ words: String) {
        #if DEBUG
        NSLog("timer card: \(words)")
        #endif
    }

    private static func watch(_ activity: Activity<CareTimerAttributes>, policy: CareTimerPolicy, until deadline: Date) {
        guard watching[activity.id] == nil else { return }
        watching[activity.id] = Task {
            let expiry = Task {
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
                catch { return }
                watching[activity.id]?.cancel()
            }
            defer { expiry.cancel(); watching[activity.id] = nil }
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled, state != .ended else { return }
                if state == .dismissed {
                    policy.didDismiss(activity.attributes.entryID)
                    return
                }
            }
        }
    }

    private static func reconcile() async {
        let persistence = PersistenceController.shared, now = Date.now
        // Off the screen's thread: it looks through all of her entries, after every save.
        let context = persistence.newBackgroundContext(), logOpened = persistence.loadError == nil
        let policy = CareTimerPolicy(defaults: Prefs.defaults, deviceID: Prefs.deviceID)
        guard persistence.privateStore != nil || persistence.sharedStore != nil, let running = await context.perform({
            policy.running(in: context, logOpened: logOpened)
        }) else {
            // Not that nothing is running: nobody can tell yet.
            for activity in Activity<CareTimerAttributes>.activities {
                guard let problem = answers[activity.attributes.entryID]?.problem else { continue }
                var state = activity.content.state
                state.problem = problem
                await activity.update(ActivityContent(state: state, staleDate: activity.content.staleDate))
            }
            return
        }
        let ids = Set(running.map(\.id))
        // Undone in Mina since: what it logged no longer holds. A tap made while the
        // log was being read is newer than `now`, and stays.
        for (id, answer) in answers where answer.logged != nil && answer.at <= now && ids.contains(id) { answers[id] = nil }
        var isUp: Set<UUID> = []
        let activities = Activity<CareTimerAttributes>.activities
        let present = Set(activities.map(\.id))
        for (id, task) in watching where !present.contains(id) { task.cancel() }
        for activity in activities {
            let id = activity.attributes.entryID, timer = running.first { $0.id == id }
            // An ended activity can still be listed, and takes no more updates.
            // Counting it left nothing on the Lock Screen after Undo set a
            // stopped timer running again.
            let status = activity.activityState
            let isOver = status == .ended || status == .dismissed
            if status == .dismissed, timer != nil { policy.didDismiss(id) }
            if timer == nil || isOver || isUp.contains(id) { watching[activity.id]?.cancel() }
            switch CareTimerPolicy.next(for: activity.content.state, isOver: isOver, running: timer, answer: answers[id], now: now, originalName: activity.attributes.babyName) {
            case .show(let state) where timer == nil || isUp.insert(id).inserted:
                let deadline = timer.map { $0.startedAt.addingTimeInterval(CareTimerPolicy.maximumAge) }
                if let deadline { watch(activity, policy: policy, until: deadline) }
                // Each update draws the Lock Screen again.
                if activity.content.state != state || activity.content.staleDate != deadline { await activity.update(ActivityContent(state: state, staleDate: deadline)) }
            case .show, .end(nil):
                note(timer == nil ? "taken down, that timer doesn't run" : "taken down, an old one of the same timer")
                await activity.end(nil, dismissalPolicy: .immediate)
            case .end(let state?): await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(now + TimerTap.Answer.shownFor))
            case .leave: break
            }
        }
        let requests = policy.requests(running: ids, active: isUp)
        for snapshot in running where requests.contains(snapshot.id) {
            let deadline = snapshot.startedAt.addingTimeInterval(CareTimerPolicy.maximumAge)
            let content = ActivityContent(state: CareTimerAttributes.ContentState(startedAt: snapshot.startedAt, detail: snapshot.detail), staleDate: deadline)
            guard areAllowed else { note("not asked for, Live Activities are off in iOS Settings"); continue }
            let attributes = CareTimerAttributes(entryID: snapshot.id, babyName: snapshot.babyName, kind: snapshot.kind.rawValue)
            do {
                let activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
                watch(activity, policy: policy, until: deadline)
                note("up")
            } catch { note("iOS says no: \(error)") }   // asked again with the next change, or once Mina is open
        }
        expiry?.cancel()
        // The words about a tap go again, too.
        let words = answers.values.filter { $0.problem != nil }.map { $0.at.addingTimeInterval(TimerTap.Answer.shownFor) }.filter { $0 > now }
        if let deadline = (running.map({ $0.startedAt.addingTimeInterval(CareTimerPolicy.maximumAge) }) + words).min() {
            expiry = Task {
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
                catch { return }
                refresh()
            }
        }
    }
}
