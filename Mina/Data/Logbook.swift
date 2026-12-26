import CoreData
import Foundation
import WidgetKit

/// The one door into the log. Drafts and snapshots carry entries in and out of
/// Core Data as plain values, and `Logbook` owns every write so the app, the
/// widgets and Siri agree on how an entry is made, which store it lands in, and
/// who gets credit for the 3 AM feed. It also owns what happens after a write
/// (the alarm, the digest, the widgets) and the two small helpers at the
/// bottom that keep a burst of writes from doing that work a hundred times.

// MARK: Values

/// What a new or edited entry looks like before it touches Core Data.
struct EntryDraft: Equatable {
    var kind: EntryKind
    var startedAt: Date = .now
    var endedAt: Date? = nil
    var amountML: Double = 0
    var side: NursingSide? = nil
    var diaper: DiaperKind? = nil
    var note: String = ""
    var loggedBy: String = Prefs.yourName
    var weightGrams: Double = 0
    var lengthCM: Double = 0
    var headCM: Double = 0
    var temperatureC: Double = 0
    var label: String = ""
    /// A prepared picture (notes and milestones); nil clears the entry's photo.
    var photo: EntryPhoto? = nil

    init(kind: EntryKind, startedAt: Date = .now) {
        self.kind = kind
        self.startedAt = startedAt
    }

    init(entry: LogEntry) {
        kind = entry.kind
        startedAt = entry.startedAt ?? .now
        endedAt = entry.endedAt
        amountML = entry.amountML
        side = entry.side
        diaper = entry.diaper
        note = entry.note ?? ""
        loggedBy = entry.loggedBy ?? ""
        weightGrams = entry.weightGrams
        lengthCM = entry.lengthCM
        headCM = entry.headCM
        temperatureC = entry.temperatureC
        label = entry.label ?? ""
        // Without its full picture an entry still has the small one. Read as no
        // photo, saving any other change would take that away too.
        if let thumb = entry.photoThumb { photo = EntryPhoto(full: entry.photo ?? thumb, thumb: thumb) }
    }
}

/// A value copy of an entry, safe to carry out of a Core Data context.
struct EntrySnapshot {
    let id: UUID?
    let kind: EntryKind
    let startedAt: Date
    let endedAt: Date?
    let amountML: Double
    let side: NursingSide?
    let diaper: DiaperKind?
    let babyName: String
    let title: String

    init(entry: LogEntry) {
        id = entry.id
        kind = entry.kind
        startedAt = entry.startedAt ?? .now
        endedAt = entry.endedAt
        amountML = entry.amountML
        side = entry.side
        diaper = entry.diaper
        babyName = entry.baby?.displayName ?? "Baby"
        title = entry.title(unit: Prefs.unit)
    }
}

/// Her newest weight, and what she was born with where the log has it.
struct LoggedWeight: Equatable {
    let grams: Double
    let at: Date
    let birth: BirthWeight?

    /// As `Logbook.latestWeight`, for a screen that has all of them, newest first.
    static func newest(of entries: [LogEntry], birthDate: Date?) -> LoggedWeight? {
        guard let entry = entries.first(where: { $0.kind == .growth && $0.weightGrams > 0 }) else { return nil }
        return LoggedWeight(grams: entry.weightGrams, at: entry.startedAt ?? .distantPast, birth: BirthWeight.find(in: entries, birthDate: birthDate))
    }
}

/// What she weighed at birth, as far as the log says.
///
/// Nothing marks an entry as that, so it goes by the day alone: the first weight
/// from her birthday, or else the first from the day after, for a birth near
/// midnight and a number written down the next morning. Without either there is
/// none, and nothing is said: by the third day she has lost some, and held against
/// that she would seem better off than she is. So can she against one from the day
/// after, which is why what is shown names the day.
struct BirthWeight: Equatable {
    let grams: Double
    let at: Date
    let isFromHerBirthday: Bool

    static func find(in entries: [LogEntry], birthDate: Date?, calendar: Calendar = .current) -> BirthWeight? {
        guard let birthDate else { return nil }
        let weights = entries.compactMap { entry -> (day: Int, at: Date, grams: Double)? in
            guard entry.kind == .growth, entry.weightGrams > 0, let at = entry.startedAt else { return nil }
            return (ChildAge.days(birthDate: birthDate, on: at, calendar: calendar), at, entry.weightGrams)
        }
        let first = [0, 1].lazy.compactMap { day in weights.filter { $0.day == day }.min { $0.at < $1.at } }.first
        return first.map { BirthWeight(grams: $0.grams, at: $0.at, isFromHerBirthday: $0.day == 0) }
    }

    /// Whether she weighs less. Half an ounce is no loss: that much goes when a
    /// weight in kilograms is told to a parent in whole ounces.
    func isMore(than other: Double) -> Bool { grams - other > Measure.gramsPerOunce / 2 }
}

/// The small, sendable value the app uses to keep a running timer mirrored in
/// a Live Activity without carrying a managed object across actors.
struct TimerSnapshot: Sendable {
    let id: UUID
    let kind: EntryKind
    let babyName: String
    let startedAt: Date
    let detail: String

    init?(_ entry: LogEntry) {
        guard let id = entry.id, let startedAt = entry.startedAt,
              entry.kind == .sleep || entry.kind == .nursing else { return nil }
        self.id = id
        kind = entry.kind
        babyName = entry.baby?.displayName ?? "Baby"
        self.startedAt = startedAt
        if entry.kind == .nursing {
            let segment = (entry.label ?? "").split(separator: "|").last?.split(separator: ":").first.map(String.init)
            detail = segment.flatMap(NursingSide.init(rawValue:))?.title ?? entry.side?.title ?? "Nursing"
        } else {
            detail = "Sleeping"
        }
    }
}

// MARK: Errors

enum LogbookError: Error, LocalizedError, CustomLocalizedStringResourceConvertible {
    case notSetUp
    case ambiguous
    case viewOnly
    case logGone
    case entryGone

    var errorDescription: String? {
        switch self {
        case .notSetUp: return "Open Mina and set up your baby first."
        case .ambiguous: return "Which baby? Pick one in Mina, under Settings, or name one: “log a bottle for Olivia in Mina”."
        case .viewOnly: return "You can only view the shared log, so this wasn't saved. Ask the parent who shared the log to open Settings → Sharing on their phone and let you make changes."
        case .logGone: return "That log is no longer on this phone, so nothing was changed."
        case .entryGone: return "This entry was deleted on another phone."
        }
    }
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSetUp: return "Open Mina and set up your baby first."
        case .ambiguous: return "Which baby? Pick one in Mina, under Settings, or name one: “log a bottle for Olivia in Mina”."
        case .viewOnly: return "You can only view the shared log, so this wasn't saved. Ask the parent who shared the log to open Settings → Sharing on their phone and let you make changes."
        case .logGone: return "That log is no longer on this phone, so nothing was changed."
        case .entryGone: return "This entry was deleted on another phone."
        }
    }
}

