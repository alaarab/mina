import CoreData
import Foundation

/// What the Control Center buttons show, read once per reload the way the
/// widgets' timeline provider reads its snapshot. The wording lives here, in
/// a file both the app and the widget extension compile, so the app's tests
/// can check it without a widget process.
struct ControlState: Equatable {
    var hasBaby = false
    var nursingSince: Date?
    /// The side she is on right now while the timer runs, and since when.
    var nursingSide: NursingSide?
    var nursingSideSince: Date?
    var sleepingSince: Date?
    var lastBottleML = Prefs.lastBottleML
    var unit = Prefs.unit
    var suggestedSide = Prefs.suggestedNursingSide

    var isNursing: Bool { nursingSince != nil }
    var isSleeping: Bool { sleepingSince != nil }

    static func load(logbook: Logbook = .shared, context: NSManagedObjectContext = PersistenceController.shared.container.viewContext, now: Date = .now) -> ControlState {
        var state = ControlState()
        context.performAndWait {
            context.refreshAllObjects()
            guard let baby = logbook.currentBaby(in: context) else { return }
            state.hasBaby = true
            if let nursing = logbook.currentNursing(for: baby, at: now, in: context) {
                state.nursingSince = nursing.startedAt
                state.nursingSide = Self.currentSide(of: nursing)
                state.nursingSideSince = Self.lastSwitch(of: nursing)
            }
            state.sleepingSince = logbook.currentSleep(for: baby, at: now, in: context)?.startedAt
        }
        return state
    }

    /// The side a running timer is on: the last segment of the side log, or
    /// the entry's side before any switch.
    static func currentSide(of entry: LogEntry) -> NursingSide? {
        let segments = (entry.label ?? "").split(separator: "|")
        if let last = segments.last, let side = NursingSide(rawValue: String(last.split(separator: ":").first ?? "")) { return side }
        return entry.side
    }

    /// When a running timer moved to the side it is on, or started.
    static func lastSwitch(of entry: LogEntry) -> Date? {
        let stamp = (entry.label ?? "").split(separator: "|").last?.split(separator: ":").last
        return stamp.flatMap { Double($0) }.map(Date.init(timeIntervalSince1970:)) ?? entry.startedAt
    }

    // MARK: Text

    /// "4 oz": the amount the bottle button logs.
    var bottleValue: String { unit.format(ml: lastBottleML) }

    /// "Left since 2:15 PM" while the timer runs; "Start on the left" when it isn't.
    var nursingValue: String {
        if let since = nursingSideSince ?? nursingSince {
            let side = (nursingSide ?? .left).title
            return "\(side) since \(Format.time(since))"
        }
        return "Start on the \(suggestedSide.title.lowercased())"
    }

    /// "Asleep since 2:15 PM" or "Awake".
    var sleepValue: String {
        if let since = sleepingSince { return "Asleep since \(Format.time(since))" }
        return "Awake"
    }
}

// MARK: Running timers

/// What counts as going on right now, the same for the widgets, the controls,
/// the watch, Siri and partner alerts.
extension Logbook {
    /// `ongoingSleep` also returns one nobody ended days ago, because it can
    /// still be closed. Nothing should say she has been asleep since Tuesday.
    func currentSleep(for baby: Baby, at date: Date = .now, in context: NSManagedObjectContext) -> LogEntry? {
        ongoingSleep(for: baby, in: context).flatMap { Self.isForgotten($0.startedAt, at: date) ? nil : $0 }
    }

    func currentNursing(for baby: Baby, at date: Date = .now, in context: NSManagedObjectContext) -> LogEntry? {
        ongoingNursing(for: baby, in: context).flatMap { Self.isForgotten($0.startedAt, at: date) ? nil : $0 }
    }

    static func isForgotten(_ startedAt: Date?, at date: Date) -> Bool {
        startedAt.map { date.timeIntervalSince($0) > forgottenAfter } ?? true
    }

