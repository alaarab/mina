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

    @Parameter(title: "Amount", requestValueDialog: "How much did she drink from the bottle?")
    var amount: FeedAmount

    static var parameterSummary: some ParameterSummary { Summary("Log a \(\.$amount) bottle") { \.$baby } }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let amount = amount
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in try Self.reply(to: amount, for: baby, in: context) }
        await FeedAlerts.settle()
        return .result(dialog: "\(reply)")
    }

    /// "Mina took 10 milliliters" may have been about a medicine, so it says what it was taken for.
    static func reply(to amount: FeedAmount, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared) throws -> String {
        let bottle = try record(milliliters: amount.milliliters, for: baby, in: context, logbook: logbook)
        return "Logged a bottle of \(amount.spoken) for \(bottle.babyName) at \(Format.time(bottle.startedAt))." + bottle.alsoLoggedByAnother(for: baby, in: context, logbook: logbook)
    }

    static func record(milliliters: Double, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared) throws -> EntrySnapshot {
        var draft = EntryDraft(kind: .bottle)
        draft.amountML = milliliters
        let entry = try logbook.add(draft, to: baby, in: context)
        Prefs.rememberBottle(ml: milliliters, for: baby.id)   // only one that was saved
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
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in try Self.reply(side: side, minutes: minutes, for: baby, in: context) }
        FeedAlerts.refresh()   // the minutes can move the start of a feed already counted
        await FeedAlerts.settle()
        return .result(dialog: "\(reply)")
    }

    static func reply(side: NursingSide, minutes: Int?, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared) throws -> String {
        let (feed, stoppedTimer) = try record(side: side, minutes: minutes, for: baby, in: context, logbook: logbook)
        if stoppedTimer { return stopped(feed) }
        return "Logged nursing \(side.spoken)" + (minutes.map { " for \(Format.count($0, "minute"))" } ?? "") + " for \(feed.babyName)."
            + feed.alsoLoggedByAnother(for: baby, in: context, logbook: logbook)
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
                var end = now, correctedStart: Date?
                if let minutes, minutes > 0 {
                    let length = Double(minutes) * 60
                    if now.timeIntervalSince(started) < length { correctedStart = now.addingTimeInterval(-length) }
                    else { end = started.addingTimeInterval(length) }
                }
                let feed = EntrySnapshot(entry: try logbook.endNursing(running, at: end, startingAt: correctedStart, in: context))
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
    try await BabyChoice.perform(for: chosen) { context, baby in try LogDiaperIntent.reply(to: kind, for: baby, in: context) }
}

extension LogDiaperIntent {
    static func reply(to kind: DiaperKind, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared) throws -> String {
        var draft = EntryDraft(kind: .diaper)
        draft.diaper = kind
        let diaper = EntrySnapshot(entry: try logbook.add(draft, to: baby, in: context))
        return "Logged a \(kind.title.lowercased()) diaper for \(diaper.babyName) at \(Format.time(diaper.startedAt))." + diaper.alsoLoggedByAnother(for: baby, in: context, logbook: logbook)
    }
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
        let amount = amount
        let snapshot = try await BabyChoice.perform(for: $baby) { context, baby in
            var draft = EntryDraft(kind: .pumping)
            draft.amountML = amount.milliliters
            draft.side = .both
            return EntrySnapshot(entry: try Logbook.shared.add(draft, to: baby, in: context))
        }
        return .result(dialog: "Logged \(amount.spoken) pumped for \(snapshot.babyName) at \(Format.time(snapshot.startedAt)).")
    }
}

struct StartSleepIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Start sleep"
    static var description = IntentDescription("Marks her as asleep from now.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in try Self.fallAsleep(baby, in: context) }
        return .result(dialog: "\(reply)")
    }

    static func fallAsleep(_ baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) throws -> String {
        let name = baby.displayName, (sleep, wasAsleep) = try logbook.startSleep(for: baby, at: now, in: context)
        guard wasAsleep, let since = sleep.startedAt else { return "\(name)'s sleep started at \(Format.time(now))." }
        // Last night's, that nobody ended. "Already asleep for 15 hours" didn't tell her parent that this nap isn't in the log.
        if now.timeIntervalSince(since) > LongSleep.limit(birthDate: baby.birthDate, on: since) {
            let day = Calendar.current.isDate(since, inSameDayAs: now) ? "" : "yesterday at "
            return "No new sleep started. \(name) is still marked as asleep since \(day)\(Format.time(since)). Open Mina to set when she woke."
        }
        return "\(name) has already been asleep for \(Format.spokenDuration(now.timeIntervalSince(since)))."
    }
}

