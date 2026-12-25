import AppIntents
import CoreData
import Foundation

/// Everything Siri and Shortcuts can do: one intent per thing a parent says out
/// loud, each one writing through `Logbook` so a spoken feed is the same as a
/// tapped one, plus the phrase list that teaches Siri how to hear them.
///
/// The two enums below are declared in MinaModel.swift because the widget
/// target compiles that file and not this one; only their spoken forms live here.

// MARK: Spoken enums

extension NursingSide: AppEnum {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Side")
    static var caseDisplayRepresentations: [NursingSide: DisplayRepresentation] = [
        .left: "left", .right: "right", .both: "both",
    ]

    /// "on the left", "on both sides".
    var spoken: String { self == .both ? "on both sides" : "on the \(title.lowercased())" }
}

extension DiaperKind: AppEnum {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Diaper")
    static var caseDisplayRepresentations: [DiaperKind: DisplayRepresentation] = [
        .wet: DisplayRepresentation(title: "wet", synonyms: ["pee"]),
        .dirty: DisplayRepresentation(title: "dirty", synonyms: ["poopy", "poop", "poo"]),
        .both: DisplayRepresentation(title: "wet and dirty", synonyms: ["both", "full"]),
    ]
}

// MARK: Logging intents


/// Shared by every logging intent: picks the baby. When a household has more
/// than one, and none was named or picked, it asks, and logs nothing until it knows.
enum BabyChoice {
    static func resolve(_ chosen: BabyEntity?, ask: ([BabyEntity]) async throws -> UUID?) async throws -> UUID? {
        let persistence = PersistenceController.shared
        if persistence.loadError != nil { await MainActor.run { persistence.openMissingStores() } }
        let babies = (try? await BabyQuery().suggestedEntities()) ?? []
        return try await resolve(chosen, among: babies, selected: Prefs.selectedBabyID, shown: Prefs.shownBabyID, logOpened: persistence.loadError == nil, ask: ask)
    }

    /// The log of hers that Mina shows. A shortcut from before a parent joined the
    /// partner's holds the id of their own, and what went in there nobody saw.
    static func log(of chosen: BabyEntity?, among offered: [BabyEntity]) -> UUID? {
        guard let chosen, !offered.contains(where: { $0.id == chosen.id }) else { return chosen?.id }
        return offered.first { $0.name.lowercased() == chosen.name.lowercased() }?.id ?? chosen.id
    }

    /// Nil leaves it to `Logbook.perform`: there is one baby, or none. A log that
    /// isn't open yet looks like no baby at all, or like only the wrong one.
    /// `shown` is the one last on screen, for when none was picked.
    static func pick(_ chosen: UUID?, from babies: [UUID], selected: UUID?, shown: UUID? = nil, logOpened: Bool) throws -> UUID? {
        let named = chosen ?? selected
        if let named, babies.contains(named) { return named }
        if !logOpened, named != nil || babies.isEmpty || shown.map({ !babies.contains($0) }) ?? false { throw LogNotOpenError() }
        if let chosen { return chosen }
        if babies.count <= 1 { return nil }
        throw LogbookError.ambiguous
    }
}

/// Siri can start Mina after a restart, before the first unlock, when the log
/// can't be read. "Set up your baby first" was the wrong thing to say then.
struct LogNotOpenError: Error, LocalizedError, CustomLocalizedStringResourceConvertible {
    var errorDescription: String? { "Mina can't open the log yet. Unlock your iPhone, then try again." }
    var localizedStringResource: LocalizedStringResource { "Mina can't open the log yet. Unlock your iPhone, then try again." }

    static func instead(of error: Error, logOpened: Bool) -> Error {
        if case LogbookError.notSetUp = error, !logOpened { return LogNotOpenError() }
        return error
    }
}