/// This parent's own log couldn't be opened, and one that the other parent
/// shares could. A new baby would go into that one, and be on their phone.
struct OwnLogClosed: LocalizedError {
    /// Tries once more first. Call it on the main thread.
    static func open(_ persistence: PersistenceController) throws -> NSPersistentStore {
        if persistence.privateStore == nil { persistence.openMissingStores() }
        guard let store = persistence.privateStore else { throw OwnLogClosed() }
        return store
    }

    var errorDescription: String? {
        "Mina couldn't open the place on this phone for your own logs, so no log was started. Close Mina in the app switcher and open it again, and check that your phone has free storage. Then try once more. Don't delete Mina: entries that haven't reached iCloud are only on this phone."
    }
}

// MARK: Logbook

/// Every write goes through here so the app and Siri agree on how entries are
/// made, which store they live in, and who gets credit for the 3 AM feed.
///
/// Unchecked because its only stored property is a `let`, and the Core Data
/// work it hands off is already confined by `context.perform`. Siri runs its
/// intents off the main actor, so the type has to cross that boundary.
final class Logbook: @unchecked Sendable {
    static let shared = Logbook(persistence: .shared)

    let persistence: PersistenceController
    init(persistence: PersistenceController) { self.persistence = persistence }

    /// Saves, or takes the change back out and says why. Every screen shares one
    /// context, so a change left in it after a failed save goes out with the
    /// next one: "couldn't save", Bottle again, and both bottles are logged.
    static func commit(_ context: NSManagedObjectContext) throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Core Data takes whatever a view-only partner logs and iCloud turns it
    /// down later, so the feed shows on their phone and never on the other.
    func requireWriteAccess(to baby: Baby) throws {
        if persistence.isViewOnly(baby) { throw LogbookError.viewOnly }
    }

    // MARK: Baby

    func currentBaby(in context: NSManagedObjectContext) -> Baby? {
        let babies = (try? context.fetch(Baby.request())) ?? []
        return persistence.preferredBaby(from: babies)
    }

