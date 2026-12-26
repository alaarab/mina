import CoreData
import Foundation

/// What the Control Center buttons show, read once per reload the way the
/// widgets' timeline provider reads its snapshot. The wording lives here, in
/// a file both the app and the widget extension compile, so the app's tests
/// can check it without a widget process.
struct ControlState: Equatable {
    var hasBaby = false
    /// "Not saved", right after a tap that wasn't. Behind it, why was cut off after a word or two.
    var problem: String?
    /// Her name, or what there is room for, when there is more than one baby on this phone.
    var name: String?
    /// See `babyToCarry`.
    var tapBaby: String?
    /// This parent may only look at the log. See `ViewOnlyLog`.
    var viewOnly = false
    var nursingSince: Date?
    /// The side she is on right now while the timer runs, and since when.
    var nursingSide: NursingSide?
    var nursingSideSince: Date?
    var sleepingSince: Date?
    /// Within a day.
    var lastWetAt: Date?
    var lastBottleML = Prefs.lastBottleML
    var unit = Prefs.unit
    /// Nil when nobody knows where she finished last, as on Today. The timer then
    /// starts on the left, and says so once it runs.
    var suggestedSide: NursingSide? = Prefs.lastNursingSide == nil ? nil : Prefs.suggestedNursingSide

    var isNursing: Bool { nursingSince != nil }
    var isSleeping: Bool { sleepingSince != nil }