struct LogBottleIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Log a bottle"
    static var description = IntentDescription("Records how much she drank from a bottle, right now.")
    static var openAppWhenRun = false

    @Parameter(title: "Amount", requestValueDialog: "How much did she drink?")
    var amount: FeedAmount

    static var parameterSummary: some ParameterSummary { Summary("Log a \(\.$amount) bottle") { \.$baby } }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let milliliters = amount.milliliters
        let snapshot = try await BabyChoice.perform(for: $baby) { context, baby in
            try Self.record(milliliters: milliliters, for: baby, in: context)
        }
        await FeedAlerts.settle()
        let amountText = Prefs.unit.format(ml: milliliters)
        return .result(dialog: "Logged \(amountText) for \(snapshot.babyName) at \(Format.time(snapshot.startedAt)).")
    }

    static func record(milliliters: Double, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared) throws -> EntrySnapshot {
        var draft = EntryDraft(kind: .bottle)
        draft.amountML = milliliters
        let entry = try logbook.add(draft, to: baby, in: context)
        Prefs.rememberBottle(ml: milliliters)   // only one that was saved
        return EntrySnapshot(entry: entry)
    }
}

struct LogNursingIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Log nursing"
    static var description = IntentDescription("Records a nursing session that just finished.")
    static var openAppWhenRun = false

    @Parameter(title: "Side", requestValueDialog: "Which side?")
    var side: NursingSide

    @Parameter(title: "Minutes")
    var minutes: Int?

    static var parameterSummary: some ParameterSummary { Summary("Log nursing on the \(\.$side) for \(\.$minutes) minutes") { \.$baby } }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let side = side
        let minutes = minutes.map { max(0, $0) }
        let (snapshot, stoppedTimer) = try await BabyChoice.perform(for: $baby) { context, baby in
            try Self.record(side: side, minutes: minutes, for: baby, in: context)
        }
        FeedAlerts.refresh()   // the minutes can move the start of a feed already counted
        await FeedAlerts.settle()
        if stoppedTimer { return .result(dialog: "\(Self.stopped(snapshot))") }
        var text = "Logged nursing \(side.spoken)"
        if let minutes { text += " for \(Format.count(minutes, "minute"))" }
        return .result(dialog: "\(text) for \(snapshot.babyName).")
    }

    /// The timer keeps its own sides, whichever one was said, so say those.
    static func stopped(_ entry: EntrySnapshot) -> String {
        let length = Format.spokenDuration((entry.endedAt ?? .now).timeIntervalSince(entry.startedAt))
        return "Stopped \(entry.babyName)'s nursing timer at \(length)" + (entry.side.map { ", \($0.spoken)" } ?? "") + "."
    }

    /// "She nursed" is over by the time it's said, so the entry is always
    /// closed; an open one is a running timer. A timer already running is that
    /// same feed: finish it instead of counting the feed twice. One left on
    /// since last night isn't; it is closed with only the length it recorded.
    /// Minutes said out loud beat the timer's, which may have been started late
    /// or left on; its start, and the sides tapped on it, stay.
    static func record(side: NursingSide, minutes: Int?, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) throws -> (EntrySnapshot, stoppedTimer: Bool) {
        if let minutes, Double(minutes) * 60 > CareTimerPolicy.maximumAge { throw TooLongError(minutes: minutes) }
        if let running = logbook.ongoingNursing(for: baby, in: context), let started = running.startedAt {
            if now.timeIntervalSince(started) < CareTimerPolicy.maximumAge {
                var end = now
                if let minutes, minutes > 0 {
                    let length = Double(minutes) * 60
                    if now.timeIntervalSince(started) < length { running.startedAt = now.addingTimeInterval(-length) }
                    else { end = started.addingTimeInterval(length) }
                }
                let feed = EntrySnapshot(entry: try logbook.endNursing(running, at: end, in: context))
                SpokenStop.remember(at: now, for: baby)
                return (feed, true)
            }
            try logbook.endNursing(running, at: ControlState.lastSwitch(of: running) ?? started, in: context)
        }
        var draft = EntryDraft(kind: .nursing, startedAt: now.addingTimeInterval(-Double(minutes ?? 0) * 60))
        draft.side = side
        draft.endedAt = now
        return (EntrySnapshot(entry: try logbook.add(draft, to: baby, in: context)), false)
    }
}