struct EndSleepIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "End sleep"
    static var description = IntentDescription("Marks her as awake and closes the current sleep.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in try Self.wake(baby, in: context) }
        return .result(dialog: "\(reply)")
    }

    static func wake(_ baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) throws -> String {
        guard let sleep = try logbook.endSleep(for: baby, at: now, in: context), let started = sleep.startedAt else {
            // The other parent was quicker.
            if let (woke, slept) = logbook.sleepThatEnded(within: 30 * 60, of: now, for: baby, in: context) {
                return "\(baby.displayName)'s sleep already ended at \(Format.time(woke)), after \(Format.spokenDuration(slept))."
            }
            return "\(baby.displayName) wasn't marked as asleep, so nothing was saved. You can add the sleep in Mina."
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
        let weight = weight
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in try Self.record(grams: weight.grams, unit: weight.unit, for: baby, in: context) }
        return .result(dialog: "\(reply)")
    }

    /// With what the growth sheet would have said, for nobody sees that here.
    static func record(grams: Double, unit: BodyUnit = Prefs.bodyUnit, for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) throws -> String {
        var draft = EntryDraft(kind: .growth, startedAt: now)
        draft.weightGrams = grams
        try logbook.add(draft, to: baby, in: context)
        let advice = WeightAdvice(grams: grams, on: now, birth: logbook.birthWeight(for: baby, in: context), birthDate: baby.birthDate)
        return "Logged \(Measure.weight(grams: grams, unit: unit) ?? "") for \(baby.displayName)." + (advice.map { " " + $0.spoken } ?? "")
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
        let reply = try await BabyChoice.perform(for: $baby) { context, baby in try Self.record(minutes: minutes, for: baby, in: context) }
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
        let day = day
        if day == .yesterday {
            let entity = try await BabyChoice.named($baby) { try await DaySummaryEntity.load(day: RelativeDay.yesterday.date(), babyID: $0) }
            return .result(dialog: "Yesterday, \(entity.spoken)")
        }
        let status = try await BabyChoice.perform(for: $baby) { context, baby in SpokenStatus(of: baby, in: context) }
        return .result(dialog: "\(day == .today ? status.wholeDay : status.lastMealAndToday)")
    }
}

extension SpokenStatus {
    init(of baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) {
        let calendar = Calendar.current, start = calendar.startOfDay(for: now), stage = baby.guideStage(on: now)
        let entries = logbook.entries(for: baby, from: calendar.date(byAdding: .day, value: -1, to: start) ?? start, in: context)
        (name, self.now, unit) = (baby.displayName, now, Prefs.unit)
        isToddler = TodayLayout(months: stage?.startMonth) { [] }.isToddler
        if let timer = logbook.ongoingNursing(for: baby, in: context), let since = timer.startedAt, since <= now, now.timeIntervalSince(since) < CareTimerPolicy.maximumAge {
            nursingNow = (since, Logbook.sideLog(of: timer).last?.side ?? timer.side)
        }
        milk = logbook.lastFeed(for: baby, now: now, in: context).map(EntrySnapshot.init)
        nextSide = Prefs.lastNursingSide == nil ? nil : Prefs.suggestedNursingSide
        let meals = LogEntry.request()
        meals.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.solid.rawValue)
        meals.fetchLimit = 1
        food = (try? context.fetch(meals))?.first?.startedAt
        lastPoop = logbook.lastDirtyDiaper(for: baby, in: context)?.startedAt
        summary = DaySummary(entries: entries, day: now, now: now)
        let weight = logbook.latestWeight(for: baby, in: context)
        goals = Goals.evaluate(summary: summary, lastFeed: milk?.startedAt, stage: stage, ageDays: baby.ageDays(on: now), weightGrams: weight?.grams, weighedAt: weight?.at, birth: weight?.birth,
                               nurses: logbook.mostlyNurses(baby, now: now, in: context), logsDiapers: logbook.logsDiapers(for: baby, now: now, in: context), custom: logbook.goals(setFor: baby, in: context), now: now)
        longSleep = LongSleep.spoken(in: entries, birthDate: baby.birthDate, from: start, to: calendar.date(byAdding: .day, value: 1, to: start) ?? now, now: now)
    }
}

