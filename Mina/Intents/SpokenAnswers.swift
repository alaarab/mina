import AppIntents
import CoreData
import Foundation

/// What Siri says. A parent hears it once, holding a baby, and can't look back at it: what
/// was asked for comes first, then what else is of use, and nothing twice.

// MARK: When she can't

/// Why nothing was logged, and what to do. The sentences on the screens are to be read,
/// with the way through Settings in them: out loud the longest took twelve seconds.
struct SpokenProblem: Error, LocalizedError, CustomLocalizedStringResourceConvertible {
    let words: String
    var errorDescription: String? { words }
    var localizedStringResource: LocalizedStringResource { "\(words)" }

    static func instead(of error: Error) -> Error {
        switch error {
        // Also once iCloud is signed out, or the other parent stopped sharing. "Set up your
        // baby first" sounded as if there had never been one.
        case LogbookError.notSetUp: return SpokenProblem(words: "There's no log on this phone. Open Mina to start one or to get yours back.")
        case LogbookError.viewOnly: return SpokenProblem(words: "Not saved: you can only view this log. The parent who shared it can change that in Mina, under Settings, Sharing.")
        default: return error
        }
    }
}

extension BabyChoice {
    /// `work` with the log of the baby a phrase or a shortcut is about.
    static func perform<T>(for parameter: IntentParameter<BabyEntity?>, _ work: @escaping (NSManagedObjectContext, Baby) throws -> T) async throws -> T {
        try await named(parameter) { try await Logbook.shared.perform(babyID: $0, work) }
    }

    static func named<T>(_ parameter: IntentParameter<BabyEntity?>, _ work: (UUID?) async throws -> T) async throws -> T {
        do { return try await work(resolve(parameter)) } catch { throw SpokenProblem.instead(of: error) }
    }

    /// With two children and none picked, Siri said "Which baby?" and had stopped listening.
    /// Now she waits for the name, and the Action button has them to tap.
    static func resolve(_ parameter: IntentParameter<BabyEntity?>) async throws -> UUID? {
        try await resolve(parameter.wrappedValue) { babies in
            let picked: BabyEntity? = try await parameter.requestDisambiguation(among: babies, dialog: "Which baby?")
            return picked?.id
        }
    }

    static func resolve(_ chosen: BabyEntity?, among babies: [BabyEntity], selected: UUID?, shown: UUID?, logOpened: Bool, ask: ([BabyEntity]) async throws -> UUID?) async throws -> UUID? {
        do { return try pick(log(of: chosen, among: babies), from: babies.map(\.id), selected: selected, shown: shown, logOpened: logOpened) }
        catch LogbookError.ambiguous { return try await ask(babies) }
    }
}

// MARK: What was logged

extension FeedAmount {
    /// In the unit it was said in: "ten milliliters" was answered with "0.25 oz".
    var spoken: String { (rawValue.hasPrefix("oz") ? VolumeUnit.ounces : .milliliters).format(ml: milliliters) }
}

extension BabyWeight {
    var unit: BodyUnit { rawValue.hasPrefix("kg") ? .metric : .imperial }
}

extension EntrySnapshot {
    /// Two parents tell their phones of one bottle, and the day has two. Mina asks about it
    /// on Today, for whoever looks there. Whoever only talks to Siri never heard of it.
    func alsoLoggedByAnother(for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared) -> String {
        let lately = logbook.entries(for: baby, from: startedAt.addingTimeInterval(-2 * LikelyDuplicate.quiet), in: context)
        guard let id, let pair = LikelyDuplicate.find(in: lately).first(where: { $0.first.id == id || $0.second.id == id }),
              let at = (pair.first.id == id ? pair.second : pair.first).startedAt else { return "" }
        return " Another phone logged the same at \(Format.time(at)). If that was this one, say “undo the last entry in Mina”."
    }
}

extension Logbook {
    /// When she woke and after how long, if it was just now. One without a length was closed, not slept.
    func sleepThatEnded(within lately: TimeInterval, of now: Date, for baby: Baby, in context: NSManagedObjectContext) -> (woke: Date, slept: TimeInterval)? {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND endedAt > %@ AND endedAt <= %@", baby, EntryKind.sleep.rawValue, now.addingTimeInterval(-lately) as NSDate, now as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "endedAt", ascending: false)]
        request.fetchLimit = 1
        guard let sleep = (try? context.fetch(request))?.first, let start = sleep.startedAt, let end = sleep.endedAt, end > start else { return nil }
        return (end, end.timeIntervalSince(start))
    }
}

// MARK: How she is doing

/// The answer to "When did Mina last eat" and to every other question about today.
struct SpokenStatus {
    var name = ""
    var now = Date.now
    var unit = VolumeUnit.ounces
    /// From her first birthday a meal counts, as on Today.
    var isToddler = false
    var nursingNow: (since: Date, side: NursingSide?)?
    var milk: EntrySnapshot?
    var nextSide: NursingSide?
    /// When she last had something else. What it was a parent typed, and it isn't read out.
    var food: Date?
    var lastPoop: Date?
    var summary = DaySummary()
    var goals: [Goal] = []
    var longSleep = ""