/// A shortcut that hands on seconds: twenty minutes were logged as 1200, and her last feed was then 20 hours ago.
struct TooLongError: Error, LocalizedError, CustomLocalizedStringResourceConvertible {
    let minutes: Int
    var errorDescription: String? { "\(minutes) minutes is too long for one feed, so nothing was logged." }
    var localizedStringResource: LocalizedStringResource { "\(minutes) minutes is too long for one feed, so nothing was logged." }
}

struct LogDiaperIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Log a diaper"
    static var description = IntentDescription("Records a diaper change.")
    static var openAppWhenRun = false

    @Parameter(title: "Diaper", requestValueDialog: "Wet, dirty, or both?")
    var kind: DiaperKind

    static var parameterSummary: some ParameterSummary { Summary("Log a \(\.$kind) diaper") { \.$baby } }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await logDiaper(kind, $baby))")
    }
}

/// Shared by the diaper intents so "Mina peed" and "Mina had a wet diaper" do the same thing.
private func logDiaper(_ kind: DiaperKind, _ chosen: IntentParameter<BabyEntity?>) async throws -> String {
    let snapshot = try await BabyChoice.perform(for: chosen) { context, baby in
        var draft = EntryDraft(kind: .diaper)
        draft.diaper = kind
        return EntrySnapshot(entry: try Logbook.shared.add(draft, to: baby, in: context))
    }
    return "Logged a \(kind.title.lowercased()) diaper for \(snapshot.babyName) at \(Format.time(snapshot.startedAt))."
}

struct LogPeeIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Log a pee"
    static var description = IntentDescription("Records a wet diaper.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await logDiaper(.wet, $baby))")
    }
}

struct LogPoopIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Log a poop"
    static var description = IntentDescription("Records a dirty diaper.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await logDiaper(.dirty, $baby))")
    }
}

struct LogPumpingIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Log pumping"
    static var description = IntentDescription("Records how much was pumped.")
    static var openAppWhenRun = false

    @Parameter(title: "Amount", requestValueDialog: "How much did you pump?")
    var amount: FeedAmount

    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$amount) pumped") { \.$baby } }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let milliliters = amount.milliliters
        let snapshot = try await BabyChoice.perform(for: $baby) { context, baby in
            var draft = EntryDraft(kind: .pumping)
            draft.amountML = milliliters
            draft.side = .both
            return EntrySnapshot(entry: try Logbook.shared.add(draft, to: baby, in: context))
        }
        return .result(dialog: "Logged \(Prefs.unit.format(ml: milliliters)) pumped for \(snapshot.babyName) at \(Format.time(snapshot.startedAt)).")
    }
}

struct StartSleepIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Start sleep"
    static var description = IntentDescription("Marks her as asleep from now.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (name, ongoingSince) = try await BabyChoice.perform(for: $baby) { context, baby -> (String, Date?) in
            let (sleep, wasAsleep) = try Logbook.shared.startSleep(for: baby, in: context)
            return (baby.displayName, wasAsleep ? sleep.startedAt : nil)
        }
        if let ongoingSince {
            return .result(dialog: "\(name) has already been asleep for \(Format.spokenDuration(Date.now.timeIntervalSince(ongoingSince))).")
        }
        return .result(dialog: "\(name)'s sleep started at \(Format.time(.now)).")
    }
}

struct EndSleepIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "End sleep"
    static var description = IntentDescription("Marks her as awake and closes the current sleep.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in
            try Self.wake(baby, in: context)
        }
        return .result(dialog: "\(reply)")
    }

    static func wake(_ baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) throws -> String {
        guard let sleep = try logbook.endSleep(for: baby, at: now, in: context), let started = sleep.startedAt else {
            return "\(baby.displayName) wasn't marked as asleep."
        }
        SpokenStop.remember(at: now, for: baby)
        // Closed without a length, so "she slept under a minute" would be wrong.
        if Logbook.isForgotten(started, at: now) {
            return "\(baby.displayName) is up. Nobody ended the sleep from \(started.formatted(.dateTime.weekday(.wide))) at \(Format.time(started)), so I can't say how long it was. You can set the end in Mina."
        }
        let slept = sleep.duration() ?? 0, isLong = slept > LongSleep.limit(birthDate: baby.birthDate, on: started)
        return "\(baby.displayName) is up. She slept \(Format.spokenDuration(slept))." + (isLong ? " That is very long for one sleep. If she woke sooner, you can set when in Mina." : "")
    }
}

