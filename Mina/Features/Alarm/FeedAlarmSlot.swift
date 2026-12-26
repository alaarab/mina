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
        case babyName = "feedAlarmBabyName"
        case armedFor = "feedAlarmArmedForFeed"    // the last-feed time the current alarm was built from
        case entry = "feedAlarmEntry"              // the id of that feed, whose time may be corrected
        case ringsAt = "feedAlarmRingsAt"
        case isBackup = "feedAlarmIsBackup"        // for a feed due in the partner's shift
        case turn = "feedAlarmTurn"                // whose that feed was at the last look
        case hands = "feedAlarmHands"              // what decided that
        case dismissedAt = "feedAlarmDismissedAt"  // stopped, and no feed logged since
        case isStopped = "feedAlarmIsStopped"      // the last one; a backup may have been set after it
    }

    private func name(_ key: Key) -> String { babyID.isEmpty ? key.rawValue : "\(key.rawValue).\(babyID)" }
    private func value(_ key: Key) -> Any? { Prefs.defaults.object(forKey: name(key)) }
    private func set(_ value: Any?, for key: Key) { Prefs.defaults.set(value, forKey: name(key)) }

    var dismissedAt: Date? {
        get { value(.dismissedAt) as? Date }
        nonmutating set { set(newValue, for: .dismissedAt) }
    }
    /// Nil when iOS turned the last one down.
    var alarmID: UUID? { (value(.alarmID) as? String).flatMap(UUID.init(uuidString:)) }
    private var armedFor: Date? { value(.armedFor) as? Date }
    private var ringsAt: Date? { value(.ringsAt) as? Date }
    private var isStopped: Bool { value(.isStopped) as? Bool ?? (dismissedAt != nil) }

    func covers(_ need: FeedAlarmPlan.Need) -> Bool {
        guard alarmID != nil || isStopped else { return false }
        return FeedAlarmPlan.isSameFeed(need, .init(feed: armedFor, entry: value(.entry) as? String))
    }

    /// The alarm last set for her, if iOS still has it.
    func scheduled(among held: [UUID]) -> (id: UUID, date: Date, turn: FeedAlarmPlan.Turn?)? {
        guard let alarmID, held.contains(alarmID), let ringsAt else { return nil }
        return (alarmID, ringsAt, (value(.turn) as? String).flatMap(FeedAlarmPlan.Turn.init(rawValue:)))
    }

    func wasStopped(for need: FeedAlarmPlan.Need) -> Bool { isStopped && covers(need) }

    func unansweredDismissal(lastFeed: Date?) -> Date? {
        guard let dismissedAt, !FeedAlarmPlan.answers(feed: lastFeed, dismissedAt: dismissedAt, armedFor: armedFor) else { return nil }
        return dismissedAt
    }

    // MARK: Which baby

    private static let knownKey = "feedAlarmBabies"
    private static let wantedKey = "feedAlarmWanted"

    static var lastWanted: [String: Bool] {
        Prefs.defaults.dictionary(forKey: wantedKey) as? [String: Bool] ?? [:]
    }

    /// The babies there were at the last look, the one Today shows first.
    static var known: [String] {
        get { Prefs.defaults.stringArray(forKey: knownKey) ?? [] }
        set { if newValue != known { Prefs.defaults.set(newValue, forKey: knownKey) } }
    }

    /// The known babies whose log has left this phone. While part of the log
    /// can't be opened, one that is missing is only unread, and keeps her alarm.
    static func gone(from babies: [FeedAlerts.Outlook], logOpened: Bool) -> [String] {
        logOpened ? known.filter { id in !babies.contains { $0.babyID == id } } : []
    }

    static func remember(_ babies: [FeedAlerts.Outlook], logOpened: Bool) {
        let read = babies.map(\.babyID)
        known = read + (logOpened ? [] : known.filter { !read.contains($0) })
        guard logOpened else { return }
        if read.count == 1, let id = read.first, Prefs.feedAlertChoices[id] == false {
            Prefs.feedAlertChoices[id] = nil
        }
        let wanted = babies.reduce(into: [String: Bool]()) { $0[$1.babyID] = $1.isWanted }
        if wanted != lastWanted { Prefs.defaults.set(wanted, forKey: wantedKey) }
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

    /// Makes the alarms iOS holds match what the log asks for each baby. With
    /// part of the log closed, an alarm that belongs to none of them may be hers
    /// whose log it is, and is left alone.
    static func sync(_ babies: [FeedAlerts.Outlook], forgetting gone: [String], with system: AlarmSystem, settingsChanged: Bool, logOpened: Bool = true, now: Date) async {
        for id in gone { FeedAlarmSlot(babyID: id).forget(with: system) }
        if logOpened {
            if let shown = babies.first { FeedAlarmSlot(babyID: shown.babyID).adoptSingleAlarm() }
            let slots = babies.map { FeedAlarmSlot(babyID: $0.babyID) }
            // An alarm of ours that no baby's record names can't be moved or stopped.
            for id in Set(system.held() ?? []).subtracting(slots.compactMap(\.alarmID)) { system.cancel(id) }
        }
        // Should iOS limit how many there can be, the first one due has its place.
        for baby in babies.sorted(by: { ($0.alarm.due ?? .distantFuture) < ($1.alarm.due ?? .distantFuture) }) {
            await FeedAlarmSlot(babyID: baby.babyID).sync(baby, with: system, settingsChanged: settingsChanged, now: now)
        }
    }

    private func sync(_ baby: FeedAlerts.Outlook, with system: AlarmSystem, settingsChanged: Bool, now: Date) async {
        var baby = baby
        let need = baby.alarm
        // An id we stored but the system no longer holds (a restored phone) is no alarm at all.
        let held = system.held()
        let isScheduled = alarmID.map { held?.contains($0) ?? true } ?? false
        let armed = FeedAlarmPlan.Armed(
            feed: armedFor,
            entry: value(.entry) as? String,
            // 1.1.1 and earlier didn't store the time; it was this feed's, unless it
            // was stopped.
            ringsAt: ringsAt ?? (isStopped ? nil : need.due),
            isScheduled: isScheduled,
            isBackup: value(.isBackup) as? Bool ?? false,
            turn: (value(.turn) as? String).flatMap(FeedAlarmPlan.Turn.init(rawValue:)),
            hands: value(.hands) as? String,
            isDismissed: isStopped)
        if let dismissedAt, FeedAlarmPlan.answers(feed: need.feed, dismissedAt: dismissedAt, armedFor: armedFor) { self.dismissedAt = nil }
        let turn = FeedAlarmPlan.turn(for: need, armed: armed, now: now)
        var step = FeedAlarmPlan.step(for: need, armed: armed, now: now, settingsChanged: settingsChanged)
        let oldName = value(.babyName) as? String
        var replacing: UUID?
        if step == .keep, isScheduled, let oldName, oldName != baby.babyName, let date = ringsAt, date > now {
            // Keep the working alarm if iOS refuses the new name.
            replacing = alarmID
            step = .arm(date)
        }
        if step == .keep {
            if isScheduled, oldName == nil { set(baby.babyName, for: .babyName) }
            if armed.turn != turn { set(turn?.rawValue, for: .turn) }
            if armed.hands != need.hands { set(need.hands, for: .hands) }
            return
        }
        if replacing == nil {
            if let alarmID { system.cancel(alarmID) }
            set(nil, for: .alarmID)
            set(nil, for: .ringsAt)
        }
        if case .arm(let date) = step {
            if turn == .handedOff { baby.alarm.partner = baby.unnamedOther }
            let id = UUID()
            do {
                // What iOS turns down is looked at again next time, as if it were new.
                guard try await Self.schedule(id, date, baby, with: system) else { return }
            } catch {
                NSLog("feed alarm: \(error)")
                return
            }
            if let replacing { system.cancel(replacing) }
            set(id.uuidString, for: .alarmID)
            set(baby.babyName, for: .babyName)
            set(date, for: .ringsAt)
            set(turn?.isBackup ?? false, for: .isBackup)
        }
        set(need.feed, for: .armedFor)
        set(need.entry, for: .entry)
        set(turn?.rawValue, for: .turn)
        set(need.hands, for: .hands)
        set(false, for: .isStopped)
    }

    /// Twice, if need be: "next time" may not come before she is due. A parent who
    /// logs the feed and goes to bed saves nothing else.
    private static func schedule(_ id: UUID, _ date: Date, _ baby: FeedAlerts.Outlook, with system: AlarmSystem) async throws -> Bool {
        do { return try await system.schedule(id, date, baby) } catch {
            NSLog("feed alarm, trying again: \(error)")
            return try await system.schedule(id, date, baby)
        }
    }

    /// Stopped by hand: this baby's alarm only, and only the one that rang. iOS can
    /// start Mina for this tap, and by then the alarm may have moved on to a feed
    /// the partner has logged since. 1.1.1 didn't store when it rings.
    func stop(with system: AlarmSystem, now: Date = .now) {
        guard ringsAt.map({ $0 <= now }) ?? (alarmID != nil) else { return }
        dismissedAt = now
        set(true, for: .isStopped)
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