    /// Marks her asleep, unless she is: then the sleep already going comes
    /// back. A forgotten one is closed first, or it would go on being counted.
    @discardableResult
    func startSleep(for baby: Baby, at date: Date = .now, in context: NSManagedObjectContext) throws -> (sleep: LogEntry, wasAsleep: Bool) {
        if let sleep = currentSleep(for: baby, at: date, in: context) { return (sleep, true) }
        if ongoingSleep(for: baby, in: context) != nil { try endSleep(for: baby, at: date, in: context) }
        return (try add(EntryDraft(kind: .sleep, startedAt: date), to: baby, in: context), false)
    }
}

extension Format {
    /// A day's sleep for a line of totals. Zero means nobody logged any, which
    /// "<1m" would turn into a nap that ended at once.
    static func sleepTotal(_ seconds: TimeInterval) -> String {
        seconds > 0 ? "\(duration(seconds)) sleep" : "no sleep logged"
    }

    /// The same against a goal, where the zero speaks for itself.
    static func sleepProgress(_ seconds: TimeInterval) -> String { seconds > 0 ? duration(seconds) : "0h" }
}

extension LogEntry {
    /// An entry can be open without being the timer that is going: a partner's
    /// phone that was offline sends a nap this one has already ended, and
    /// "Mina nursed" said to 1.1.1 has no end at all.
    func isRunning(at now: Date) -> Bool {
        guard endedAt == nil, let baby, let context = managedObjectContext else { return false }
        switch kind {
        case .sleep: return Logbook.shared.currentSleep(for: baby, at: now, in: context) == self
        case .nursing: return Logbook.shared.currentNursing(for: baby, at: now, in: context) == self
        default: return false
        }
    }

    /// `title` for a surface that can't be opened to check: an open entry that
    /// isn't running reads as done, with no length, because none is known.
    /// `timed: false` leaves a running timer's length out where it would freeze.
    func surfaceTitle(unit: VolumeUnit, now: Date, timed: Bool = true) -> String {
        guard endedAt == nil, kind == .sleep || kind == .nursing else { return title(unit: unit, now: now) }
        if isRunning(at: now) { return timed ? title(unit: unit, now: now) : kind == .sleep ? "Sleeping" : title(unit: unit, now: startedAt ?? now) }
        return kind == .sleep ? "Sleep" : "Nursed" + (side.map { " · \($0.title.lowercased())" } ?? "")
    }
}

/// The widget's sleep button and the Control Center toggle. They ask for the
/// state they show, and asking for the one she is already in changes nothing:
/// her partner ended the nap before this widget heard of it, and one tap must
/// not start another. Nil flips whatever is saved, as buttons drawn by 1.1.1 do.
func setSleepFromWidget(_ asleep: Bool?, logbook: Logbook = .shared) {
    let context = logbook.persistence.container.viewContext
    context.performAndWait {
        guard let baby = logbook.currentBaby(in: context) else { return }
        let isAsleep = logbook.currentSleep(for: baby, in: context) != nil
        if asleep == isAsleep {
            Logbook.widgetsChanged()   // the button was out of date
        } else if isAsleep {
            _ = try? logbook.endSleep(for: baby, in: context)
        } else {
            _ = try? logbook.startSleep(for: baby, in: context)
        }
    }
}

// MARK: Timeline

/// When a widget redraws without being told to: every half hour, because a
/// running nap moves the totals, and at midnight, when they start again.
enum WidgetTimeline {
    static func dates(from now: Date, calendar: Calendar = .current) -> [Date] {
        let length: TimeInterval = 4 * 3600
        var dates = stride(from: 0, through: length, by: 1800).map { now.addingTimeInterval($0) }
        if let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
           midnight < now.addingTimeInterval(length), !dates.contains(midnight) {
            dates.append(midnight)
            dates.sort()
        }
        return dates
    }
}