struct LogWeightIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Log weight"
    static var description = IntentDescription("Records a weight as a growth entry.")
    static var openAppWhenRun = false

    @Parameter(title: "Weight", requestValueDialog: "How much does she weigh?")
    var weight: BabyWeight

    static var parameterSummary: some ParameterSummary { Summary("Log a weight of \(\.$weight)") { \.$baby } }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let grams = weight.grams
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in
            try Self.record(grams: grams, for: baby, in: context)
        }
        return .result(dialog: "\(reply)")
    }

    /// With what the growth sheet would have said, for nobody sees that here.
    static func record(grams: Double, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) throws -> String {
        var draft = EntryDraft(kind: .growth, startedAt: now)
        draft.weightGrams = grams
        try logbook.add(draft, to: baby, in: context)
        let advice = WeightAdvice(grams: grams, on: now, birth: logbook.birthWeight(for: baby, in: context), birthDate: baby.birthDate)
        return "Logged \(Measure.weight(grams: grams) ?? "") for \(baby.displayName)." + (advice.map { " " + $0.spoken } ?? "")
    }
}

/// An action in Shortcuts, but with no phrase of its own yet: an app gets ten
/// App Shortcuts and all ten are taken below. A parent who adds it to a shortcut
/// can start it by that shortcut's name, and Siri asks for the minutes.
struct LogTummyTimeIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Log tummy time"
    static var description = IntentDescription("Records tummy time that just finished.")
    static var openAppWhenRun = false

    @Parameter(title: "Minutes", inclusiveRange: (1, 60), requestValueDialog: "How many minutes?")
    var minutes: Int

    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$minutes) minutes of tummy time") { \.$baby } }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let minutes = minutes
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in
            try Self.record(minutes: minutes, for: baby, in: context)
        }
        return .result(dialog: "\(reply)")
    }

    /// Both parents may tell of the same ten minutes, or one of them twice. Told
    /// again, it stays one entry and takes the longer length.
    static func record(minutes: Int, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) throws -> String {
        let said = "\(Format.count(minutes, "minute")) of tummy time"
        let start = now.addingTimeInterval(-Double(minutes) * 60)
        guard let (entry, logged) = try sameSession(from: start, to: now, for: baby, in: context) else {
            var draft = EntryDraft(kind: .tummyTime, startedAt: start)
            draft.endedAt = now
            try logbook.add(draft, to: baby, in: context)
            return "Logged \(said) for \(baby.displayName)."
        }
        // Whole minutes, or the seconds between the two tellings would count.
        guard minutes > Int((logged / 60).rounded()) else {
            return "\(baby.displayName)'s tummy time at \(Format.time(entry.startedAt ?? start)) is already logged, \(Format.spokenDuration(logged))."
        }
        try logbook.requireWriteAccess(to: baby)
        entry.startedAt = start
        entry.endedAt = now
        try Logbook.commit(context)
        logbook.didChangeEntries(for: baby, in: context, feedChanged: false)
        SpokenStop.remember(at: now, for: baby)
        return "\(baby.displayName)'s tummy time was already logged. It's now \(Format.count(minutes, "minute"))."
    }

    /// Two that share at least half of the shorter one. Less than that is a
    /// second go whose length was rounded up.
    private static func sameSession(from start: Date, to end: Date, for baby: Baby, in context: NSManagedObjectContext) throws -> (LogEntry, TimeInterval)? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt < %@ AND endedAt > %@", baby, EntryKind.tummyTime.rawValue, end as NSDate, start as NSDate)
        for entry in try context.fetch(request) {
            guard let from = entry.startedAt, let to = entry.endedAt else { continue }
            let shared = min(to, end).timeIntervalSince(max(from, start))
            if shared >= min(to.timeIntervalSince(from), end.timeIntervalSince(start)) / 2 { return (entry, to.timeIntervalSince(from)) }
        }
        return nil
    }
}