    /// `birthDate` is any moment of the day a parent picked on this phone.
    @discardableResult
    func createBaby(name: String, birthDate: Date, in context: NSManagedObjectContext) throws -> Baby {
        let store = try OwnLogClosed.open(persistence)
        givePhonesGoals(in: context)   // to a child who is here already, before a new one is picked
        // The model above names "Baby" as this exact class, so the cast holds.
        let baby = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: context) as! Baby
        baby.id = UUID()
        baby.name = name
        baby.birthDate = ChildAge.birthday(picked: birthDate)
        context.assign(baby, to: store)
        try Self.commit(context)
        Prefs.keepUnits()
        return baby
    }

    // MARK: Entries

    @discardableResult
    func add(_ draft: EntryDraft, to baby: Baby, in context: NSManagedObjectContext, save: Bool = true) throws -> LogEntry {
        try requireWriteAccess(to: baby)
        // The model above names "LogEntry" as this exact class, so the cast holds.
        let entry = NSEntityDescription.insertNewObject(forEntityName: "LogEntry", into: context) as! LogEntry
        entry.id = UUID()
        entry.createdAt = .now
        entry.deviceID = Prefs.deviceID
        apply(draft, to: entry)
        // Only `startNursing` starts a timer, and it always writes a side log.
        // "Mina nursed on the left" has no end because nobody said how long it
        // took; left open it would count up as a session that never stops.
        if entry.isOngoingNursing, Self.sideLog(of: entry).isEmpty { entry.endedAt = entry.startedAt }
        entry.baby = baby
        // A shared baby lives in the shared store; its entries must too.
        if let store = baby.objectID.persistentStore { context.assign(entry, to: store) }
        guard save else { return entry }
        try Self.commit(context)
        Self.rememberForUndo(entry)
        Self.loggedHere?(entry, context)
        didChangeEntries(for: baby, in: context, feedChanged: draft.kind.setsTheAlarm)
        if entry.endedAt == nil, let timer = TimerSnapshot(entry) { Self.timerChanged?(timer, false) }
        return entry
    }

    /// The after-save work: re-arm the feed alarm, work out the side to start on,
    /// refresh the digest, reload the widgets. `add` runs it once per entry; bulk paths (import, merge,
    /// the demo seed, a Nanit sync) save with `save: false` and call this once
    /// at the end, so a hundred entries don't schedule a hundred alarms.
    func didChangeEntries(for baby: Baby, in context: NSManagedObjectContext, feedChanged: Bool = true) {
        if feedChanged { rearmFeedAlarm(for: baby, in: context) }
        refreshNursingSide(in: context)
        Self.anyEntryLogged?(baby, context)
        Self.widgetsChanged()
    }

    func apply(_ draft: EntryDraft, to entry: LogEntry) {
        // A kind, side or diaper only a newer version knows reads as a note, or
        // as nothing. Writing that back would make it one on both phones, so
        // these are written only when the draft says something else.
        let changesKind = entry.kindRaw == nil || entry.kind != draft.kind
        if changesKind { entry.kind = draft.kind }
        entry.startedAt = draft.startedAt
        entry.endedAt = draft.endedAt
        entry.amountML = draft.amountML
        if changesKind || entry.side != draft.side { entry.side = draft.kind == .nursing || draft.kind == .pumping ? draft.side : nil }
        if changesKind || entry.diaper != draft.diaper { entry.diaper = draft.kind == .diaper ? draft.diaper : nil }
        entry.weightGrams = draft.weightGrams
        entry.lengthCM = draft.lengthCM
        entry.headCM = draft.headCM
        entry.temperatureC = draft.temperatureC
        let label = draft.label.trimmingCharacters(in: .whitespaces)
        entry.label = label.isEmpty ? nil : label
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.note = note.isEmpty ? nil : note
        let by = draft.loggedBy.trimmingCharacters(in: .whitespaces)
        entry.loggedBy = by.isEmpty ? nil : by
        // Compare thumbnails, not the full blobs: reading `entry.photo` pulls
        // the external file, and a same-thumb picture is the same picture.
        if entry.photoThumb != draft.photo?.thumb {
            entry.photo = draft.photo?.full
            entry.photoThumb = draft.photo?.thumb
        }
    }

    /// The partner can delete an entry while it is open here. Core Data raises
    /// an exception when it is deleted again, and nothing in Mina catches those.
    func requireEntry(_ entry: LogEntry) throws {
        if entry.isDeleted || entry.managedObjectContext == nil { throw LogbookError.entryGone }
    }

    func delete(_ entry: LogEntry, in context: NSManagedObjectContext) throws {
        try requireEntry(entry)
        let baby = entry.baby
        if let baby { try requireWriteAccess(to: baby) }
        let kind = entry.kind
        let timer = entry.endedAt == nil ? TimerSnapshot(entry) : nil
        context.delete(entry)
        try Self.commit(context)
        if let baby { didChangeEntries(for: baby, in: context, feedChanged: kind.setsTheAlarm) }
        else { Self.widgetsChanged() }
        if let timer { Self.timerChanged?(timer, true) }
    }

    /// Widgets show the last feed and today's counts; tell them when those move.
    /// In the app, a burst of saves (an iCloud catch-up, an import) becomes one
    /// reload now and one after the burst; a widget's own tap reloads at once,
    /// since its process may not live long enough for a delayed one.
    static func widgetsChanged() {
        if PersistenceController.isExtension {
            reloadWidgetsAndControls()
            return
        }
        widgetReloads.call {
            reloadWidgetsAndControls()
            EntryIndex.refresh()
        }
    }

    /// The Control Center buttons show the same running timers as the widgets.
    private static func reloadWidgetsAndControls() {
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) { ControlCenter.shared.reloadAllControls() }
    }

    /// Off the main queue: neither a widget reload nor kicking off the
    /// Spotlight rebuild needs it, and every save would otherwise put a block
    /// on the queue the view context runs on.
    private static let widgetReloads = Throttle(interval: 1, queue: DispatchQueue(label: "mina.widget-reloads"))

    func entries(for baby: Baby, from start: Date, to end: Date? = nil, in context: NSManagedObjectContext) -> [LogEntry] {
        (try? context.fetch(LogEntry.request(for: baby, from: start, to: end))) ?? []
    }

    // MARK: Running timers

    /// A timer still open after this long was forgotten, not running.
    static let forgottenAfter = OpenTimers.forgottenAfter

    /// The timer going right now: the newest entry of its kind, if nobody has
    /// ended it. Two phones that were offline can each have started one, so an
    /// open entry behind a newer one is a leftover and doesn't mean she's asleep.
    private func running(_ kind: EntryKind, for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, kind.rawValue)
        // Same start on both phones: the one that has ended wins.
        request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: false), NSSortDescriptor(key: "endedAt", ascending: false)]
        request.fetchLimit = 1
        guard let newest = try? context.fetch(request).first, newest.endedAt == nil else { return nil }
        return newest
    }

    private func openTimers(_ kind: EntryKind, for baby: Baby, in context: NSManagedObjectContext) throws -> [LogEntry] {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND endedAt == nil", baby, kind.rawValue)
        return try context.fetch(request)
    }

    /// When a leftover timer ended, as far as anyone can tell: by the time the
    /// next one of its kind started. Two phones timing one nap then add up to
    /// that nap. When the next one is too far off to go by, the length is
    /// unknown and the entry keeps only what was recorded.
    private func leftoverEnd(of entry: LogEntry, for baby: Baby, by date: Date, in context: NSManagedObjectContext) throws -> Date {
        let start = entry.startedAt ?? date
        let log = Self.sideLog(of: entry)
        // Nursing with no side log was never a timer; see `add`.
        if entry.kind == .nursing, log.isEmpty { return start }
        let recorded = max(start, log.last?.since ?? start)
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt >= %@", baby, entry.kind.rawValue, start as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: true)]
        request.fetchLimit = 2
        guard let next = try context.fetch(request).first(where: { $0 != entry })?.startedAt else { return recorded }
        let longest: TimeInterval = entry.kind == .sleep ? 16 * 3600 : 2 * 3600
        return next.timeIntervalSince(start) <= longest ? max(recorded, min(next, date)) : recorded
    }

    // MARK: Sleep timer

    func ongoingSleep(for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        running(.sleep, for: baby, in: context)
    }

    /// She's awake: ends the running sleep and any leftover behind it, or the
    /// leftover would come straight back as "asleep". Returns the running one.
    @discardableResult
    func endSleep(for baby: Baby, at date: Date = .now, in context: NSManagedObjectContext) throws -> LogEntry? {
        let sleep = ongoingSleep(for: baby, in: context)
        let open = try openTimers(.sleep, for: baby, in: context)
        guard !open.isEmpty else { return nil }
        try requireWriteAccess(to: baby)
        let timers = open.compactMap(TimerSnapshot.init)
        let ends = try open.map { entry -> Date in
            guard entry == sleep else { return try leftoverEnd(of: entry, for: baby, by: date, in: context) }
            let start = entry.startedAt ?? date
            return date.timeIntervalSince(start) > Self.forgottenAfter ? start : max(date, start)
        }
        for (entry, end) in zip(open, ends) { entry.endedAt = end }
        try Self.commit(context)
        // Every after-save hook, not just the widgets: a Watch still showing
        // her asleep would start a new sleep on the next "Woke up".
        didChangeEntries(for: baby, in: context, feedChanged: false)
        for timer in timers { Self.timerChanged?(timer, true) }
        return sleep
    }

    // MARK: Nursing timer

    func ongoingNursing(for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        running(.nursing, for: baby, in: context).flatMap { Self.sideLog(of: $0).isEmpty ? nil : $0 }
    }

    /// Starts the timer on one side. `label` accumulates the per-side split.
    @discardableResult
    func startNursing(side: NursingSide, for baby: Baby, at date: Date = .now, in context: NSManagedObjectContext) throws -> LogEntry {
        if let running = ongoingNursing(for: baby, in: context) {
            // Today stops showing a timer from days ago, so handing that one
            // back would leave the Nurse button doing nothing at all.
            guard date.timeIntervalSince(running.startedAt ?? date) > Self.forgottenAfter else { return running }
            try requireWriteAccess(to: baby)
            finishNursing(running, at: try leftoverEnd(of: running, for: baby, by: date, in: context))
        }
        var draft = EntryDraft(kind: .nursing, startedAt: date)
        draft.side = side
        draft.label = "\(side.rawValue):\(Int(date.timeIntervalSince1970))"
        return try add(draft, to: baby, in: context)
    }

    /// The running timer's side log, "left:1780000000|right:1780000480", as values.
    static func sideLog(of entry: LogEntry) -> [(side: NursingSide, since: Date)] { OpenTimers.sideLog(of: entry) }

    /// Records the side change; the entry's side becomes `both`.
    func switchNursingSide(_ entry: LogEntry, at date: Date = .now, in context: NSManagedObjectContext) throws {
        // The entry's own side is `both` from the first switch on, so the side
        // she is on now has to come from the log.
        guard entry.isOngoingNursing, let current = Self.sideLog(of: entry).last?.side ?? entry.side else { return }
        if let baby = entry.baby { try requireWriteAccess(to: baby) }
        let next: NursingSide = current == .left ? .right : .left
        entry.label = (entry.label ?? "") + "|\(next.rawValue):\(Int(date.timeIntervalSince1970))"
        entry.side = .both
        try Self.commit(context)
        Self.widgetsChanged()   // they show the side she is on, and since when
        if let timer = TimerSnapshot(entry) { Self.timerChanged?(timer, false) }
    }

    /// Ends this timer now, and any leftover that started before it.
    @discardableResult
    func endNursing(_ entry: LogEntry, at date: Date = .now, startingAt correctedStart: Date? = nil, in context: NSManagedObjectContext) throws -> LogEntry {
        guard entry.isOngoingNursing else { return entry }
        if let baby = entry.baby { try requireWriteAccess(to: baby) }
        refreshNursingSide(in: context) // Settles the side for the sessions before this one.
        let start = entry.startedAt ?? date
        let forgotten = date.timeIntervalSince(start) > Self.forgottenAfter
        var ends = [(entry, forgotten ? Self.sideLog(of: entry).last?.since ?? start : date)]
        if let baby = entry.baby {
            for leftover in try openTimers(.nursing, for: baby, in: context) where leftover != entry && (leftover.startedAt ?? .distantPast) <= start {
                let end = try leftoverEnd(of: leftover, for: baby, by: date, in: context)
                ends.append((leftover, min(end, correctedStart ?? end)))
            }
        }
        if let correctedStart { entry.startedAt = correctedStart }
        // Nursing told to Siri on 1.1.1 is open as well, but was never a timer.
        let timers = ends.filter { $0.0 == entry || !Self.sideLog(of: $0.0).isEmpty }.compactMap { TimerSnapshot($0.0) }
        if let correctedStart {
            ends.removeAll { timer, _ in
                guard timer != entry, let began = timer.startedAt, began >= correctedStart, began <= date,
                      !Self.sideLog(of: timer).isEmpty else { return false }
                let sides = (Self.sideLog(of: timer) + Self.sideLog(of: entry)).sorted { $0.since < $1.since }
                entry.label = sides.map { "\($0.side.rawValue):\(Int($0.since.timeIntervalSince1970))" }.joined(separator: "|")
                if timer.side != entry.side { entry.side = .both }
                if let note = timer.note, note != entry.note {
                    entry.note = [entry.note, note].compactMap { $0 }.joined(separator: "\n")
                }
                context.delete(timer)
                return true
            }
        }
        for (timer, end) in ends { finishNursing(timer, at: end) }
        try Self.commit(context)
        if let baby = entry.baby { didChangeEntries(for: baby, in: context, feedChanged: correctedStart != nil) }
        else { Self.widgetsChanged() }
        for timer in timers { Self.timerChanged?(timer, true) }
        return entry
    }

    /// Sets the end and turns the raw side log into "left 8m · right 6m", with
    /// the side she finished on last.
    func finishNursing(_ entry: LogEntry, at date: Date) {
        var log = Self.sideLog(of: entry)
        let start = entry.startedAt ?? date, end = max(date, start)
        if !log.isEmpty { log[0].since = start }
        var totals: [NursingSide: TimeInterval] = [:], last: NursingSide?
        for (index, segment) in log.enumerated() {
            let next = index + 1 < log.count ? log[index + 1].since : nil
            // An end set by hand can come before the last switch, and a corrected
            // start after the first. She was never on that side in this session.
            guard segment.since <= end, next.map({ $0 > start }) ?? true else { continue }
            totals[segment.side, default: 0] += min(next ?? end, end).timeIntervalSince(max(segment.since, start))
            last = segment.side
        }
        entry.endedAt = end
        if entry.side == .both, totals.count == 1 { entry.side = last }
        var finishes = Prefs.defaults.stringArray(forKey: Self.nursingFinishesKey) ?? []
        Self.setFinish(last, of: entry, in: &finishes)
        Prefs.defaults.set(finishes, forKey: Self.nursingFinishesKey)
        let order: [NursingSide] = last == .left ? [.right, .left] : [.left, .right]
        entry.label = end == start || log.isEmpty ? nil
            : order.compactMap { side in totals[side].map { "\(side.rawValue) \(Format.duration($0))" } }.joined(separator: " · ")
    }

    /// The side each session timed on this phone finished on, "id:right", newest
    /// last. The split can't always say: 1.1.1 writes the left one first however
    /// it went, so "left · right" from the other phone may have ended on either.
    private static let nursingFinishesKey = "nursingFinishes"

    private static func setFinish(_ side: NursingSide?, of entry: LogEntry, in finishes: inout [String]) {
        guard let id = entry.id?.uuidString else { return }
        finishes.removeAll { $0.hasPrefix(id) }
        if let side { finishes = finishes.suffix(19) + ["\(id):\(side.rawValue)"] }
    }

    /// `Prefs.lastNursingSide` is where the newest session finished, and the next
    /// one starts on the other. This works it out again after every change, so a
    /// feed added late, a corrected side, a deleted mistake and the partner's
    /// entries all count. The widget button starts on that side without asking.
    /// Whichever child it was: the side is the mother's, not the child's.
    private func refreshNursingSide(in context: NSManagedObjectContext, now: Date = .now) {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "kindRaw == %@", EntryKind.nursing.rawValue)
        request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: false), NSSortDescriptor(key: "endedAt", ascending: false)]
        request.fetchLimit = 20
        guard let newest = try? context.fetch(request) else { return }
        // The one going on now hasn't finished on either side.
        let isOver = { (entry: LogEntry) in entry.endedAt != nil || Self.sideLog(of: entry).isEmpty || Self.isForgotten(entry.startedAt, at: now) }
        let sessions = newest.filter(isOver)

        let stored = Prefs.defaults.stringArray(forKey: Self.nursingFinishesKey)
        var finishes = stored ?? []
        // 1.1.1 kept the side but not whose it was: the newest session's.
        if stored == nil, let entry = sessions.first, entry.side == .both, entry.deviceID == Prefs.deviceID {
            Self.setFinish(Prefs.lastNursingSide, of: entry, in: &finishes)
        }
        // Set running again, it can finish on the other one.
        for entry in newest where !isOver(entry) { Self.setFinish(nil, of: entry, in: &finishes) }

        var side: NursingSide?
        for entry in sessions {
            side = Self.lastSide(of: entry, finishes: finishes)
            // Timed on both sides, and no telling which was last: no suggestion
            // is better than the wrong one. "Both" typed in by hand says nothing,
            // so the session before it still counts.
            if side != nil || Self.splitSides(of: entry).count > 1 { break }
        }
        // Only a change is written: every write wakes whoever watches the settings.
        if Prefs.lastNursingSide != side { Prefs.lastNursingSide = side }
        if finishes != stored { Prefs.defaults.set(finishes, forKey: Self.nursingFinishesKey) }
    }

    /// The side a session finished on, where that is known.
    private static func lastSide(of entry: LogEntry, finishes: [String]) -> NursingSide? {
        if entry.endedAt == nil, let side = sideLog(of: entry).last?.side { return side }
        guard entry.side == .both else { return entry.side }
        let split = splitSides(of: entry)
        // Only this version ever writes the right one first.
        if split.count == 1 || split.first == .right { return split.last }
        guard let id = entry.id?.uuidString, let known = finishes.last(where: { $0.hasPrefix(id) }) else { return nil }
        return NursingSide(rawValue: String(known.dropFirst(id.count + 1)))
    }

    /// The sides in "left 8m · right 6m", as written.
    private static func splitSides(of entry: LogEntry) -> [NursingSide] {
        guard entry.side == .both else { return [] }
        return (entry.label ?? "").components(separatedBy: " · ").compactMap { NursingSide(rawValue: String($0.prefix { $0 != " " })) }
    }

    static func latestFeedStart(now: Date) -> Date { now.addingTimeInterval(3600) }

    func recentFeeds(for baby: Baby, now: Date?, limit: Int = 12, in context: NSManagedObjectContext) throws -> [LogEntry] {
        let request = LogEntry.request()
        let feeds = NSPredicate(format: "baby == %@ AND kindRaw IN %@", baby, [EntryKind.bottle.rawValue, EntryKind.nursing.rawValue])
        let cutoff = now.map { NSPredicate(format: "startedAt <= %@", Self.latestFeedStart(now: $0) as NSDate) }
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [feeds, cutoff].compactMap { $0 })
        request.fetchLimit = limit
        return try context.fetch(request)
    }

    /// With no reference time, read the last entry as written. Live displays pass their clock.
    func lastFeed(for baby: Baby, now: Date? = nil, in context: NSManagedObjectContext) -> LogEntry? {
        try? recentFeeds(for: baby, now: now, limit: 1, in: context).first
    }

    /// What the next bottle starts at, on the sheet and on every button that logs one
    /// in a tap: her last one from this phone. `Prefs.lastBottleML` is any child's, and
    /// a toddler's 8 oz is no guide for a newborn, so with two children it is then her
    /// last one from anybody, or what the guide gives at her age. Read from the log
    /// each time, an amount put right is right here as well.
    func bottleML(for baby: Baby, now: Date = .now, in context: NSManagedObjectContext) -> Double {
        func last(_ phone: NSPredicate?) -> Double? {
            let request = LogEntry.request(), hers = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND amountML > 0", baby, EntryKind.bottle.rawValue)
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [hers, phone].compactMap { $0 })
            request.fetchLimit = 1
            return (try? context.fetch(request))?.first?.amountML
        }
        if let ours = last(NSPredicate(format: "deviceID == %@", Prefs.deviceID)) { return ours }
        guard ((try? context.fetch(Baby.request())) ?? []).count > 1 else { return Prefs.lastBottleML }
        return last(nil) ?? baby.birthDate.flatMap { FirstBottle.milliliters(birthDate: $0, unit: Prefs.unit, now: now) } ?? Prefs.anyBottleML
    }

    /// Her most recent recorded weight and when it was measured, or nil before the first growth entry.
    func latestWeight(for baby: Baby, in context: NSManagedObjectContext) -> LoggedWeight? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND weightGrams > 0", baby, EntryKind.growth.rawValue)
        request.fetchLimit = 1
        guard let entry = try? context.fetch(request).first else { return nil }
        return LoggedWeight(grams: entry.weightGrams, at: entry.startedAt ?? .distantPast, birth: birthWeight(for: baby, in: context))
    }

    func isUnderBirthWeight(_ baby: Baby, now: Date, in context: NSManagedObjectContext) -> Bool {
        Goals.isUnderBirthWeight(latestWeight(for: baby, in: context), ageDays: baby.ageDays(on: now), now: now)
    }

    /// `edited` is the entry open in the editor, which can't be held against itself.
    func birthWeight(for baby: Baby, apartFrom edited: LogEntry? = nil, in context: NSManagedObjectContext) -> BirthWeight? {
        guard let birthDate = baby.birthDate else { return nil }
        let request = LogEntry.request()
        // Wider than the two days, which `find` counts in this phone's time.
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND weightGrams > 0 AND startedAt > %@ AND startedAt < %@", baby, EntryKind.growth.rawValue,
                                        birthDate.addingTimeInterval(-2 * 86_400) as NSDate, birthDate.addingTimeInterval(4 * 86_400) as NSDate)
        return BirthWeight.find(in: ((try? context.fetch(request)) ?? []).filter { $0 !== edited }, birthDate: birthDate)
    }

    // MARK: Goals

    /// The daily goals her parents set for this child, and for no other.
    func goals(setFor baby: Baby, in context: NSManagedObjectContext) -> [Goal.Kind: Double] {
        givePhonesGoals(in: context)
        return Goals.custom(for: baby.id)
    }

    /// Up to 1.1.1 a phone had one set for every child on it. The first to read
    /// goals after the update, the app, a widget or Siri, gives it to the child
    /// on screen in Mina, whoever was asked about.
    /// `logOpened` is for tests, which can't close a log.
    func givePhonesGoals(in context: NSManagedObjectContext, logOpened: Bool? = nil) {
        guard Goals.phonesSet != nil, let babies = try? context.fetch(Baby.request()), let shown = persistence.preferredBaby(from: babies) else { return }
        let isOpen = logOpened ?? (persistence.loadError == nil)
        if let picked = Prefs.selectedBabyID {
            // Hers also while her log isn't on this phone: it may be on its way, and
            // no other child gets her numbers. With one child here they are that one's.
            Goals.givePhonesSet(to: baby(picked, among: babies)?.id ?? (isOpen && babies.count == 1 ? shown.id : picked))
        } else if isOpen {
            Goals.givePhonesSet(to: shown.id)
        }
    }

    /// Whether anyone writes her diapers down: one of any kind in the last seven days, today included.
    func logsDiapers(for baby: Baby, now: Date = .now, in context: NSManagedObjectContext) -> Bool {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt >= %@", baby, EntryKind.diaper.rawValue,
                                        (calendar.date(byAdding: .day, value: -6, to: today) ?? today) as NSDate)
        // Not knowing is no reason to keep a warning back.
        return ((try? context.count(for: request)) ?? 1) > 0
    }

    /// Whether more than half of her milk feeds of the last three days, today included, were
    /// nursing. False with none logged. How many days, and half, are Mina's own choice.
    static func mostlyNurses(_ entries: [LogEntry], now: Date = .now, calendar: Calendar = .current) -> Bool {
        let today = calendar.startOfDay(for: now), from = calendar.date(byAdding: .day, value: -2, to: today) ?? today
        let feeds = entries.filter { $0.kind.isFeed && ($0.startedAt ?? .distantPast) >= from }
        return feeds.filter { $0.kind == .nursing }.count * 2 > feeds.count
    }

    func mostlyNurses(_ baby: Baby, now: Date = .now, in context: NSManagedObjectContext) -> Bool {
        let from = Calendar.current.date(byAdding: .day, value: -3, to: now) ?? now
        return Self.mostlyNurses(entries(for: baby, from: from, in: context), now: now)
    }

    /// How much sleep was logged on each of the seven days before today, oldest
    /// first. Nil when the log can't be read.
    func sleepBefore(for baby: Baby, now: Date = .now, in context: NSManagedObjectContext) -> [TimeInterval]? {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        func day(_ back: Int) -> Date { calendar.date(byAdding: .day, value: -back, to: today) ?? today }
        let request = LogEntry.request()
        // From a day earlier, for the night that runs into the first of them.
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt >= %@", baby, EntryKind.sleep.rawValue, day(8) as NSDate)
        guard let sleeps = try? context.fetch(request) else { return nil }
        return (1...7).reversed().map { DaySummary(entries: sleeps, day: day($0), now: now, calendar: calendar).sleepSeconds }
    }

    func lastDirtyDiaper(for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND diaperRaw IN %@", baby, EntryKind.diaper.rawValue, [DiaperKind.dirty.rawValue, DiaperKind.both.rawValue])
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    func milestone(labelled label: String, for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND label == %@", baby, EntryKind.milestone.rawValue, label)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    func labelled(_ label: String, kind: EntryKind, for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND label == %@", baby, kind.rawValue, label)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    /// Tick a milestone in the guide. One already ticked stays as it is: a row
    /// can look empty for a moment after the first tap or the partner's, and
    /// taking the tick back would take its date, note and photo from both phones.
    func tickMilestone(_ label: String, for baby: Baby, in context: NSManagedObjectContext) throws {
        guard milestone(labelled: label, for: baby, in: context) == nil else { return }
        var draft = EntryDraft(kind: .milestone)
        draft.label = label
        try add(draft, to: baby, in: context)
    }

    /// Tick a scheduled checkup/vaccine, the same way. Completion is logged when
    /// the parent checks it, while the guide continues to show the due date.
    func tickCareItem(kind: EntryKind, label: String, at date: Date = .now, for baby: Baby, in context: NSManagedObjectContext) throws {
        precondition(kind == .checkup || kind == .vaccine)
        guard labelled(label, kind: kind, for: baby, in: context) == nil else { return }
        var draft = EntryDraft(kind: kind, startedAt: date)
        draft.label = label
        try add(draft, to: baby, in: context)
    }

    /// Pumped milk plus explicit stash adjustments. Bottles are not subtracted
    /// automatically because Mina cannot know whether one contained breast
    /// milk or formula.
    func stashBalance(for baby: Baby, in context: NSManagedObjectContext) -> Double {
        // Summed in the store: months of pumping are thousands of entries.
        let total = NSExpressionDescription()
        total.name = "total"
        total.expression = NSExpression(forFunction: "sum:", arguments: [NSExpression(forKeyPath: "amountML")])
        total.expressionResultType = .doubleAttributeType
        let request = NSFetchRequest<NSDictionary>(entityName: "LogEntry")
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "baby == %@", baby),
            NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(format: "kindRaw == %@", EntryKind.stash.rawValue),
                NSPredicate(format: "kindRaw == %@ AND amountML > 0", EntryKind.pumping.rawValue)
            ])
        ])
        request.resultType = .dictionaryResultType
        request.propertiesToFetch = [total]
        // One row per store, private and shared, so her total isn't always first.
        return ((try? context.fetch(request)) ?? []).reduce(0) { $0 + ($1["total"] as? Double ?? 0) }
    }

    /// A backup can put back even the same entry id, with this phone's name
    /// and the time it was made. Only the row saved by the tap counts.
    private static let undoKey = "siri.loggedHere"
    private static let undoLock = NSLock()
    private static var recent: [[String: String]] { Prefs.defaults.array(forKey: undoKey) as? [[String: String]] ?? [] }

    static func rememberForUndo(_ entry: LogEntry) {
        guard let id = entry.id else { return }
        let saved = ["id": id.uuidString, "row": entry.objectID.uriRepresentation().absoluteString]
        undoLock.lock(); defer { undoLock.unlock() }
        Prefs.defaults.set(Array(recent.suffix(49)) + [saved], forKey: undoKey)
    }

    static func lastLoggedHere(for named: UUID? = nil, now: Date = .now, in context: NSManagedObjectContext) throws -> LogEntry? {
        let saved = recent
        let ids = saved.compactMap { $0["id"].flatMap(UUID.init(uuidString:)) }
        guard !ids.isEmpty else { return nil }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "id IN %@ AND deviceID == %@ AND baby != nil AND createdAt <= %@", ids, Prefs.deviceID, now as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        return try context.fetch(request).first { entry in
            guard named == nil || named == entry.baby?.id else { return false }
            let row = entry.objectID.uriRepresentation().absoluteString
            return saved.contains { $0["id"] == entry.id?.uuidString && $0["row"] == row }
        }
    }

    /// Removes only this phone's most recently created entry, and only while
    /// it is still fresh enough for “undo” to be unambiguous. One from while the
    /// phone's clock was ahead isn't the last.
    func undoLastEntry(for baby: Baby, now: Date = .now, maxAge: TimeInterval = 15 * 60,
                       in context: NSManagedObjectContext) throws -> EntrySnapshot? {
        guard let id = baby.id, let entry = try Self.lastLoggedHere(for: id, now: now, in: context),
              entry.baby == baby, let created = entry.createdAt, now.timeIntervalSince(created) <= maxAge else { return nil }
        let snapshot = EntrySnapshot(entry: entry)
        try delete(entry, in: context)
        return snapshot
    }

    /// Start times of the most recent feeds, newest first.
    func recentFeedTimes(for baby: Baby, now: Date = .now, limit: Int = 12, in context: NSManagedObjectContext) -> [Date] {
        ((try? recentFeeds(for: baby, now: now, limit: limit, in: context)) ?? []).compactMap(\.startedAt)
    }

    /// Moves every entry of `local` into `target` (a shared baby) and deletes
    /// `local`. Used when someone accepts a share after starting their own log.
    /// Returns how many moved; one the target already has (from a backup
    /// imported on the other phone) isn't added twice, and only gets what it
    /// doesn't say yet.
    ///
    /// `local` is the only copy, so it goes last and in a save of its own. The
    /// two logs are two files: in one save, a picture could leave the first
    /// before the second has read it. Stopped in between, both logs are whole,
    /// and merging again adds nothing twice.
    ///
    /// This takes seconds with a long log, and widgets, Siri, the watch and
    /// iCloud write on: whatever came in meanwhile moves too, and `local` stays
    /// if the partner's phone has deleted `target`.
    ///
    /// It is saved each time the pictures come to 10 MB, or iOS would end Mina
    /// for holding two years of them, every time and with nothing moved.
    /// `beforeNextPart` can throw to stop there, for want of room.
    ///
    /// `beforeRemoval` gets `local` once all of it is saved in `target`, and
    /// throws to keep it. The app backs it up there: see `MergeOffer.merge`.
    ///
    /// Known and left: a parent who merges on an iPhone and an iPad before
    /// either has heard from the other has it all twice, with the same ids. And
    /// a feed both parents logged, each in their own log, stays double if it was
    /// before yesterday, because Today only asks about the last two days.
    ///
    /// Until the copies are uploaded, they and the backup are on this phone
    /// alone. Keeping `local` hidden here until then would leave it on the
    /// parent's iPad, beside a shared log that has none of it yet and with the
    /// offer to merge, and that merge doubles every entry for both parents; nor
    /// does CloudKit say which entries a finished upload had in it.
    @discardableResult
    func merge(_ local: Baby, into target: Baby, in context: NSManagedObjectContext, beforeNextPart: () throws -> Void = {}, beforeRemoval: (Baby) throws -> Void = { _ in }) throws -> Int {
        guard local != target else { return 0 }
        // What a view-only participant writes never reaches the shared log.
        if persistence.isShared(target), !persistence.container.canUpdateRecord(forManagedObjectWith: target.objectID) { throw LogbookError.viewOnly }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", local)
        try requireLog(target, in: context)
        let already = LogEntry.request()
        already.predicate = NSPredicate(format: "baby == %@", target)
        var known = Dictionary(try context.fetch(already).compactMap { entry in entry.id.map { ($0, entry) } }) { first, _ in first }
        var moved = 0, isSaved = false
        defer { if isSaved { didChangeEntries(for: target, in: context) } }
        let wasSelected = local.id != nil && Prefs.selectedBabyID == local.id
        func copyTheRest() throws -> Bool {
            let entries = try context.fetch(request)
            // Saved first, or merging again couldn't tell what had been copied.
            for entry in entries where entry.id == nil { entry.id = UUID() }
            if local.id == nil { local.id = UUID() }   // backups go by it
            try Self.commit(context)
            try requireLog(target, in: context)
            var hasMore = false
            var pictures: [LogEntry] = [], bytes = 0
            func save() throws {
                try Self.commit(context)
                isSaved = true
                pictures.forEach { context.refresh($0, mergeChanges: false) }   // lets go of them
                (pictures, bytes) = ([], 0)
            }
            for entry in entries {
                if bytes >= 10_000_000 {
                    try save()
                    try requireLog(target, in: context)
                    try beforeNextPart()
                }
                try autoreleasepool {
                    if let theirs = entry.id.flatMap({ known[$0] }) {
                        guard complete(theirs, from: entry, in: context) else { return }
                        hasMore = true
                        if let size = theirs.photo?.count { pictures += [entry, theirs]; bytes += size }
                        return
                    }
                    let copy = try add(EntryDraft(entry: entry), to: target, in: context, save: false)
                    copy.id = entry.id ?? copy.id
                    // As stored: a kind this version doesn't know would become a note.
                    (copy.kindRaw, copy.sideRaw, copy.diaperRaw) = (entry.kindRaw, entry.sideRaw, entry.diaperRaw)
                    // Its own bytes: Core Data may hand out the file that goes with `local`.
                    copy.photo = entry.photo?.withUnsafeBytes { Data($0) }
                    if let size = copy.photo?.count { pictures += [entry, copy]; bytes += size }
                    copy.startedAt = entry.startedAt
                    copy.createdAt = entry.createdAt
                    copy.deviceID = entry.deviceID
                    if let id = copy.id { known[id] = copy }
                    hasMore = true
                    moved += 1
                }
            }
            if target.birthDate == nil { target.birthDate = local.birthDate }
            // None, or cleared. Any others this can't read are a newer version's.
            if [nil, "[]"].contains(target.shiftsJSON) { target.shiftsJSON = local.shiftsJSON }
            try save()
            // From here on the shared log is the one to go on with.
            if wasSelected { Prefs.selectedBabyID = target.id }
            return hasMore
        }
        // All of this takes a moment, so it looks again for what came in meanwhile.
        repeat {
            _ = try copyTheRest()
            try beforeRemoval(local)
        } while try copyTheRest()
        try endLeftovers(in: target, in: context)
        rememberMerge(of: local, into: target)
        let old = local.id
        context.delete(local)
        try Self.commit(context)
        moveSettings(from: old, to: target.id)
        return moved
    }

    /// Adds what only `entry` says to the same one in the shared log: a photo
    /// or a note from after the partner imported it, or that her nap is over,
    /// from the widget while the backup was written. What `theirs` says stays,
    /// because nothing tells which is newer.
    private func complete(_ theirs: LogEntry, from entry: LogEntry, in context: NSManagedObjectContext) -> Bool {
        // The widget's change isn't in an object that was read before it.
        if entry.endedAt == nil, entry.kind == .sleep || entry.kind == .nursing { context.refresh(entry, mergeChanges: true) }
        guard theirs.id != nil else { return false }   // the partner has deleted it since
        var isChanged = false
        if theirs.photoThumb == nil, let thumb = entry.photoThumb {
            (theirs.photo, theirs.photoThumb) = (entry.photo?.withUnsafeBytes { Data($0) }, thumb)
            isChanged = true
        }
        if theirs.note == nil, let note = entry.note {
            theirs.note = note
            isChanged = true
        }
        // A question for the pediatrician, marked or answered since. Asked twice is better than forgotten.
        if let mark = entry.visitMark, theirs.visitMark == nil || (theirs.visitMark == .open && mark == .answered) {
            theirs.label = mark.rawValue
            if let note = entry.note, note.hasPrefix(theirs.note ?? "") { theirs.note = note }
            isChanged = true
        }
        if theirs.endedAt == nil, let end = entry.endedAt {
            (theirs.endedAt, theirs.sideRaw, theirs.label) = (end, entry.sideRaw, entry.label)
            isChanged = true
        }
        return isChanged
    }

    /// The partner can delete the log while it is still being written to here,
    /// and what goes into it then is on no screen. The object can't say so; only
    /// a fetch asks the store.
    func requireLog(_ baby: Baby, in context: NSManagedObjectContext) throws {
        guard try context.fetch(Baby.request()).contains(baby) else { throw LogbookError.logGone }
    }

    /// With two logs in one, a timer left open in either can be behind a newer
    /// one. 1.1.1 takes every open one for going on now, and would end it now.
    private func endLeftovers(in baby: Baby, in context: NSManagedObjectContext) throws {
        let open = try openTimers(.sleep, for: baby, in: context) + openTimers(.nursing, for: baby, in: context)
        let ends = open.map { $0.openTimer(now: .now) }
        for (entry, timer) in zip(open, ends) {
            guard let timer, !timer.isRunning else { continue }
            if entry.kind == .nursing { finishNursing(entry, at: timer.end) } else { entry.endedAt = timer.end }
        }
        try Self.commit(context)
    }

    // MARK: Logs that were merged away

    private static let mergedKey = "merge.into"

    /// A tap can wait in the watch's queue for hours, with the old log's id on it.
    private func rememberMerge(of local: Baby, into target: Baby) {
        guard let old = local.id?.uuidString, let new = target.id?.uuidString else { return }
        let merged = Prefs.defaults.dictionary(forKey: Self.mergedKey) ?? [:]
        Prefs.defaults.set(merged.merging([old: new]) { $1 }, forKey: Self.mergedKey)
    }

    /// A log that was gone is back from its backup, under a new id. The watch,
    /// a widget or a shortcut can still have the old one, or that of the log it
    /// was merged into: with twins, their bottles went to whoever is picked.
    func rememberPutBack(of old: UUID, as new: UUID) {
        var merged = Prefs.defaults.dictionary(forKey: Self.mergedKey) as? [String: String] ?? [:]
        var last = old.uuidString
        for _ in 0...merged.count { last = merged[last] ?? last }
        merged[last] = new.uuidString
        Prefs.defaults.set(merged, forKey: Self.mergedKey)
        moveSettings(from: UUID(uuidString: last), to: new)
    }

    /// What a parent set for one child on this phone, when her log goes on under
    /// another id. What that one has already stays.
    private func moveSettings(from old: UUID?, to new: UUID?) {
        Goals.moveCustom(from: old, to: new)
        guard let old, let new, old != new, let choice = Prefs.feedAlertChoices[old.uuidString] else { return }
        Prefs.feedAlertChoices = Prefs.feedAlertChoices.filter { $0.key != old.uuidString }.merging([new.uuidString: choice]) { stays, _ in stays }
    }

    /// The baby with this id, or the one its log was merged into on this phone.
    func baby(_ id: UUID, among babies: [Baby]) -> Baby? {
        let merged = Prefs.defaults.dictionary(forKey: Self.mergedKey) as? [String: String] ?? [:]
        var id = id
        for _ in 0...merged.count {
            if let baby = babies.first(where: { $0.id == id }) { return baby }
            guard let next = merged[id.uuidString].flatMap(UUID.init(uuidString:)) else { return nil }
            id = next
        }
        return nil
    }

    /// The id of every entry in one baby's log, without reading the entries.
    func entryIDs(for baby: Baby, in context: NSManagedObjectContext) throws -> Set<UUID> {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", baby)
        request.propertiesToFetch = ["id"]
        return Set(try context.fetch(request).compactMap(\.id))
    }

    /// Installed by the app at launch: re-arms the feed alarm after a feed is
    /// logged from any phone or intent. Widgets leave it nil.
    static var feedLogged: ((Baby, NSManagedObjectContext) -> Void)?
    /// Installed by the app: one entry a parent has just made on this phone, by hand, by
    /// voice or on the watch.
    static var loggedHere: ((LogEntry, NSManagedObjectContext) -> Void)?
    /// Installed by the app: refreshes the weekly digest after any entry.
    static var anyEntryLogged: ((Baby, NSManagedObjectContext) -> Void)?
    /// Installed by the app to mirror nursing/sleep timers on the Lock Screen.
    /// `ended` distinguishes an update from an activity dismissal.
    static var timerChanged: ((TimerSnapshot, Bool) -> Void)?

    func rearmFeedAlarm(for baby: Baby, in context: NSManagedObjectContext) {
        Self.feedLogged?(baby, context)
    }

    // MARK: Background work (Siri)

    /// Runs `work` on a fresh background context with the chosen baby: the one
    /// named, else the selected one when there's exactly one candidate.
    func perform<T>(babyID: UUID? = nil, _ work: @escaping (NSManagedObjectContext, Baby) throws -> T) async throws -> T {
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            let babies = (try? context.fetch(Baby.request())) ?? []
            guard !babies.isEmpty else { throw LogbookError.notSetUp }
            let baby: Baby
            if let babyID {
                guard let named = self.baby(babyID, among: babies) else { throw self.persistence.loadError == nil ? LogbookError.logGone : .notSetUp }
                baby = named
            } else if Prefs.selectedBabyID == nil, Set(babies.map { $0.displayName.lowercased() }).count > 1 {   // twins, not one baby with two logs
                throw LogbookError.ambiguous
            } else {
                guard let chosen = self.persistence.preferredBaby(from: babies) else { throw LogbookError.notSetUp }
                baby = chosen
            }
            return try work(context, baby)
        }
    }
}