struct UndoLastEntryIntent: AppIntent {
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var title: LocalizedStringResource = "Undo the last entry"
    static var description = IntentDescription("Removes the last entry made from this phone within 15 minutes.")
    static var openAppWhenRun = false

    /// The last entry on this phone could be in either log.
    @MainActor
    static func openLogs(_ persistence: PersistenceController) throws {
        if persistence.loadError != nil { persistence.openMissingStores() }
        guard persistence.loadError == nil else { throw LogNotOpenError() }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        if baby == nil { try await Self.openLogs(.shared) }
        let named = try await baby == nil ? nil : BabyChoice.resolve($baby)
        let context = PersistenceController.shared.newBackgroundContext()
        let (last, stopWasLast) = await context.perform { (Self.lastLoggedBabyID(in: context), SpokenStop.wasLast(for: named, in: context)) }
        if stopWasLast {
            return .result(dialog: "Nothing was removed. The last thing you told me changed an entry that was already there. You can correct it in Mina.")
        }
        let hers = baby.map { " for \($0.name)" } ?? ""
        let nothing: IntentDialog = "Nothing was removed. This phone logged nothing\(hers) in the last 15 minutes. You can delete older entries in Mina."
        guard let babyID = named ?? last else { return .result(dialog: nothing) }
        do {
            let result = try await Logbook.shared.perform(babyID: babyID) { context, baby in try Logbook.shared.undoLastEntry(for: baby, in: context) }
            await FeedAlerts.settle()
            guard let result else { return .result(dialog: nothing) }
            return .result(dialog: "\(Self.removed(result))")
        } catch { throw SpokenProblem.instead(of: error) }
    }

    /// Siri answers on a locked phone too, to whoever is in the room. A note is
    /// private there, so what a parent typed is not read out, only what it was.
    static func removed(_ entry: EntrySnapshot) -> String {
        var what = entry.kind.title.lowercased()
        switch entry.kind {
        case .bottle where entry.amountML > 0: what = "\(Prefs.unit.format(ml: entry.amountML)) bottle"
        case .pumping where entry.amountML > 0: what = "\(Prefs.unit.format(ml: entry.amountML)) pumped"
        case .nursing: what += entry.side.map { " \($0.spoken)" } ?? ""
        case .diaper: what = (entry.diaper.map { $0 == .both ? "wet and dirty " : "\($0.title.lowercased()) " } ?? "") + what
        case .growth: what = "measurement"   // mostly a weight, and "the growth" is none
        case .stash: what = "entry about the milk stash"
        default: break
        }
        return "Removed the \(what) for \(entry.babyName)."
    }

    /// The baby this phone last logged for. Right after "log a bottle for
    /// Olivia", undo means Olivia's bottle, not the selected baby's last one.
    static func lastLoggedBabyID(in context: NSManagedObjectContext) -> UUID? {
        try? Logbook.lastLoggedHere(in: context)?.baby?.id
    }
}

/// "Mina woke up" ends her sleep and makes no entry, nor does a longer tummy time.
/// "Undo the last entry" right after it took out the one before: a bottle that was real.
enum SpokenStop {
    private static let key = "siri.stoppedTimer", babyKey = "siri.stoppedTimerBaby"
    private static let lock = NSLock()

    private static var stops: [String: Date] {
        let saved = Prefs.defaults.object(forKey: key)
        // Earlier versions kept one date, with the baby's id beside it.
        if let date = saved as? Date { return [Prefs.defaults.string(forKey: babyKey) ?? "": date] }
        return saved as? [String: Date] ?? [:]
    }

    static func remember(at date: Date, for baby: Baby? = nil) {
        let id = baby?.id?.uuidString
        lock.lock(); defer { lock.unlock() }
        var latest = date == .distantPast ? [:] : stops
        latest[id ?? ""] = date
        Prefs.defaults.set(latest, forKey: key)
        Prefs.defaults.removeObject(forKey: babyKey)
    }

    /// For as long as an entry can be undone, unless this phone has logged one since.
    /// With a child named, only what was hers counts.
    static func wasLast(for named: UUID? = nil, in context: NSManagedObjectContext, now: Date = .now) -> Bool {
        let dates = stops.filter { id, date in
            date <= now && (named == nil || id.isEmpty || id == named?.uuidString)
        }
        guard let stopped = dates.values.max(), now.timeIntervalSince(stopped) < 15 * 60 else { return false }
        guard let logged = try? Logbook.lastLoggedHere(for: named, now: now, in: context)?.createdAt else { return true }
        return logged <= stopped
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