// MARK: Asking intents

struct FeedStatusIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Last feed"
    static var description = IntentDescription("Says when she last ate and how today is going.")
    static var openAppWhenRun = false

    @Parameter(title: "Day")
    var day: RelativeDay?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let day, day == .yesterday {
            let entity = try await BabyChoice.named($baby) { try await DaySummaryEntity.load(day: day.date(), babyID: $0) }
            return .result(dialog: "Yesterday, \(entity.spoken)")
        }
        let now = Date.now
        let (name, last, lastPoop, summary, goals) = try await BabyChoice.perform(for: $baby) { context, baby -> (String, EntrySnapshot?, Date?, DaySummary, [Goal]) in
            let last = Logbook.shared.lastFeed(for: baby, in: context).map(EntrySnapshot.init)
            let lastPoop = Logbook.shared.lastDirtyDiaper(for: baby, in: context)?.startedAt
            let start = Calendar.current.startOfDay(for: now)
            let entries = Logbook.shared.entries(for: baby, from: Calendar.current.date(byAdding: .day, value: -1, to: start) ?? start, in: context)
            let summary = DaySummary(entries: entries, day: now, now: now), weight = Logbook.shared.latestWeight(for: baby, in: context)
            let goals = Goals.evaluate(summary: summary, lastFeed: last?.startedAt, stage: baby.guideStage(on: now), ageDays: baby.ageDays(on: now), weightGrams: weight?.grams, weighedAt: weight?.at, birth: weight?.birth,
                                       nurses: Logbook.shared.mostlyNurses(baby, now: now, in: context), logsDiapers: Logbook.shared.logsDiapers(for: baby, now: now, in: context), custom: Logbook.shared.goals(setFor: baby, in: context), now: now)
            return (baby.displayName, last, lastPoop, summary, goals)
        }
        let unit = Prefs.unit
        var text: String
        if let last {
            text = "\(name) last ate \(Format.spokenAgo(from: last.startedAt, to: now))"
            if last.kind == .bottle, last.amountML > 0 { text += ", a \(unit.format(ml: last.amountML)) bottle" }
            else if last.kind == .nursing { text += ", nursing" + (last.side.map { " \($0.spoken)" } ?? "") }
            text += " at \(Format.time(last.startedAt))."
        } else {
            text = "No feeds logged for \(name) yet."
        }
        text += Self.today(summary, unit: unit)
        if summary.foods > 0 { text += " Food today: \(Format.count(summary.foods, "entry", "entries"))." }
        if let lastPoop { text += " Last poop \(Format.spokenAgo(from: lastPoop, to: now))." }
        let progress = Goals.spoken(goals)
        if !progress.isEmpty { text += " Goals: \(progress)." }
        return .result(dialog: "\(text)")
    }
}

extension FeedStatusIntent {
    /// Said with the first diaper of the day too, before any feed: "how many
    /// diapers today" was left without an answer until she had eaten.
    static func today(_ summary: DaySummary, unit: VolumeUnit) -> String {
        guard summary.feeds > 0 || summary.diapers > 0 else { return "" }
        var text = " Today: \(Format.count(summary.feeds, "feed"))"
        if summary.bottleML > 0 { text += ", \(unit.format(ml: summary.bottleML)) by bottle" }
        // Pluralised on the day's total, not the dirty count: "1 wet and 0 dirty diaper".
        return text + ", \(summary.wet) wet and \(summary.dirty) dirty \(summary.diapers == 1 ? "diaper" : "diapers")."
    }
}

