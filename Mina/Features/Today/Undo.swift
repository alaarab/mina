import CoreData
import SwiftUI
import UIKit

/// Taking back the last tap on Today. The big buttons log at once and a long
/// press deletes at once, so for a few seconds a bar at the bottom of the
/// screen offers to undo it. What was logged can be corrected from it too: a
/// diaper of 40 minutes ago is otherwise somewhere down the list.

struct UndoOffer: Identifiable {
    let id = UUID()
    let made = Date.now
    let message: String
    /// What the tap logged or stopped. Nil for what it deleted.
    var entry: LogEntry?
    /// A nursing that was over as soon as it began, to take it out of the log. Undo is
    /// for a slip on "Done", and sets its timer running again.
    var notAFeed: LoggedEntry?
    let undo: () throws -> Void

    /// Nil once the partner has deleted it.
    var entryToEdit: LogEntry? { entry?.managedObjectContext == nil ? nil : entry }

    var spoken: String { "\(Spoken.text(message)). \(entryToEdit == nil ? "Undo is" : notAFeed == nil ? "Edit and Undo are" : "Not a feed and Undo are") at the bottom of the screen." }

    /// The bar's time goes on while another tab or screen covers it. Counted
    /// from when it came back, "Woke up" was offered for undoing hours later.
    /// VoiceOver and Switch Control take longer to get to the button.
    func secondsLeft(assisted: Bool, at now: Date = .now) -> TimeInterval {
        max(0, made.addingTimeInterval(assisted ? 30 : 8).timeIntervalSince(now))
    }

    /// Puts things back; nil when that worked. A failure brings a fresh offer
    /// with it, because a deleted entry is nowhere but in here now. A refusal
    /// doesn't: it would be refused again.
    func run() -> (reason: String, again: UndoOffer?)? {
        do {
            try undo()
            return nil
        } catch {
            return (SaveTrouble.words(for: error), error is UndoRefusal ? nil : UndoOffer(message: message, entry: entry, notAFeed: notAFeed, undo: undo))
        }
    }

    /// For "Done". `resume` sets the timer running again.
    static func nursingStopped(_ entry: LogEntry, hasAlarm: Bool = FeedAlarm.canRing, now: Date = .now, resume: @escaping () throws -> Void) -> UndoOffer {
        let isAtOnce = entry.isStoppedAtOnce(now: now)
        let counts = isAtOnce ? ". It counts as a feed\(hasAlarm ? " and moved the alarm" : "")." : ""
        return UndoOffer(message: "Nursing stopped · \(Format.duration(entry.duration(now: now) ?? 0))\(counts)", entry: entry, notAFeed: isAtOnce ? LoggedEntry(entry) : nil, undo: resume)
    }
}

/// Why an Undo is left alone: it would no longer undo only that tap.
enum UndoRefusal: LocalizedError {
    case newerTimer(EntryKind)
    case sleptSince
    case changedSince

    var errorDescription: String? {
        switch self {
        case .newerTimer(let kind): return "Another \(kind == .sleep ? "sleep" : "nursing session") has been logged since. To correct this one, tap it in the list."
        case .sleptSince: return "Another sleep has been logged since, so this one can't still be running. Set when it ended."
        case .changedSince: return "It has been changed since. To correct or delete it, tap it in the list."
        }
    }
}

