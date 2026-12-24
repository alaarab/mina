import Foundation

/// What Mina needs of AlarmKit, so that the bookkeeping below is tested without
/// it. `schedule` returns false when alarms aren't allowed.
struct AlarmSystem {
    /// Every alarm of Mina's that iOS holds, or nil when it can't say.
    var held: () -> [UUID]?
    var cancel: (UUID) -> Void
    var schedule: (UUID, Date, FeedAlerts.Outlook) async throws -> Bool
}

/// What this phone remembers about one baby's alarm.
///
/// Every baby has an alarm of her own, set as soon as she is fed. One alarm that
/// moved on to whoever is due next would need Mina to run between the two: with
/// twins due at 3:00 and 3:05, and the first left ringing or snoozed, nothing
/// would set the second.
struct FeedAlarmSlot {
    /// Empty for the one alarm there was up to 1.1.1, until `sync` knows whose it is.
    let babyID: String

    private enum Key: String, CaseIterable {
        case alarmID = "feedAlarmID"
        case armedFor = "feedAlarmArmedForFeed"    // the last-feed time the current alarm was built from
        case ringsAt = "feedAlarmRingsAt"
        case isBackup = "feedAlarmIsBackup"        // for a feed due in the partner's shift
        case dismissedAt = "feedAlarmDismissedAt"  // stopped, and no feed logged since
    }

    private func name(_ key: Key) -> String { babyID.isEmpty ? key.rawValue : "\(key.rawValue).\(babyID)" }
    private func value(_ key: Key) -> Any? { Prefs.defaults.object(forKey: name(key)) }
    private func set(_ value: Any?, for key: Key) { Prefs.defaults.set(value, forKey: name(key)) }

    var dismissedAt: Date? {
        get { value(.dismissedAt) as? Date }
        nonmutating set { set(newValue, for: .dismissedAt) }
    }
    private var alarmID: UUID? { (value(.alarmID) as? String).flatMap(UUID.init(uuidString:)) }
    private var armedFor: Date? { value(.armedFor) as? Date }
    private var ringsAt: Date? { value(.ringsAt) as? Date }

    func unansweredDismissal(lastFeed: Date?) -> Date? {
        guard let dismissedAt, !FeedAlarmPlan.answers(feed: lastFeed, dismissedAt: dismissedAt, armedFor: armedFor) else { return nil }
        return dismissedAt
    }

    // MARK: Which baby

    private static let knownKey = "feedAlarmBabies"

    /// The babies there were at the last look, the one Today shows first.
    static var known: [String] {
        get { Prefs.defaults.stringArray(forKey: knownKey) ?? [] }
        set { if newValue != known { Prefs.defaults.set(newValue, forKey: knownKey) } }
    }

    static var shown: FeedAlarmSlot {
        let selected = Prefs.selectedBabyID?.uuidString
        return FeedAlarmSlot(babyID: known.first { $0 == selected } ?? known.first ?? "")
    }

    /// The one that went off last.
    static func ringing(now: Date = .now) -> FeedAlarmSlot {
        known.map(FeedAlarmSlot.init(babyID:))
            .filter { ($0.ringsAt ?? .distantFuture) <= now }
            .max { ($0.ringsAt ?? .distantPast) < ($1.ringsAt ?? .distantPast) } ?? shown
    }

    // MARK: Keeping the system in step

    /// Makes the alarms iOS holds match what the log asks for each baby.
    static func sync(_ babies: [FeedAlerts.Outlook], forgetting gone: [String], with system: AlarmSystem, settingsChanged: Bool, now: Date) async {
        if let shown = babies.first { FeedAlarmSlot(babyID: shown.babyID).adoptSingleAlarm() }
        for id in gone { FeedAlarmSlot(babyID: id).forget(with: system) }
        let slots = babies.map { FeedAlarmSlot(babyID: $0.babyID) }
        // An alarm of ours that no baby's record names can't be moved or stopped.
        for id in Set(system.held() ?? []).subtracting(slots.compactMap(\.alarmID)) { system.cancel(id) }
        // Should iOS limit how many there can be, the first one due has its place.
        for baby in babies.sorted(by: { ($0.alarm.due ?? .distantFuture) < ($1.alarm.due ?? .distantFuture) }) {
            await FeedAlarmSlot(babyID: baby.babyID).sync(baby, with: system, settingsChanged: settingsChanged, now: now)
        }
    }

    private func sync(_ baby: FeedAlerts.Outlook, with system: AlarmSystem, settingsChanged: Bool, now: Date) async {
        let need = baby.alarm
        if let dismissedAt, FeedAlarmPlan.answers(feed: need.feed, dismissedAt: dismissedAt, armedFor: armedFor) { self.dismissedAt = nil }
        // An id we stored but the system no longer holds (a restored phone) is no alarm at all.
        let held = system.held()
        let armed = FeedAlarmPlan.Armed(
            feed: armedFor,
            // 1.1.1 and earlier didn't store the time; it was this feed's.
            ringsAt: ringsAt ?? need.due,
            isScheduled: alarmID.map { held?.contains($0) ?? true } ?? false,
            isBackup: value(.isBackup) as? Bool ?? false,
            isDismissed: dismissedAt != nil)
        let step = FeedAlarmPlan.step(for: need, armed: armed, now: now, settingsChanged: settingsChanged)
        if step == .keep { return }
        if let alarmID { system.cancel(alarmID) }
        set(nil, for: .alarmID)
        set(nil, for: .ringsAt)
        set(need.feed, for: .armedFor)
        guard case .arm(let date) = step else { return }
        let id = UUID()
        do {
            guard try await system.schedule(id, date, baby) else { return }
            set(id.uuidString, for: .alarmID)
            set(date, for: .ringsAt)
            set(!need.onDutyThen, for: .isBackup)
        } catch {
            NSLog("feed alarm: \(error)")
        }
    }

    /// Stopped by hand: this baby's alarm only.
    func stop(with system: AlarmSystem, now: Date = .now) {
        dismissedAt = now
        if let alarmID { system.cancel(alarmID) }
        set(nil, for: .alarmID)
    }

    /// Her log has left this phone, or was merged into the other parent's.
    private func forget(with system: AlarmSystem) {
        if let alarmID { system.cancel(alarmID) }
        for key in Key.allCases { set(nil, for: key) }
    }

    /// The one alarm there was up to 1.1.1 rang for the baby Today showed.
    private func adoptSingleAlarm() {
        let single = FeedAlarmSlot(babyID: "")
        guard !babyID.isEmpty else { return }
        for key in Key.allCases {
            guard let old = single.value(key) else { continue }
            set(old, for: key)
            single.set(nil, for: key)
        }
    }
}