struct UndoLastEntryIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Undo the last entry"
    static var description = IntentDescription("Removes the last entry made from this phone within 15 minutes.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let named = try await baby == nil ? nil : BabyChoice.resolve($baby)
        let context = PersistenceController.shared.newBackgroundContext()
        let (last, stopWasLast) = await context.perform { (Self.lastLoggedBabyID(in: context), SpokenStop.wasLast(for: named, in: context)) }
        if stopWasLast {
            return .result(dialog: "Nothing was removed. The last thing you told me changed an entry that was already there. You can correct it in Mina.")
        }
        let hers = baby.map { " for \($0.name)" } ?? ""
        let nothing: IntentDialog = "Nothing was removed. This phone logged nothing\(hers) in the last 15 minutes. You can delete older entries in Mina."
        do {
            let babyID: UUID?
            if let known = named ?? last { babyID = known } else { babyID = try await BabyChoice.resolve(nil) { _ in throw LogbookError.ambiguous } }
            let result = try await Logbook.shared.perform(babyID: babyID) { context, baby in try Logbook.shared.undoLastEntry(for: baby, in: context) }
            await FeedAlerts.settle()
            guard let result else { return .result(dialog: nothing) }
            return .result(dialog: "\(Self.removed(result))")
        } catch LogbookError.ambiguous {
            return .result(dialog: nothing)   // whichever of the two: this phone never logged for either
        } catch { throw SpokenProblem.instead(of: error) }
    }

    /// Siri answers on a locked phone too, to whoever is in the room. A note is
    /// private there, so what a parent typed is not read out, only what it was.
    static func removed(_ entry: EntrySnapshot) -> String {
        let typed: [EntryKind] = [.note, .milestone, .medicine, .solid, .vaccine, .checkup]
        let what = typed.contains(entry.kind) ? "the \(entry.kind.title.lowercased())" : entry.title
        return "Removed \(what) for \(entry.babyName)."
    }

    /// The baby this phone last logged for. Right after "log a bottle for
    /// Olivia", undo means Olivia's bottle, not the selected baby's last one.
    static func lastLoggedBabyID(in context: NSManagedObjectContext) -> UUID? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "deviceID == %@ AND baby != nil AND createdAt <= %@", Prefs.deviceID, Date.now as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first?.baby?.id
    }
}

/// "Mina woke up" ends her sleep and makes no entry, nor does a longer tummy time.
/// "Undo the last entry" right after it took out the one before: a bottle that was real.
enum SpokenStop {
    private static let key = "siri.stoppedTimer", babyKey = "siri.stoppedTimerBaby"

    static func remember(at date: Date, for baby: Baby? = nil) {
        Prefs.defaults.set(date, forKey: key)
        Prefs.defaults.set(baby?.id?.uuidString, forKey: babyKey)
    }

    /// For as long as an entry can be undone, unless this phone has logged one since.
    /// With a child named, only what was hers counts.
    static func wasLast(for named: UUID? = nil, in context: NSManagedObjectContext, now: Date = .now) -> Bool {
        guard let stopped = Prefs.defaults.object(forKey: key) as? Date, stopped <= now, now.timeIntervalSince(stopped) < 15 * 60 else { return false }
        if let named, let whose = Prefs.defaults.string(forKey: babyKey), whose != named.uuidString { return false }
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "deviceID == %@ AND createdAt > %@ AND createdAt <= %@", Prefs.deviceID, stopped as NSDate, now as NSDate)
        return (try? context.fetch(request))?.allSatisfy { named != nil && $0.baby?.id != named } ?? false
    }
}

// MARK: Phrases

