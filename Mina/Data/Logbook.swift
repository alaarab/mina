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
struct EntryDraft {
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
        if let full = entry.photo, let thumb = entry.photoThumb { photo = EntryPhoto(full: full, thumb: thumb) }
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

    var errorDescription: String? {
        switch self {
        case .notSetUp: return "Open Mina and set up your baby first."
        case .ambiguous: return "Which baby? Say the name, like “for Olivia”."
        }
    }
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSetUp: return "Open Mina and set up your baby first."
        case .ambiguous: return "Which baby? Say the name, like “for Olivia”."
        }
    }
}

extension NSManagedObjectContext {
    /// A failed save must not leave its changes pending: a retry would log the
    /// entry twice, and an unrelated save could commit it later.
    func saveOrRollback() throws {
        do { try save() } catch {
            rollback()
            throw error
        }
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

    // MARK: Baby

    func currentBaby(in context: NSManagedObjectContext) -> Baby? {
        guard persistence.loadError == nil else { return nil }
        let babies = (try? context.fetch(Baby.request())) ?? []
        return persistence.preferredBaby(from: babies)
    }

    @discardableResult
    func createBaby(name: String, birthDate: Date, in context: NSManagedObjectContext) throws -> Baby {
        if let error = persistence.loadError { throw error }
        // The model above names "Baby" as this exact class, so the cast holds.
        let baby = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: context) as! Baby
        baby.id = UUID()
        baby.name = name
        baby.birthDate = birthDate
        if let store = persistence.privateStore { context.assign(baby, to: store) }
        try context.saveOrRollback()
        return baby
    }

    // MARK: Entries

    @discardableResult
    func add(_ draft: EntryDraft, to baby: Baby, in context: NSManagedObjectContext, save: Bool = true) throws -> LogEntry {
        if let error = persistence.loadError { throw error }
        // The model above names "LogEntry" as this exact class, so the cast holds.
        let entry = NSEntityDescription.insertNewObject(forEntityName: "LogEntry", into: context) as! LogEntry
        entry.id = UUID()
        entry.createdAt = .now
        entry.deviceID = Prefs.deviceID
        apply(draft, to: entry)
        entry.baby = baby
        // A shared baby lives in the shared store; its entries must too.
        if let store = baby.objectID.persistentStore { context.assign(entry, to: store) }
        guard save else { return entry }
        try context.saveOrRollback()
        if draft.kind == .nursing, draft.endedAt != nil, let side = draft.side, side != .both { Prefs.lastNursingSide = side }
        didChangeEntries(for: baby, in: context, feedChanged: draft.kind.isFeed)
        if draft.endedAt == nil, let timer = TimerSnapshot(entry) { Self.timerChanged?(timer, false) }
        return entry
    }

    /// The after-save work: re-arm the feed alarm, refresh the digest, reload
    /// the widgets. `add` runs it once per entry; bulk paths (import, merge,
    /// the demo seed, a Nanit sync) save with `save: false` and call this once
    /// at the end, so a hundred entries don't schedule a hundred alarms.
    func didChangeEntries(for baby: Baby, in context: NSManagedObjectContext, feedChanged: Bool = true) {
        if feedChanged { rearmFeedAlarm(for: baby, in: context) }
        Self.anyEntryLogged?(baby, context)
        Self.widgetsChanged()
    }