    static func load(logbook: Logbook = .shared, context: NSManagedObjectContext = PersistenceController.shared.container.viewContext, now: Date = .now) -> ControlState {
        var state = ControlState()
        // Nothing redraws a control when the words run out, so only the reload
        // that comes with the tap says them; the next one shows the log again.
        state.problem = WidgetTap.problem(at: now, for: 60).map { String($0.text.prefix { $0 != "." }) }
        context.performAndWait {
            context.refreshAllObjects()
            guard let baby = logbook.currentBaby(in: context), logbook.knowsWhichBaby(in: context) else { return }
            state.hasBaby = true
            state.name = logbook.shortNameToShow(for: baby, in: context)
            state.tapBaby = logbook.babyToCarry(baby, in: context)
            state.lastBottleML = logbook.bottleML(for: baby, now: now, in: context)
            state.viewOnly = ViewOnlyLog.isShown(baby)
            if let nursing = logbook.currentNursing(for: baby, at: now, in: context) {
                state.nursingSince = nursing.startedAt
                state.nursingSide = Self.currentSide(of: nursing)
                state.nursingSideSince = Self.lastSwitch(of: nursing)
            }
            state.sleepingSince = logbook.currentSleep(for: baby, at: now, in: context)?.startedAt
            state.lastWetAt = logbook.entries(for: baby, from: now.addingTimeInterval(-86_400), in: context)
                .filter { $0.kind == .diaper && $0.diaper != .dirty }.compactMap(\.startedAt).max()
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

    // Beside its symbol a control has one line, for about 14 letters. The title above it says
    // "Sleep" or "Nursing", so these don't.

    /// "4 oz": what the bottle button logs.
    var bottleValue: String {
        if let problem { return problem }
        guard hasBaby else { return Self.noLog }
        return words(viewOnly ? Self.onlyView : unit.format(ml: lastBottleML))
    }

    /// "Left · 2:15 PM", since when, while the timer runs; "Left next" when it isn't,
    /// or "Start nursing" when there is no side to suggest.
    var nursingValue: String {
        if let problem { return problem }
        guard hasBaby else { return Self.noLog }
        if let since = nursingSideSince ?? nursingSince {
            let time = Format.time(since)
            return nursingSide.map { words("\($0.title) · \(time)", withName: $0.title) } ?? words("Since \(time)", withName: time)
        }
        if viewOnly { return words(Self.onlyView) }
        return suggestedSide.map { words("\($0.title) next") } ?? words("Start nursing", withName: "Start")
    }

    /// "Last 2:15 AM": the time tells that the tap was logged.
    var wetValue: String {
        if let problem { return problem }
        guard hasBaby else { return Self.noLog }
        if viewOnly { return words(Self.onlyView) }
        return lastWetAt.map(Format.time).map { words("Last \($0)", withName: $0) } ?? words("Log it now")
    }

    /// "Since 2:15 PM" or "Awake".
    var sleepValue: String {
        if let problem { return problem }
        guard hasBaby else { return Self.noLog }
        return sleepingSince.map(Format.time).map { words("Since \($0)", withName: $0) } ?? words("Awake")
    }

    /// "Last 2:15 PM", or "Olivia · 2:15 PM" with less room for it.
    private func words(_ words: String, withName short: String? = nil) -> String { name == nil ? words : Self.named(short ?? words, name) }

    /// Without a log to go by, "Awake" would be a guess.
    private static let noLog = "Open Mina"
    private static let onlyView = "View only"

    /// "Awake", or "Olivia · Awake" on a phone with twins. It has one line, cut
    /// off at the end, so a long name is cut instead: it left no room for the time.
    static func named(_ text: String, _ name: String?) -> String {
        name.map { "\($0.count > 12 ? $0.prefix(10).trimmingCharacters(in: .whitespaces) + "…" : $0) · \(text)" } ?? text
    }
}

/// The log this parent may only look at. A widget opens the files without iCloud
/// and can't ask, so the app leaves word. Without it the buttons looked as if they
/// worked, and each tap got "Not saved".
enum ViewOnlyLog {
    private static let key = "widget.viewOnlyBaby"

    /// `baby` is the one shown, if she is only to be looked at. True when that is news.
    @discardableResult
    static func remember(_ baby: Baby?) -> Bool {
        let id = baby?.id?.uuidString
        guard Prefs.defaults.string(forKey: key) != id else { return false }
        Prefs.defaults.set(id, forKey: key)
        return true
    }

    static func isShown(_ baby: Baby) -> Bool { baby.id != nil && Prefs.defaults.string(forKey: key) == baby.id?.uuidString }
}

extension Logbook {
    /// The widgets and controls show one baby and log for her. With twins, the
    /// other parent can't tell from "Fed 20 min ago" which of them that was. The
    /// same baby twice, in a private log and a shared one, is not twins.
    func nameToShow(for baby: Baby, in context: NSManagedObjectContext) -> String? {
        let names = Set(((try? context.fetch(Baby.request())) ?? []).map { $0.displayName.lowercased() })
        return names.count > 1 ? baby.displayName : nil
    }

    /// The same for where there is little room: "Alexa" for Alexandra-Rose. In full if another
    /// child's name begins like that: with Alexandra and Alexander nobody could tell whose it was.
    func shortNameToShow(for baby: Baby, in context: NSManagedObjectContext) -> String? {
        let full = nameToShow(for: baby, in: context)
        guard let name = full, name.count > 6 else { return full }
        let short = name.prefix(5).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        let others = ((try? context.fetch(Baby.request())) ?? []).map { $0.displayName.lowercased() }.filter { $0 != name.lowercased() }
        return others.contains { $0.hasPrefix(short.lowercased()) } ? name : short
    }

    /// False with more than one baby, when the settings that say which one was
    /// picked can't be read. The first of them is then a guess, and a bottle
    /// saved on a guess can be the other twin's. Nor is it the one whose log
    /// opened while hers didn't.
    func knowsWhichBaby(in context: NSManagedObjectContext) -> Bool { knowsWhichBaby(in: context, logOpened: persistence.loadError == nil) }

    func knowsWhichBaby(in context: NSManagedObjectContext, logOpened: Bool) -> Bool {
        let babies = (try? context.fetch(Baby.request())) ?? []
        return !isStandIn(among: babies, logOpened: logOpened) && (Prefs.selectedBabyID != nil || !Prefs.areMissing || babies.count <= 1)
    }

    /// Whether the baby to show is only the one that is left. Part of the log
    /// couldn't be opened, and the baby this phone was on isn't in the rest.
    func isStandIn(among babies: [Baby], logOpened: Bool) -> Bool {
        // Either will do: the one picked may have left this phone since, and
        // another was on screen from then on.
        let expected = [Prefs.selectedBabyID, Prefs.shownBabyID].compactMap { $0 }
        return !logOpened && !expected.isEmpty && expected.allSatisfy { baby($0, among: babies) == nil }
    }

    /// The baby on screen, for the next time none is picked. Not one standing
    /// in: once the other log opens, that is the one to go back to.
    func rememberShown(_ baby: Baby, logOpened: Bool) {
        if logOpened { Prefs.shownBabyID = baby.id }
    }

    /// Another baby may have arrived by the time the button is tapped.
    /// Only a button drawn by an earlier version sends nil.
    func babyToCarry(_ baby: Baby, in _: NSManagedObjectContext) -> String {
        baby.id?.uuidString ?? ""
    }

    /// The baby a tap on a widget or control is for. Throws rather than guess.
    func babyForTap(on carried: String?, in context: NSManagedObjectContext) throws -> Baby {
        let babies = try context.fetch(Baby.request())
        if let carried {
            guard let baby = UUID(uuidString: carried).flatMap({ self.baby($0, among: babies) }) else { throw LogbookError.notSetUp }
            return baby
        }
        // Drawn by an earlier version of Mina.
        guard knowsWhichBaby(in: context) else { throw LogbookError.ambiguous }
        guard let baby = persistence.preferredBaby(from: babies) else { throw LogbookError.notSetUp }
        return baby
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

    /// `title`, except that `timed: false` leaves a running timer's length out
    /// where it would freeze.
    func surfaceTitle(unit: VolumeUnit, now: Date, timed: Bool = true) -> String {
        guard !timed, isRunning(at: now) else { return title(unit: unit, now: now) }
        return kind == .sleep ? "Sleeping" : title(unit: unit, now: startedAt ?? now)
    }

    /// The same without a length, for each date of a widget's timeline. An open
    /// timer looks through all of her entries for what came after it, and over a
    /// timeline the answer changes once: when the timer counts as forgotten.
    func surfaceTitles(unit: VolumeUnit, at dates: [Date]) -> [String] {
        var titles: [Bool: String] = [:]
        return dates.map { date in
            let isForgotten = Logbook.isForgotten(startedAt, at: date)
            let title = titles[isForgotten] ?? surfaceTitle(unit: unit, now: date, timed: false)
            titles[isForgotten] = title
            return title
        }
    }
}

/// The widget's sleep button and the Control Center toggle. They ask for the
/// state they show, and asking for the one she is already in changes nothing:
/// her partner ended the nap before this widget heard of it, and one tap must
/// not start another. Nil flips whatever is saved, as buttons drawn by 1.1.1 do.
func setSleepFromWidget(_ asleep: Bool?, baby carried: String? = nil, logbook: Logbook = .shared) {
    let context = logbook.persistence.container.viewContext
    context.performAndWait {
        WidgetTap.save {
            let baby = try logbook.babyForTap(on: carried, in: context)
            let isAsleep = logbook.currentSleep(for: baby, in: context) != nil
            if asleep == isAsleep {
                Logbook.widgetsChanged()   // the button was out of date
            } else {
                if isAsleep { _ = try logbook.endSleep(for: baby, in: context) } else { _ = try logbook.startSleep(for: baby, in: context) }
            }
        }
    }
}

/// The Nursing switch in Control Center. `side` is the one it said it starts on;
/// nil, on one that said none or was drawn by an earlier build, is the one suggested now.
func setNursingFromWidget(_ nursing: Bool, side: NursingSide?, baby carried: String? = nil, logbook: Logbook = .shared) {
    let context = logbook.persistence.container.viewContext
    context.performAndWait {
        WidgetTap.save {
            let baby = try logbook.babyForTap(on: carried, in: context)
            if nursing {
                try logbook.startNursing(side: side ?? Prefs.suggestedNursingSide, for: baby, in: context)
            } else if let running = logbook.ongoingNursing(for: baby, in: context) {
                try logbook.endNursing(running, in: context)
            }
        }
    }
}

/// The widget's and Control Center's bottle, pee and poop buttons. A bottle without
/// an amount is from a button drawn by 1.1.1, and gets the one it showed.
func logFromWidget(_ draft: EntryDraft, baby carried: String? = nil, logbook: Logbook = .shared) {
    let context = logbook.persistence.container.viewContext
    context.performAndWait {
        WidgetTap.save {
            let baby = try logbook.babyForTap(on: carried, in: context)
            var draft = draft
            if draft.kind == .bottle, draft.amountML <= 0 { draft.amountML = logbook.bottleML(for: baby, in: context) }
            // Nothing moves on the widget until Mina has started, so the button is
            // easily tapped twice. The sheets and the watch hold theirs meanwhile.
            // From both sides: one logged while the clock was ahead is not a tap before this.
            let isSecondHalf = logbook.entries(for: baby, from: draft.startedAt.addingTimeInterval(-doubleTap), to: draft.startedAt.addingTimeInterval(doubleTap), in: context).contains {
                $0.kind == draft.kind && $0.amountML == draft.amountML && $0.diaper == draft.diaper && $0.deviceID == Prefs.deviceID
            }
            if !isSecondHalf { try logbook.add(draft, to: baby, in: context) }
        }
    }
}

/// Two of the same this close together, on one phone, are one.
private let doubleTap: TimeInterval = 3

/// A button on a widget has nowhere to show an error. A bottle that wasn't
/// saved, because the phone is full or this parent may only view the log, looked
/// the same as one that was. The widget now says so for a few minutes.
enum WidgetTap {
    private static let key = "widget.tapNotSaved"
    static let shownFor: TimeInterval = 5 * 60

    static func save(now: Date = .now, _ work: () throws -> Void) {
        do {
            try work()
            guard Prefs.defaults.object(forKey: key) != nil else { return }
            Prefs.defaults.removeObject(forKey: key)
            Logbook.widgetsChanged()   // the reload that came with the save may have read it still
        } catch {
            NSLog("widget tap: \(error)")
            Prefs.defaults.set(["at": now, "viewOnly": isViewOnly(error)] as [String: Any], forKey: key)
            Logbook.widgetsChanged()
        }
    }

    /// What to say about the last tap at `date`, and until when.
    static func problem(at date: Date, for length: TimeInterval = WidgetTap.shownFor) -> (text: String, until: Date)? {
        guard let stored = Prefs.defaults.dictionary(forKey: key), let at = stored["at"] as? Date else { return nil }
        let until = at.addingTimeInterval(length)
        guard date >= at, date < until else { return nil }
        return (words(viewOnly: stored["viewOnly"] as? Bool == true), until)
    }

    static func words(for error: Error) -> String { words(viewOnly: isViewOnly(error)) }

    private static func words(viewOnly: Bool) -> String { viewOnly ? "Not saved. You can only view this log." : "Not saved. Open Mina." }

    private static func isViewOnly(_ error: Error) -> Bool {
        if case LogbookError.viewOnly = error { return true }
        return false
    }
}

// MARK: Timeline

/// When a widget redraws without being told to: every half hour, because a
/// running nap moves the totals, and at midnight, when they start again.
enum WidgetTimeline {
    /// How long a timeline lasts before the widget asks for the next.
    static let length: TimeInterval = 4 * 3600

    /// iOS decides when a widget is redrawn, and the last entry stands there until
    /// then. One from 6 PM still had yesterday's totals up at breakfast, as today's.
    static func late(from drawn: Date) -> Date { drawn.addingTimeInterval(length + 3600) }

    /// "Not updated since Tue 6:15 PM", in place of the totals from `late` on.
    static func notSince(_ drawn: Date, at date: Date) -> String? {
        date < late(from: drawn) ? nil : "Not updated since \(drawn.formatted(.dateTime.weekday(.abbreviated))) \(Format.time(drawn))"
    }

    /// `also` is when something else shown runs out.
    static func dates(from now: Date, also: Date? = nil, calendar: Calendar = .current) -> [Date] {
        let dates = stride(from: 0, through: length, by: 1800).map { now.addingTimeInterval($0) }
        let midnight = calendar.dateInterval(of: .day, for: now)?.end
        let extra = [midnight, also].compactMap { $0 }.filter { $0 > now && $0 < now.addingTimeInterval(length) }
        return Set(dates + extra).sorted()
    }

    /// And one more for when a sleep nobody ended counts as forgotten, if that is after
    /// the last. "Asleep 31 hr" stayed on the Lock Screen while Mina said she was awake.
    static func dates(_ drawn: [Date], asleepSince since: Date?) -> [Date] {
        guard let last = drawn.last, let since, !Logbook.isForgotten(since, at: last) else { return drawn }
        return drawn + [since.addingTimeInterval(Logbook.forgottenAfter + 1)]
    }

    static func logsDiapers(at dates: [Date], lookup: (Date) -> Bool) -> [Bool] {
        let calendar = Calendar.current
        var byDay = [Date: Bool]()
        return dates.map { date in
            let day = calendar.startOfDay(for: date)
            if let known = byDay[day] { return known }
            let logged = lookup(date)
            byDay[day] = logged
            return logged
        }
    }

    /// When to look again at a log that couldn't be opened. A widget drawn after
    /// a restart, before the first unlock, can't read it, and would go on saying
    /// so for as long as its entries last.
    static let retryAfter: TimeInterval = 10 * 60

    /// What a widget says when it has no baby to show. "No feeds yet" there told
    /// a parent of three weeks that the log was empty.
    static func notice(logOpened: Bool) -> String { logOpened ? "Open Mina to set up" : "Can't read the log yet" }
}