struct MinaShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor = .pink

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogBottleIntent(), phrases: [
            "\(.applicationName) ate \(\.$amount)",
            "\(.applicationName) just ate \(\.$amount)",
            "\(.applicationName) drank \(\.$amount)",
            "\(.applicationName) just drank \(\.$amount)",
            "\(.applicationName) had \(\.$amount)",
            "\(.applicationName) just had \(\.$amount)",
            "\(.applicationName) took \(\.$amount)",
            "We fed \(.applicationName) \(\.$amount)",
            "Log \(\.$amount) in \(.applicationName)",
            "\(.applicationName) ate",
            "Log a bottle for \(\.$baby) in \(.applicationName)",
            "\(\.$baby) ate in \(.applicationName)",
        ], shortTitle: "Log a bottle", systemImageName: "waterbottle.fill")

        AppShortcut(intent: LogNursingIntent(), phrases: [
            "\(.applicationName) nursed on the \(\.$side)",
            "\(.applicationName) nursed \(\.$side)",
            "\(.applicationName) fed on the \(\.$side)",
            "\(.applicationName) nursed",
            "Log nursing in \(.applicationName)",
        ], shortTitle: "Log nursing", systemImageName: "heart.fill")

        AppShortcut(intent: LogPeeIntent(), phrases: [
            "\(.applicationName) just peed",
            "\(.applicationName) peed",
            "\(.applicationName) had a pee",
            "\(.applicationName) did a pee",
            "\(.applicationName) is wet",
        ], shortTitle: "Log a pee", systemImageName: "drop.fill")

        AppShortcut(intent: LogPoopIntent(), phrases: [
            "\(.applicationName) just pooped",
            "\(.applicationName) pooped",
            "\(.applicationName) had a poop",
            "\(.applicationName) did a poo",
            "\(.applicationName) had a poopy diaper",
        ], shortTitle: "Log a poop", systemImageName: "drop.circle.fill")

        AppShortcut(intent: LogPumpingIntent(), phrases: [
            "I pumped \(\.$amount) for \(.applicationName)",
            "Pumped \(\.$amount) for \(.applicationName)",
            "Log \(\.$amount) pumped in \(.applicationName)",
            "Log pumping in \(.applicationName)",
            "I pumped for \(.applicationName)",
        ], shortTitle: "Log pumping", systemImageName: "arrow.down.to.line.circle.fill")

        AppShortcut(intent: StartSleepIntent(), phrases: [
            "\(.applicationName) is asleep",
            "\(.applicationName) fell asleep",
            "\(.applicationName) is napping",
            "\(.applicationName) went down",
            "Start sleep in \(.applicationName)",
            "\(\.$baby) is asleep in \(.applicationName)",
        ], shortTitle: "Start sleep", systemImageName: "moon.zzz.fill")

        AppShortcut(intent: EndSleepIntent(), phrases: [
            "\(.applicationName) is awake",
            "\(.applicationName) woke up",
            "\(.applicationName) is up",
            "End sleep in \(.applicationName)",
            "\(\.$baby) woke up in \(.applicationName)",
        ], shortTitle: "End sleep", systemImageName: "sun.max.fill")

        AppShortcut(intent: LogWeightIntent(), phrases: [
            "\(.applicationName) weighs \(\.$weight)",
            "\(.applicationName) is \(\.$weight)",
            "\(.applicationName) weighed \(\.$weight)",
            "\(.applicationName) weighs",
            "Log \(.applicationName)'s weight",
        ], shortTitle: "Log weight", systemImageName: "scalemass.fill")

        AppShortcut(intent: FeedStatusIntent(), phrases: [
            "When did \(.applicationName) last eat",
            "When did \(.applicationName) eat",
            "When was \(.applicationName) fed",
            "How much has \(.applicationName) eaten today",
            "How is \(.applicationName) doing today",
            "When did \(.applicationName) last poop",
            "How many diapers has \(.applicationName) had today",
            "How much did \(.applicationName) eat \(\.$day)",
            "How did \(.applicationName) sleep \(\.$day)",
            "How was \(.applicationName)'s day \(\.$day)",
            "When did \(\.$baby) last eat in \(.applicationName)",
        ], shortTitle: "Last feed", systemImageName: "clock.fill")

        AppShortcut(intent: UndoLastEntryIntent(), phrases: [
            "Undo the last entry in \(.applicationName)",
            "Undo my last log in \(.applicationName)",
            "Remove the last entry in \(.applicationName)",
        ], shortTitle: "Undo last entry", systemImageName: "arrow.uturn.backward.circle.fill")
    }
}