struct UndoBar: View {
    let offer: UndoOffer
    let onUndo: () -> Void
    var onEdit: (LogEntry) -> Void = { _ in }
    var onNotAFeed: (LogEntry, LoggedEntry) -> Void = { _, _ in }
    let onExpire: () -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Three things beside each other leave the words no room once they are many or large.
        let layout = dynamicTypeSize.isAccessibilitySize || offer.notAFeed != nil ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(offer.message)
                .font(.mina(.subheadline, weight: .semibold))
                .foregroundStyle(MinaTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                if let entry = offer.entryToEdit {
                    if let logged = offer.notAFeed { button("Not a feed") { onNotAFeed(entry, logged) } } else { button("Edit") { onEdit(entry) } }
                }
                button("Undo", action: onUndo).accessibilityIdentifier("undo")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(MinaTheme.cardTint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(MinaTheme.border, lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .readableWidth()
        .task(id: offer.id) {
            do {
                // This starts again when the bar comes back from behind another tab.
                if Date.now.timeIntervalSince(offer.made) < 2 {
                    // After the tapped button has finished speaking its own change.
                    try await Task.sleep(for: .seconds(0.5))
                    UIAccessibility.post(notification: .announcement, argument: offer.spoken)
                }
                try await Task.sleep(for: .seconds(offer.secondsLeft(assisted: voiceOver || switchControl)))
                onExpire()
            } catch {}
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.mina(.headline)).frame(minWidth: 60, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(MinaTheme.accentText)
    }
}

// MARK: Putting things back

/// Everything needed to log a deleted entry again as the one it was: same id,
/// same author, so exports and "by Mom" don't notice.
///
/// Make it before the delete. Core Data keeps a full picture in a file beside
/// the store, may read it only when the bytes are used, and removes the file
/// with the entry, so this takes a copy of its own.
struct DeletedEntry {
    let draft: EntryDraft
    let id: UUID?
    let createdAt: Date?
    let deviceID: String?
    /// As stored, for the ones only a newer version can read.
    fileprivate let raw: (kind: String?, side: String?, diaper: String?)

    init(_ entry: LogEntry) {
        var draft = EntryDraft(entry: entry)
        if let photo = draft.photo { draft.photo = EntryPhoto(full: photo.full.withUnsafeBytes { Data($0) }, thumb: photo.thumb) }
        self.draft = draft
        raw = (entry.kindRaw, entry.sideRaw, entry.diaperRaw)
        id = entry.id
        createdAt = entry.createdAt
        deviceID = entry.deviceID
    }
}

/// An entry a tap just logged, as it was then.
struct LoggedEntry {
    fileprivate let entry: LogEntry
    fileprivate let draft: EntryDraft

    init(_ entry: LogEntry) {
        self.entry = entry
        draft = EntryDraft(entry: entry)
    }
}

/// The timers a "Woke up" or "Done" is about to stop. It ends whatever the
/// other phone left open as well as the one on screen, so this takes them all.
struct StoppedTimers {
    fileprivate let timers: [(entry: LogEntry, side: NursingSide?, label: String?)]
    /// How the tap left them, once it has: end, side and split.
    fileprivate var stops: [(Date?, NursingSide?, String?)]?

    init(_ kind: EntryKind, for baby: Baby, in context: NSManagedObjectContext) {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND endedAt == nil", baby, kind.rawValue)
        timers = ((try? context.fetch(request)) ?? []).map { ($0, $0.side, $0.label) }
    }

    /// Call after the stop, so that what is corrected later isn't undone with it.
    mutating func noteEnds() { stops = timers.map { ($0.entry.endedAt, $0.entry.side, $0.entry.label) } }
}

extension Logbook {
    static func repeatedIDs(_ ids: [UUID]) -> Set<UUID> {
        var seen = Set<UUID>()
        return Set(ids.filter { !seen.insert($0).inserted })
    }

    /// Two offline Undos insert separate records. Both phones must keep the
    /// same CloudKit record, even when each saw its own copy first.
    func reconcileRestores(_ changed: Set<NSManagedObjectID>, in context: NSManagedObjectContext,
                           recordName: (NSManagedObjectID) -> String?) throws {
        guard !changed.isEmpty else { return }
        let ids = NSFetchRequest<NSDictionary>(entityName: "LogEntry")
        ids.resultType = .dictionaryResultType
        ids.propertiesToFetch = ["id"]
        ids.predicate = NSPredicate(format: "SELF IN %@", Array(changed))
        let incoming = try context.fetch(ids).compactMap { $0["id"] as? UUID }
        guard !incoming.isEmpty else { return }
        ids.predicate = NSPredicate(format: "id IN %@", incoming)
        let repeated = Self.repeatedIDs(try context.fetch(ids).compactMap { $0["id"] as? UUID })
        guard !repeated.isEmpty else { return }

        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "id IN %@ AND baby != nil", Array(repeated))
        let matches = try context.fetch(request)
        for (baby, entries) in Dictionary(grouping: matches, by: \.baby) {
            guard let baby, !persistence.isViewOnly(baby) else { continue }
            for group in Dictionary(grouping: entries, by: \.id).values where group.count > 1 {
                guard group.contains(where: { changed.contains($0.objectID) }) else { continue }
                let names = group.compactMap { recordName($0.objectID) }
                guard Set(names).count == group.count, let first = names.min() else { continue }
                let keys = Array(group[0].entity.attributesByName.keys)
                let values = group[0].dictionaryWithValues(forKeys: keys) as NSDictionary
                guard group.dropFirst().allSatisfy({ values.isEqual(to: $0.dictionaryWithValues(forKeys: keys)) }) else { continue }
                for (entry, name) in zip(group, names) where name != first { context.delete(entry) }
            }
        }
        if context.hasChanges { try Self.commit(context) }
    }

    @discardableResult
    func restore(_ deleted: DeletedEntry, to baby: Baby, in context: NSManagedObjectContext) throws -> LogEntry {
        let entry = try add(deleted.draft, to: baby, in: context, save: false)
        entry.id = deleted.id ?? entry.id
        entry.createdAt = deleted.createdAt ?? entry.createdAt
        entry.deviceID = deleted.deviceID
        (entry.kindRaw, entry.sideRaw, entry.diaperRaw) = deleted.raw
        try Self.commit(context)
        didChangeEntries(for: baby, in: context, feedChanged: entry.kind.setsTheAlarm)
        return entry
    }

    /// Takes back an entry logged by mistake. Not one that has been added to or
    /// ended since: that is somebody's nap by now, and there is no second Undo.
    func takeBack(_ logged: LoggedEntry, in context: NSManagedObjectContext) throws {
        // Already gone if the partner deleted it first.
        guard logged.entry.managedObjectContext != nil else { return }
        guard EntryDraft(entry: logged.entry) == logged.draft else { throw UndoRefusal.changedSince }
        try delete(logged.entry, in: context)
    }

    /// Sets timers that were stopped by mistake running again, as if they never
    /// stopped. Not once another has been logged after them: open again behind
    /// it, an hour's nap would run up to where the next one starts. Only the end,
    /// the side and its log go back: a note the partner has added since stays.
    func resume(_ stopped: StoppedTimers, for baby: Baby, in context: NSManagedObjectContext) throws {
        let timers = stopped.timers.filter { $0.entry.managedObjectContext != nil && $0.entry.endedAt != nil }
        guard let newest = timers.compactMap({ $0.entry.startedAt }).max(), let kind = timers.first?.entry.kind else { return }
        if let stops = stopped.stops {
            for (timer, stop) in zip(stopped.timers, stops) where timer.entry.managedObjectContext != nil {
                let entry = timer.entry
                if entry.endedAt != stop.0 || entry.side != stop.1 || entry.label != stop.2 { throw UndoRefusal.changedSince }
            }
        }
        try checkForNewerTimer(kind, for: baby, from: newest, except: stopped.timers.map { $0.entry }, in: context)
        for (entry, side, label) in timers {
            entry.endedAt = nil
            entry.side = side
            entry.label = label
        }
        try Self.commit(context)
        didChangeEntries(for: baby, in: context, feedChanged: false)
        for timer in timers.compactMap({ TimerSnapshot($0.entry) }) { Self.timerChanged?(timer, false) }
    }

    private func checkForNewerTimer(_ kind: EntryKind, for baby: Baby, from start: Date, except timers: [LogEntry], in context: NSManagedObjectContext) throws {
        let entries = try context.fetch(LogEntry.request(for: baby, from: start))
        if entries.contains(where: { $0.kind == kind && !timers.contains($0) }) { throw UndoRefusal.newerTimer(kind) }
    }

    /// Saves an edit, or leaves the entry as it was. `opened` is the entry when
    /// the edit began, so that only what changed since is written. `end` is for a
    /// nursing timer the edit stops, which turns its side log into the split.
    func update(_ entry: LogEntry, from opened: EntryDraft? = nil, to edited: EntryDraft, stopNursingAt end: Date? = nil, in context: NSManagedObjectContext, now: Date = .now) throws {
        try requireEntry(entry)
        if let baby = entry.baby { try requireWriteAccess(to: baby) }
        let current = EntryDraft(entry: entry), opened = opened ?? current
        // The editor names an end for any session it shows as over. If the
        // partner has set that one running again, only a new length stops it.
        let end = opened.endedAt == nil ? end : nil
        var draft = edited.changes(since: opened, on: current)
        if draft.kind == .tummyTime, let finish = draft.endedAt, finish > max(now, current.endedAt ?? .distantPast) {
            throw UndoRefusal.changedSince
        }
        if draft.kind == .sleep, current.endedAt != nil, draft.endedAt == nil {
            guard let baby = entry.baby else { throw LogbookError.entryGone }
            do {
                try checkForNewerTimer(.sleep, for: baby, from: min(current.startedAt, draft.startedAt), except: [entry], in: context)
            } catch UndoRefusal.newerTimer { throw UndoRefusal.sleptSince }
        }
        if let end = end.map({ max($0, draft.startedAt) }), draft.kind == .nursing, let theirs = current.endedAt, abs(theirs.timeIntervalSince(end)) >= 0.001 {
            // Both phones stopped it. This end is the one being saved, and the
            // split was for the other.
            draft.endedAt = end
            draft.label = ""
        }
        apply(draft, to: entry)
        if let end, entry.isOngoingNursing {
            // This looks for leftover timers before it saves; if that fails,
            // the edit above has to come back out as well.
            do { try endNursing(entry, at: end, in: context) } catch { context.rollback(); throw error }
        } else {
            try Self.commit(context)
        }
        // A corrected time moves the feed alarm, not only the widgets.
        if let baby = entry.baby { didChangeEntries(for: baby, in: context, feedChanged: entry.kind.setsTheAlarm) }
    }
}