    func apply(_ draft: EntryDraft, to entry: LogEntry) {
        entry.kind = draft.kind
        entry.startedAt = draft.startedAt
        entry.endedAt = draft.endedAt
        entry.amountML = draft.amountML
        entry.side = draft.kind == .nursing || draft.kind == .pumping ? draft.side : nil
        entry.diaper = draft.kind == .diaper ? draft.diaper : nil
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

    struct EditConflict: LocalizedError {
        var errorDescription: String? { "This entry changed. Reopen it to review the latest version." }
    }

    /// Validate the whole edit before touching the managed object. A remote
    /// change only conflicts if both caregivers edited the same field.
    func applyEdits(_ draft: EntryDraft, original: EntryDraft, to entry: LogEntry) throws {
        guard entry.managedObjectContext != nil, !entry.isDeleted, entry.kind == original.kind else {
            throw EditConflict()
        }
        let current = EntryDraft(entry: entry)
        var changes: [() -> Void] = []
        func change<T: Equatable>(_ field: KeyPath<EntryDraft, T>, _ write: @escaping (T) -> Void) throws {
            let value = draft[keyPath: field]
            guard value != original[keyPath: field], value != current[keyPath: field] else { return }
            guard current[keyPath: field] == original[keyPath: field] else { throw EditConflict() }
            changes.append { write(value) }
        }
        let start = draft.startedAt == original.startedAt ? current.startedAt : draft.startedAt
        let end = draft.endedAt == original.endedAt ? current.endedAt : draft.endedAt
        if let end, end < start { throw EditConflict() }
        try change(\.startedAt) { entry.startedAt = $0 }
        try change(\.endedAt) { entry.endedAt = $0 }
        try change(\.amountML) { entry.amountML = $0 }
        try change(\.side) { entry.side = $0 }
        try change(\.diaper) { entry.diaper = $0 }
        try change(\.note) {
            let text = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            entry.note = text.isEmpty ? nil : text
        }
        try change(\.label) {
            let text = $0.trimmingCharacters(in: .whitespaces)
            entry.label = text.isEmpty ? nil : text
        }
        try change(\.photo) { entry.photo = $0?.full; entry.photoThumb = $0?.thumb }
        for write in changes { write() }
    }

    func delete(_ entry: LogEntry, in context: NSManagedObjectContext) throws {
        let baby = entry.baby
        let kind = entry.kind
        let timer = entry.endedAt == nil ? TimerSnapshot(entry) : nil
        context.delete(entry)
        try context.saveOrRollback()
        if let baby { didChangeEntries(for: baby, in: context, feedChanged: kind.isFeed) }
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

    private func openSleeps(for baby: Baby) -> NSFetchRequest<LogEntry> {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND endedAt == nil", baby, EntryKind.sleep.rawValue)
        return request
    }

    func ongoingSleep(for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        let request = openSleeps(for: baby)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    @discardableResult
    func endSleep(for baby: Baby, at date: Date = .now, in context: NSManagedObjectContext) throws -> LogEntry? {
        // Two offline caregivers can start the same sleep. Keep both records
        // and their notes, and wake every open timer in one save.
        let sleeps = try context.fetch(openSleeps(for: baby))
        guard let newest = sleeps.first else { return nil }
        let timers = sleeps.compactMap(TimerSnapshot.init)
        for sleep in sleeps { sleep.endedAt = max(date, sleep.startedAt ?? date) }
        try context.saveOrRollback()
        didChangeEntries(for: baby, in: context, feedChanged: false)
        for timer in timers { Self.timerChanged?(timer, true) }
        return newest
    }

    /// Applies the state a caregiver saw on a widget or the watch, which may
    /// be out of date. Waking her ends one particular sleep, so a stale
    /// "Awake" can neither start a nap nor end a newer one.
    @discardableResult
    func setSleep(asleep: Bool, observedID: UUID?, for baby: Baby, in context: NSManagedObjectContext) throws -> String {
        let current = ongoingSleep(for: baby, in: context)
        if asleep {
            guard current == nil else { return "Already asleep" }
            try add(EntryDraft(kind: .sleep), to: baby, in: context)
            return "Started sleep"
        }
        guard let current else { return "Already awake" }
        guard let observedID, current.id == observedID else { return "Sleep changed on iPhone" }
        try endSleep(for: baby, in: context)
        return "Marked awake"
    }

    // MARK: Nursing timer

    func ongoingNursing(for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND endedAt == nil", baby, EntryKind.nursing.rawValue)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    /// Starts the timer on one side. `label` accumulates the per-side split.
    @discardableResult
    func startNursing(side: NursingSide, for baby: Baby, at date: Date = .now, in context: NSManagedObjectContext) throws -> LogEntry {
        if let running = ongoingNursing(for: baby, in: context) { return running }
        var draft = EntryDraft(kind: .nursing, startedAt: date)
        draft.side = side
        draft.label = "\(side.rawValue):\(Int(date.timeIntervalSince1970))"
        return try add(draft, to: baby, in: context)
    }

    /// Records the side change; the entry's side becomes `both`.
    func switchNursingSide(_ entry: LogEntry, at date: Date = .now, in context: NSManagedObjectContext) throws {
        guard entry.isOngoingNursing, let current = ControlState.currentSide(of: entry) else { return }
        let next: NursingSide = current == .left ? .right : .left
        entry.label = (entry.label ?? "") + "|\(next.rawValue):\(Int(date.timeIntervalSince1970))"
        entry.side = .both
        try context.saveOrRollback()
        Self.widgetsChanged()
        if let timer = TimerSnapshot(entry) { Self.timerChanged?(timer, false) }
    }

    @discardableResult
    func endNursing(_ entry: LogEntry, at date: Date = .now, in context: NSManagedObjectContext) throws -> LogEntry {
        guard entry.isOngoingNursing else { return entry }
        let timer = TimerSnapshot(entry)
        entry.endedAt = max(date, entry.startedAt ?? date)
        // Turn the raw side log into "left 8m · right 6m" and remember the last side.
        let segments = (entry.label ?? "").split(separator: "|").compactMap { part -> (NursingSide, Date)? in
            let bits = part.split(separator: ":")
            guard bits.count == 2, let side = NursingSide(rawValue: String(bits[0])), let stamp = Double(bits[1]) else { return nil }
            return (side, Date(timeIntervalSince1970: stamp))
        }
        if !segments.isEmpty {
            var totals: [NursingSide: TimeInterval] = [:]
            for (index, segment) in segments.enumerated() {
                let end = index + 1 < segments.count ? segments[index + 1].1 : entry.endedAt ?? date
                totals[segment.0, default: 0] += max(0, end.timeIntervalSince(segment.1))
            }
            entry.label = [NursingSide.left, .right].compactMap { side in totals[side].map { "\(side.rawValue) \(Format.duration($0))" } }.joined(separator: " · ")
            Prefs.lastNursingSide = segments.last?.0
        } else {
            entry.label = nil
            Prefs.lastNursingSide = entry.side == .both ? nil : entry.side
        }
        try context.saveOrRollback()
        if let baby = entry.baby { didChangeEntries(for: baby, in: context, feedChanged: false) }
        else { Self.widgetsChanged() }
        if let timer { Self.timerChanged?(timer, true) }
        return entry
    }

    func lastFeed(for baby: Baby, in context: NSManagedObjectContext) -> LogEntry? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw IN %@", baby, [EntryKind.bottle.rawValue, EntryKind.nursing.rawValue])
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    /// Her most recent recorded weight, in grams, or nil before the first growth entry.
    func latestWeightGrams(for baby: Baby, in context: NSManagedObjectContext) -> Double? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND weightGrams > 0", baby, EntryKind.growth.rawValue)
        request.fetchLimit = 1
        return try? context.fetch(request).first?.weightGrams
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

    /// Tick or untick a milestone from the guide.
    func toggleMilestone(_ label: String, for baby: Baby, in context: NSManagedObjectContext) throws {
        if let existing = milestone(labelled: label, for: baby, in: context) {
            try delete(existing, in: context)
        } else {
            var draft = EntryDraft(kind: .milestone)
            draft.label = label
            try add(draft, to: baby, in: context)
        }
    }

    /// Tick or untick a scheduled checkup/vaccine. Completion is logged when
    /// the parent checks it, while the guide continues to show the due date.
    func toggleCareItem(kind: EntryKind, label: String, at date: Date = .now, for baby: Baby, in context: NSManagedObjectContext) throws {
        precondition(kind == .checkup || kind == .vaccine)
        if let existing = labelled(label, kind: kind, for: baby, in: context) {
            try delete(existing, in: context)
        } else {
            var draft = EntryDraft(kind: kind, startedAt: date)
            draft.label = label
            try add(draft, to: baby, in: context)
        }
    }

    /// Pumped milk plus explicit stash adjustments. Bottles are not subtracted
    /// automatically because Mina cannot know whether one contained breast
    /// milk or formula.
    func stashBalance(for baby: Baby, in context: NSManagedObjectContext) -> Double {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw IN %@", baby, [EntryKind.pumping.rawValue, EntryKind.stash.rawValue])
        return ((try? context.fetch(request)) ?? []).reduce(0) { total, entry in
            total + (entry.kind == .pumping ? max(0, entry.amountML) : entry.amountML)
        }
    }

    /// Removes only this phone's most recently created entry, and only while
    /// it is still fresh enough for “undo” to be unambiguous.
    func undoLastEntry(for baby: Baby, now: Date = .now, maxAge: TimeInterval = 15 * 60,
                       in context: NSManagedObjectContext) throws -> EntrySnapshot? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND deviceID == %@ AND createdAt >= %@", baby, Prefs.deviceID, now.addingTimeInterval(-maxAge) as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        request.fetchLimit = 1
        guard let entry = try context.fetch(request).first else { return nil }
        let snapshot = EntrySnapshot(entry: entry)
        try delete(entry, in: context)
        return snapshot
    }

    /// Start times of the most recent feeds, newest first.
    func recentFeedTimes(for baby: Baby, limit: Int = 12, in context: NSManagedObjectContext) -> [Date] {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw IN %@", baby, [EntryKind.bottle.rawValue, EntryKind.nursing.rawValue])
        request.fetchLimit = limit
        return ((try? context.fetch(request)) ?? []).compactMap(\.startedAt)
    }

    /// When she last woke from a finished sleep.
    func lastWake(for baby: Baby, in context: NSManagedObjectContext) -> Date? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND endedAt != nil", baby, EntryKind.sleep.rawValue)
        request.sortDescriptors = [NSSortDescriptor(key: "endedAt", ascending: false)]
        request.fetchLimit = 1
        return (try? context.fetch(request).first)?.endedAt
    }

    enum BulkWriteError: LocalizedError {
        case pendingChanges, conflictingEntries, sourceChanged

        var errorDescription: String? {
            switch self {
            case .pendingChanges: return "Save your changes before importing or merging logs."
            case .conflictingEntries: return "The logs have different versions of the same entry. Both logs were kept."
            case .sourceChanged: return "Your log changed during the merge. It was kept; try again."
            }
        }
    }

    /// Moves every entry of `local` into `target` (a shared baby) and deletes
    /// `local`. Used when someone accepts a share after starting their own log.
    @discardableResult
    func merge(_ local: Baby, into target: Baby, in context: NSManagedObjectContext) throws -> Int {
        guard local != target else { return 0 }
        let sourceID = local.objectID, targetID = target.objectID
        let selectedID = local.id
        let count = try Self.isolatedWrite(in: context) { writer in
            guard let source = try writer.existingObject(with: sourceID) as? Baby,
                  let destination = try writer.existingObject(with: targetID) as? Baby else {
                throw LogbookError.notSetUp
            }
            let request = LogEntry.request()
            // A missing timestamp must never exclude an entry from a cascade delete.
            request.predicate = NSPredicate(format: "baby == %@", source)
            let entries = try writer.fetch(request)
            request.predicate = NSPredicate(format: "baby == %@ AND id IN %@", destination, entries.compactMap(\.id))
            let existing = try writer.fetch(request)
            var known = [UUID: LogEntry]()
            for entry in existing {
                if let id = entry.id { known[id] = entry }
            }
            var moved = 0
            for entry in entries {
                if let id = entry.id, let previous = known[id] {
                    // Never discard a divergent edit just because the IDs match.
                    guard Self.sameContent(entry, previous) else { throw BulkWriteError.conflictingEntries }
                    continue
                }
                let copy = NSEntityDescription.insertNewObject(forEntityName: "LogEntry", into: writer) as! LogEntry
                if let store = targetID.persistentStore { writer.assign(copy, to: store) }
                copy.setValuesForKeys(entry.dictionaryWithValues(forKeys: Array(entry.entity.attributesByName.keys)))
                copy.baby = destination
                if let id = copy.id { known[id] = copy }
                moved += 1
            }
            if destination.birthDate == nil { destination.birthDate = source.birthDate }
            // One save across two SQLite files isn't atomic. Put the copies on
            // disk before the delete, so an interruption leaves both logs.
            if writer.hasChanges { try writer.save() }
            request.predicate = NSPredicate(format: "baby == %@", source)
            guard try writer.count(for: request) == entries.count else { throw BulkWriteError.sourceChanged }
            writer.delete(source)
            return moved
        }
        if target.birthDate == nil { context.refresh(target, mergeChanges: true) }
        if let selectedID, Prefs.selectedBabyID == selectedID { Prefs.selectedBabyID = target.id }
        didChangeEntries(for: target, in: context)
        return count
    }

    /// Whether two entries with one ID say the same thing. Backups store whole
    /// seconds, so a restored copy differs from the original by a fraction.
    private static func sameContent(_ a: LogEntry, _ b: LogEntry) -> Bool {
        a.entity.attributesByName.keys.allSatisfy { key in
            if ["deviceID", "createdAt", "photoThumb"].contains(key) { return true }
            switch (a.value(forKey: key), b.value(forKey: key)) {
            case (nil, nil): return true
            case let (x as Date, y as Date): return abs(x.timeIntervalSince(y)) < 1
            case let (x as NSObject, y as NSObject): return x.isEqual(y)
            default: return false
            }
        }
    }

    /// A failed bulk write must never leave a pending delete or a partial
    /// import that a later save on the view context could commit.
    static func isolatedWrite<T>(in context: NSManagedObjectContext,
                                 _ work: (NSManagedObjectContext) throws -> T) throws -> T {
        guard !context.hasChanges, let coordinator = context.persistentStoreCoordinator else {
            throw BulkWriteError.pendingChanges
        }
        let writer = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        writer.persistentStoreCoordinator = coordinator
        writer.transactionAuthor = context.transactionAuthor
        return try writer.performAndWait {
            let result = try work(writer)
            if writer.hasChanges { try writer.save() }
            return result
        }
    }

    /// Installed by the app at launch: re-arms the feed alarm after a feed is
    /// logged from any phone or intent. Widgets leave it nil.
    static var feedLogged: ((Baby, NSManagedObjectContext) -> Void)?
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
        if let error = persistence.loadError { throw error }
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            let babies = (try? context.fetch(Baby.request())) ?? []
            guard !babies.isEmpty else { throw LogbookError.notSetUp }
            let baby: Baby
            if let babyID {
                guard let named = babies.first(where: { $0.id == babyID }) else { throw LogbookError.notSetUp }
                baby = named
            } else if babies.count > 1, Prefs.selectedBabyID == nil {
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