    /// At 3 AM the day is three hours old, and "1 of 8 feeds" tells nobody anything.
    private var isNight: Bool { Calendar.current.component(.hour, from: now) < 5 }
    private var since: String { isNight ? "Since midnight" : "Today" }
    private var isEmpty: Bool { summary.feeds + summary.foods + summary.diapers == 0 && summary.sleepSeconds == 0 }

    /// Which of eight questions it was, Siri doesn't tell. Most ask for the first sentence.
    var lastMealAndToday: String {
        var said = [lastMeal]
        if let lastPoop { said.append("Last poop\(now.timeIntervalSince(lastPoop) < 86_400 ? "" : " logged") \(ago(lastPoop)).") }
        if !isEmpty { said.append(today + longSleep) }
        else if milk != nil || food != nil { said.append(isNight ? "Nothing logged since midnight." : "Nothing logged today yet.") }
        return said.joined(separator: " ")
    }

    /// "How much did Mina eat today", "How did Mina sleep today".
    var wholeDay: String {
        guard !isEmpty else { return isNight ? "Nothing logged for \(name) since midnight." : "Nothing logged for \(name) today yet." }
        return "\(since) \(name) has had \((eaten + slept + changed).joined(separator: ", "))." + (slept.isEmpty ? " No sleep was logged." : longSleep)
    }

    var today: String { "\(since): \((eaten + changed + slept).joined(separator: ", "))." }

    // MARK: The last meal

    private var lastMeal: String {
        if let nursingNow {
            return "\(name) is nursing now, \(Format.spokenDuration(now.timeIntervalSince(nursingNow.since))) so far" + (nursingNow.side.map { ", \($0.spoken)" } ?? "") + "."
        }
        guard let newest = [milk?.startedAt, food].compactMap({ $0 }).max() else { return "No feeds logged for \(name) yet." }
        // "Last ate 9 days ago" is what a phone says that nobody logs on.
        if now.timeIntervalSince(newest) >= 86_400 { return "The last \(isToddler ? "meal" : "feed") in \(name)'s log was \(ago(newest))." }
        guard let milk, milk.startedAt == newest || !isToddler && now.timeIntervalSince(milk.startedAt) < 86_400 else {
            return "\(name) last ate \(ago(newest)), at \(Format.time(newest))."
        }
        let when = "\(ago(milk.startedAt)), \(what(milk)) at \(Format.time(milk.startedAt))"
        let next = milk.kind == .nursing ? nextSide.map { " Next side: \($0.title.lowercased())." } ?? "" : ""
        // Under one, milk is what counts. After a spoon of banana it still said when she last had any.
        guard let food, food > milk.startedAt else { return "\(name) last ate \(when).\(next)" }
        return "\(name) last had milk \(when), and solid food \(ago(food)).\(next)"
    }

    private func what(_ milk: EntrySnapshot) -> String {
        if milk.kind == .nursing { return "nursing" + (milk.side.map { " \($0.spoken)" } ?? "") }
        return milk.amountML > 0 ? unit.format(ml: milk.amountML) : "a bottle"
    }
    private func ago(_ date: Date) -> String { Format.spokenAgo(from: date, to: now) }

    // MARK: The day

    /// "3 of 8 feeds" is both how many she had and how many it should be: they were said one after the other.
    private func progress(_ kind: Goal.Kind) -> String? {
        guard !isNight, let goal = goals.first(where: { $0.kind == kind }) else { return nil }
        let said = Goals.spoken([goal])
        return said.isEmpty ? nil : said
    }

    private var eaten: [String] {
        var parts: [String] = []
        // None logged is not none.
        if summary.feeds > 0 { parts.append(progress(.feeds) ?? Format.count(summary.feeds, "feed")) }
        else if summary.foods == 0 { parts.append("no feeds logged") }
        if summary.bottleML > 0 { parts.append(progress(.volume) ?? "\(unit.format(ml: summary.bottleML)) by bottle") }
        if summary.foods > 0 { parts.append(Format.count(summary.foods, "food entry", "food entries")) }
        return parts
    }

    private var changed: [String] {
        // A toddler on the potty has none, and nobody asks.
        guard summary.diapers > 0 else { return isToddler ? [] : ["no diapers logged"] }
        let wet = progress(.wet), dirty = progress(.dirty)
        // Pluralised on the day's total, not the dirty count: "1 wet and 0 dirty diaper".
        let noun = summary.diapers == 1 && wet == nil && dirty == nil ? "diaper" : "diapers"
        return ["\(wet ?? "\(summary.wet) wet") and \(dirty ?? "\(summary.dirty) dirty") \(noun)"]
    }

    private var slept: [String] { summary.sleepSeconds > 0 ? ["\(Format.spokenDuration(summary.sleepSeconds)) of sleep"] : [] }
}
