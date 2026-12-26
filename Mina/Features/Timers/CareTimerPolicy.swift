import CoreData
import Foundation

/// Device-local consent and eligibility; never changes the family's sleep log.
struct CareTimerPolicy {
    static let sleepKey = "liveActivity.sleep.enabled"
    static let nursingKey = "liveActivity.nursing.enabled"
    private static let dismissedKey = "liveActivity.dismissed"
    static let maximumAge: TimeInterval = 8 * 60 * 60

    let defaults: UserDefaults
    let deviceID: String

    static func key(for kind: EntryKind) -> String { kind == .sleep ? sleepKey : nursingKey }

    func setEnabled(_ enabled: Bool, for kind: EntryKind, now: Date = .now) {
        let key = Self.key(for: kind)
        defaults.set(enabled ? now : nil, forKey: key + ".since")
        defaults.set(enabled, forKey: key)
    }

    private var dismissed: Set<UUID> {
        get { Set((defaults.stringArray(forKey: Self.dismissedKey) ?? []).compactMap(UUID.init(uuidString:))) }
        nonmutating set {
            if newValue != dismissed { defaults.set(newValue.map(\.uuidString), forKey: Self.dismissedKey) }
        }
    }

    func didDismiss(_ id: UUID) { dismissed.insert(id) }

    func requests(running: Set<UUID>, active: Set<UUID>) -> Set<UUID> {
        dismissed.formIntersection(running)
        return running.subtracting(active).subtracting(dismissed)
    }

    enum Next: Equatable { case show(CareTimerAttributes.ContentState), end(CareTimerAttributes.ContentState?), leave }

    /// What becomes of an activity on screen. `running` is its timer, if that still
    /// goes, `isOver` whether the activity has ended and only stands there.
    static func next(for state: CareTimerAttributes.ContentState, isOver: Bool, running: TimerSnapshot?, answer: TimerTap.Answer?, now: Date, originalName: String? = nil) -> Next {
        let answer = answer.flatMap { now.timeIntervalSince($0.at) < TimerTap.Answer.shownFor ? $0 : nil }
        if let running {
            // Running again, after Undo in Mina. That one takes no more updates.
            let name: String? = originalName.flatMap { $0 == running.babyName ? nil : running.babyName }
            return isOver ? .end(nil) : .show(.init(startedAt: running.startedAt, detail: running.detail, problem: answer?.problem, babyName: name))
        }
        guard let answer, let logged = answer.logged else { return .end(nil) }
        if isOver { return .leave }
        let last = CareTimerAttributes.ContentState(startedAt: state.startedAt, detail: answer.detail, logged: logged)
        return answer.isRead ? .end(last) : .show(last)
    }

    /// Those of the child Mina shows. Nil when nobody can tell, because her log didn't open.
    func running(in context: NSManagedObjectContext, logbook: Logbook = .shared, logOpened: Bool, now: Date = .now) -> [TimerSnapshot]? {
        let baby = logbook.currentBaby(in: context)
        guard baby != nil || logOpened, logbook.knowsWhichBaby(in: context, logOpened: logOpened) else { return nil }
        return running(for: baby, in: context, now: now)
    }

    func running(for baby: Baby?, in context: NSManagedObjectContext, now: Date = .now) -> [TimerSnapshot] {
        guard let baby else { return [] }
        return [EntryKind.sleep, .nursing].compactMap { kind in
            let key = Self.key(for: kind)
            guard defaults.bool(forKey: key), let since = defaults.object(forKey: key + ".since") as? Date else { return nil }
            let running = kind == .sleep ? Logbook.shared.ongoingSleep(for: baby, in: context) : Logbook.shared.ongoingNursing(for: baby, in: context)
            guard let entry = running, canShow(entry, now: now), let start = entry.startedAt, start >= since else { return nil }
            return TimerSnapshot(entry)
        }
    }

    func canShow(_ timer: LogEntry, now: Date) -> Bool {
        guard timer.deviceID == deviceID, let start = timer.startedAt else { return false }
        return start <= now && now.timeIntervalSince(start) < Self.maximumAge
    }
}