// MARK: Coalescing

/// Collapses a burst of calls into two runs: the first call runs at once, and
/// every call that lands inside the next `interval` is folded into a single
/// trailing run with the most recent work. A single tap is never delayed; a
/// CloudKit catch-up of a hundred entries reloads twice, not a hundred times.
///
/// Safe to call from any thread; the work runs on `queue`.
final class Throttle: @unchecked Sendable {
    private let interval: TimeInterval
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var windowEnd: DispatchTime?
    private var trailing: (() -> Void)?

    init(interval: TimeInterval, queue: DispatchQueue = .main) {
        self.interval = interval
        self.queue = queue
    }

    func call(_ work: @escaping () -> Void) {
        lock.lock()
        let now = DispatchTime.now()
        if let end = windowEnd, now < end {
            let alreadyQueued = trailing != nil
            trailing = work
            lock.unlock()
            if !alreadyQueued { queue.asyncAfter(deadline: end) { self.fireTrailing() } }
            return
        }
        windowEnd = now + interval
        lock.unlock()
        queue.async(execute: work)
    }

    private func fireTrailing() {
        lock.lock()
        let work = trailing
        trailing = nil
        windowEnd = DispatchTime.now() + interval
        lock.unlock()
        work?()
    }
}

/// Runs async jobs strictly one after another, in the order they were queued.
/// Used where two overlapping runs would double up, such as scheduling an
/// alarm or rebuilding the Spotlight index.
final class SerialTasks: @unchecked Sendable {
    private let lock = NSLock()
    private var last: Task<Void, Never>?

    func enqueue(_ job: @escaping @Sendable () async -> Void) {
        lock.lock(); defer { lock.unlock() }
        let previous = last
        last = Task { await previous?.value; await job() }
    }
}
