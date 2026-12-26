import AppIntents
import CoreData
import CoreSpotlight
import Foundation

/// The log as data rather than speech: entries and day totals shaped so
/// Shortcuts, Spotlight and Apple Intelligence can read them, query them and
/// pass them into other shortcuts.

// MARK: Entries

/// A log entry as Siri, Shortcuts and Apple Intelligence see it.
struct LogEntryEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Log entry")
    static var defaultQuery = LogEntryQuery()

    let id: UUID
    @Property(title: "Kind") var kind: String
    @Property(title: "Time") var time: Date
    @Property(title: "Ended") var ended: Date?
    @Property(title: "Summary") var summary: String
    @Property(title: "Amount (ml)") var milliliters: Double
    @Property(title: "Logged by") var loggedBy: String?
    /// The row thumbnail, for Spotlight only; the full picture never leaves the store.
    let thumbnail: Data?
    /// Whose it is, on a phone with more than one baby.
    var babyName: String?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(summary)", subtitle: "\(subtitle)") }

    /// What stands for an entry that isn't here (any more).
    init(notFound id: UUID) {
        (self.id, thumbnail) = (id, nil)
        (kind, summary, time, milliliters) = ("", "An entry no longer in Mina", .distantPast, 0)
        (ended, loggedBy) = (nil, nil)
    }

    var subtitle: String { time == .distantPast ? "" : (babyName.map { "\($0), " } ?? "") + time.formatted(date: .abbreviated, time: .shortened) }

    init(entry: LogEntry, unit: VolumeUnit) {
        id = entry.id ?? UUID()
        thumbnail = entry.photoThumb
        kind = entry.kind.title
        time = entry.startedAt ?? .now
        ended = entry.endedAt
        summary = entry.title(unit: unit)
        milliliters = entry.amountML
        loggedBy = entry.loggedBy
    }

    /// What Spotlight should find: the newest entries of the log Mina shows. Nil
    /// when the log can't be opened yet, and then the index stays as it is. One
    /// that was deleted or is no longer shared is empty: its notes were still
    /// found. Asked like Siri, with twins and nobody picked, there was no answer
    /// and a picture deleted since stayed in the index.
    static func forSearch(in logbook: Logbook = .shared) async -> [LogEntryEntity]? {
        let unit = Prefs.unit, persistence = logbook.persistence, context = persistence.newBackgroundContext()
        return await context.perform {
            guard let babies = try? context.fetch(Baby.request()) else { return nil }
            guard let baby = persistence.preferredBaby(from: babies) else { return persistence.loadError == nil ? [] : nil }
            let isOneOfSeveral = FeedAlerts.oneLogEach(babies, shown: baby, isShared: persistence.isShared).count > 1
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "baby == %@", baby)
            request.fetchLimit = 300
            return (try? context.fetch(request))?.map { entry in
                var entity = LogEntryEntity(entry: entry, unit: unit)
                entity.summary = entry.surfaceTitle(unit: unit, now: .now, timed: false)
                if isOneOfSeveral { entity.babyName = baby.displayName }
                return entity
            }
        }
    }

    /// A medicine is found under its other names as well: "acetaminophen" for what was logged as "Tylenol".
    func matches(_ text: String) -> Bool { matches(HistorySearch.terms(text)) }

    fileprivate func matches(_ terms: [HistorySearch.Term]) -> Bool {
        let title = summary.lowercased(), type = kind.lowercased()
        return terms.indices.allSatisfy { index in
            let term = terms[index]
            if index + 1 < terms.count, Double(term.text) != nil,
               ["oz", "ml", "lb", "kg", "in", "cm", "°f", "°c", "mg", "mcg", "iu"].contains(terms[index + 1].text) {
                let words = title.split(whereSeparator: \.isWhitespace)
                return zip(words, words.dropFirst()).contains { $0 == term.text && $1 == terms[index + 1].text }
            }
            return title.contains(term.text) || type.contains(term.text)
                || loggedBy?.range(of: term.text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || !term.medicine.isEmpty && Medicines.named(in: summary).contains { term.medicine.contains($0.names[0]) }
        }
    }

    /// What Spotlight finds a result by, besides its two lines.
    var searchKeywords: [String] {
        [kind, "baby", "log"] + (babyName.map { [$0] } ?? []) + Medicines.named(in: summary).flatMap(\.names)
    }

    /// The second line of a result in Spotlight.
    var searchDescription: String {
        (babyName.map { "\($0): " } ?? "") + "\(kind) at \(time.formatted(date: .abbreviated, time: .shortened))"
    }
}

struct LogEntryQuery: EntityQuery, EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [LogEntryEntity] {
        await Self.entities(for: identifiers)
    }

    /// iOS asks for the entry behind a result before it runs `OpenEntryIntent`, and
    /// without an answer has nothing to run it with. So one that was deleted a moment ago,
    /// or whose log can't be read yet, is answered for too, and Mina says what became of it.
    static func entities(for identifiers: [UUID], logbook: Logbook = .shared) async -> [LogEntryEntity] {
        let found = (try? await entries(where: NSPredicate(format: "id IN %@", identifiers), logbook: logbook)) ?? []
        return identifiers.map { id in found.first { $0.id == id } ?? LogEntryEntity(notFound: id) }
    }

    func entities(matching string: String) async throws -> [LogEntryEntity] {
        try await Self.entries(matching: string)
    }

    func suggestedEntities() async throws -> [LogEntryEntity] { try await Self.entries(newest: 10) }

    /// The store looks through the whole log, the way History does. Only the
    /// newest are read as well, for what is on a row and nowhere in the store: "4 oz".
    static func entries(matching string: String, logbook: Logbook = .shared) async throws -> [LogEntryEntity] {
        let words = HistoryFilter.words(string)
        guard !words.isEmpty else { return try await entries(newest: 100, logbook: logbook) }
        let found = try await entries(where: NSCompoundPredicate(andPredicateWithSubpredicates: words), newest: 100, logbook: logbook), known = Set(found.map(\.id))
        let terms = HistorySearch.terms(string)
        let read = try await entries(newest: 300, logbook: logbook).filter { !known.contains($0.id) && $0.matches(terms) }
        return (found + read).sorted { $0.time > $1.time }
    }

    /// Every child's here, not only those of the one picked: with Ada picked, a
    /// shortcut that held on to Ben's bottle found nothing.
    static func entries(where condition: NSPredicate? = nil, newest limit: Int = 0, logbook: Logbook = .shared) async throws -> [LogEntryEntity] {
        let unit = Prefs.unit, persistence = logbook.persistence, context = persistence.newBackgroundContext()
        nonisolated(unsafe) let condition = condition   // only read, and by nobody else meanwhile
        return try await context.perform {
            let children = BabyQuery.one(ofEach: try context.fetch(Baby.request()), persistence: persistence)
            guard !children.isEmpty else { throw LogNotOpenError.instead(of: LogbookError.notSetUp, logOpened: persistence.loadError == nil) }
            return try children.flatMap { baby in
                let request = LogEntry.request()
                request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [NSPredicate(format: "baby == %@", baby)] + [condition].compactMap { $0 })
                request.fetchLimit = limit
                return try context.fetch(request).map { entry in
                    var entity = LogEntryEntity(entry: entry, unit: unit)
                    if children.count > 1 { entity.babyName = baby.displayName }
                    return entity
                }
            }.sorted { $0.time > $1.time }
        }
    }
}

// MARK: Days

/// "today" / "yesterday" in a Siri phrase.
enum RelativeDay: String, AppEnum {
    case today, yesterday

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Day")
    static var caseDisplayRepresentations: [RelativeDay: DisplayRepresentation] = [
        .today: "today", .yesterday: "yesterday",
    ]

    func date(now: Date = .now) -> Date {
        self == .today ? now : Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now
    }
}

/// One day's totals, as a value Shortcuts and Apple Intelligence can read.
struct DaySummaryEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Day summary")
    static var defaultQuery = DaySummaryQuery()

    /// The day and whose it is. See `parts`.
    var id: String
    @Property(title: "Day") var day: Date
    @Property(title: "Feeds") var feeds: Int
    @Property(title: "Bottle total (ml)") var bottleML: Double
    @Property(title: "Bottle total") var bottleText: String
    @Property(title: "Nursing minutes") var nursingMinutes: Int
    @Property(title: "Wet diapers") var wet: Int
    @Property(title: "Dirty diapers") var dirty: Int
    @Property(title: "Sleep hours") var sleepHours: Double
    @Property(title: "Sleep") var sleepText: String
    @Property(title: "Spoken summary") var spoken: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(day.formatted(date: .abbreviated, time: .omitted))", subtitle: "\(spoken)")
    }

    init(day: Date, summary: DaySummary, unit: VolumeUnit, babyName: String, babyID: UUID? = nil, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: day)
        id = Self.dayFormat(calendar).string(from: start) + (babyID.map { "|\($0.uuidString)" } ?? "")
        self.day = start
        feeds = summary.feeds
        bottleML = summary.bottleML
        bottleText = unit.format(ml: summary.bottleML)
        nursingMinutes = Int(summary.nursingSeconds / 60)
        wet = summary.wet
        dirty = summary.dirty
        sleepHours = (summary.sleepSeconds / 360).rounded() / 10
        sleepText = summary.sleepSeconds > 0 ? Format.spokenDuration(summary.sleepSeconds) : "none logged"
        guard summary.feeds + summary.foods + summary.diapers > 0 || summary.sleepSeconds > 0 else {
            spoken = "\(babyName) had no feeds, diapers or sleep logged."   // "0 feeds" is a baby who went without
            return
        }
        // None logged is not none, for these as for sleep. Only a toddler's day of meals isn't missing its feeds.
        var parts = summary.feeds > 0 ? [Format.count(summary.feeds, "feed")] : summary.foods == 0 ? ["no feeds logged"] : []
        if summary.foods > 0 { parts.append(Format.count(summary.foods, "food entry", "food entries")) }
        if summary.bottleML > 0 { parts.append("\(unit.format(ml: summary.bottleML)) by bottle") }
        if summary.nursingSeconds > 0 { parts.append("\(Format.count(Int(summary.nursingSeconds / 60), "minute")) nursing") }
        parts.append(summary.diapers > 0 ? "\(summary.wet) wet and \(summary.dirty) dirty \(summary.diapers == 1 ? "diaper" : "diapers")" : "no diapers logged")
        if summary.sleepSeconds > 0 { parts.append("\(Format.spokenDuration(summary.sleepSeconds)) of sleep") }
        spoken = "\(babyName) had " + parts.joined(separator: ", ") + "." + (summary.sleepSeconds > 0 ? "" : " No sleep was logged.")
    }

    /// "2026-05-01", in her parents' time zone.
    private static func dayFormat(_ calendar: Calendar) -> ISO8601DateFormatter {
        let format = ISO8601DateFormatter()
        format.formatOptions = .withFullDate
        format.timeZone = calendar.timeZone
        return format
    }

    /// What an id says. A shortcut saved by 1.1.1 has the moment the day began in
    /// it, which after a flight west is the evening before, and not whose day it
    /// is: it goes on meaning the baby picked in Mina.
    static func parts(of id: String, calendar: Calendar = .current) -> (day: Date, babyID: UUID?)? {
        let parts = id.split(separator: "|").map(String.init)
        guard let first = parts.first, let day = first.contains("T") ? ISO8601DateFormatter().date(from: first)
            : dayFormat(calendar).date(from: first).map({ $0.addingTimeInterval(12 * 3600) }) else { return nil }   // noon: not every day has a midnight
        guard parts.count > 1 else { return (day, nil) }
        return UUID(uuidString: parts[1]).map { (day, $0) }
    }

    static func load(day: Date, babyID: UUID? = nil, now: Date = .now, logbook: Logbook = .shared) async throws -> DaySummaryEntity {
        let unit = Prefs.unit
        do { return try await logbook.perform(babyID: babyID) { context, baby in
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: day)
            let from = calendar.date(byAdding: .day, value: -1, to: start) ?? start
            // The day after too: a timer nobody stopped ends where the next one starts.
            let to = calendar.date(byAdding: .day, value: 2, to: start) ?? start
            let entries = logbook.entries(for: baby, from: from, to: to, in: context)
            let entity = DaySummaryEntity(day: start, summary: DaySummary(entries: entries, day: start, now: now), unit: unit, babyName: baby.displayName, babyID: baby.id)
            entity.spoken += LongSleep.spoken(in: entries, birthDate: baby.birthDate, from: start, to: calendar.date(byAdding: .day, value: 1, to: start) ?? start, now: now)
            return entity
        } } catch { throw LogNotOpenError.instead(of: error, logOpened: logbook.persistence.loadError == nil) }
    }
}

struct DaySummaryQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DaySummaryEntity] { try await Self.days(identifiers) }

    static func days(_ identifiers: [String], logbook: Logbook = .shared) async throws -> [DaySummaryEntity] {
        var result: [DaySummaryEntity] = []
        for identifier in identifiers {
            guard let (day, babyID) = DaySummaryEntity.parts(of: identifier) else { continue }
            var entity = try await DaySummaryEntity.load(day: day, babyID: babyID, logbook: logbook)
            entity.id = identifier   // iOS looks for the one it asked for, also after a merge
            result.append(entity)
        }
        return result
    }

    /// Today, of each child here.
    func suggestedEntities() async throws -> [DaySummaryEntity] {
        let babies = try await BabyQuery().suggestedEntities()
        guard babies.count > 1 else { return [try await DaySummaryEntity.load(day: .now)] }
        var result: [DaySummaryEntity] = []
        for baby in babies { result.append(try await DaySummaryEntity.load(day: .now, babyID: baby.id)) }
        return result
    }
}

/// A building block for Shortcuts and Apple Intelligence: give it a day, get
/// the totals back as data. Not an App Shortcut itself; FeedStatusIntent
/// covers the spoken questions.
struct DaySummaryIntent: AppIntent {
    static var title: LocalizedStringResource = "Get a day's summary"
    static var description = IntentDescription("Feeds, diapers and sleep for one day, as values other shortcuts can use.")
    static var openAppWhenRun = false

    @Parameter(title: "Day", kind: .date)
    var day: Date

    /// Left empty, as in every shortcut from before it was asked for, it is the one picked in Mina.
    @Parameter(title: "Baby")
    var baby: BabyEntity?

    static var parameterSummary: some ParameterSummary { Summary("Summary for \(\.$day)") { \.$baby } }

    func perform() async throws -> some IntentResult & ReturnsValue<DaySummaryEntity> & ProvidesDialog {
        let day = day
        let entity = try await BabyChoice.named($baby) { try await DaySummaryEntity.load(day: day, babyID: $0) }
        return .result(value: entity, dialog: "\(entity.spoken)")
    }
}

struct RecentEntriesIntent: AppIntent {
    static var title: LocalizedStringResource = "Get recent entries"
    static var description = IntentDescription("The most recent log entries, newest first.")
    static var openAppWhenRun = false

    @Parameter(title: "How many", default: 10)
    var count: Int

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    func perform() async throws -> some IntentResult & ReturnsValue<[LogEntryEntity]> {
        let unit = Prefs.unit
        let count = max(1, min(count, 200))
        let entries = try await BabyChoice.perform(for: $baby) { context, baby in
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "baby == %@", baby)
            request.fetchLimit = count
            return try context.fetch(request).map { LogEntryEntity(entry: $0, unit: unit) }
        }
        return .result(value: entries)
    }
}

/// What a tap on a result in Spotlight runs, with Mina already on its way to the
/// screen. Without it the tap only opened Mina.
struct OpenEntryIntent: OpenIntent {
    static var title: LocalizedStringResource = "Open an entry"
    static var description = IntentDescription("Shows one entry of the log in Mina, to read or correct it.")
    static var openAppWhenRun = true

    @Parameter(title: "Entry")
    var target: LogEntryEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        EntryToOpen.shared.open(target.id)
        return .result()
    }
}

// MARK: Spotlight

/// Spotlight and Siri semantic search over recent entries (iOS 18+).
///
/// A refresh reads 300 entries and gives the index what is new about them, so it is
/// both coalesced and serialised: a burst of saves does it once a few seconds later,
/// and two never interleave (one's delete landing after the other's write would leave
/// an entry out of Spotlight).
enum EntryIndex {
    private static let rebuilds = SerialTasks()
    private static let coalesce = Throttle(interval: 5)
    /// A picture deleted just after it was added waits up to five seconds. Home
    /// before that, and Mina was suspended with it still in Search.
    private static let awake = BackgroundTime("Taking what was deleted out of Search")

    static func refresh() {
        guard #available(iOS 18.0, *) else { return }
        awake.begin()
        coalesce.call {
            awake.claim()
            rebuilds.enqueue {
                await rebuild()
                awake.end()
            }
        }
    }

    @available(iOS 18.0, *)
    private static func rebuild() async {
        let note = SearchNote(), index = CSSearchableIndex.default()
        guard let entities = await LogEntryEntity.forSearch(), let work = note.work(for: entities) else { return }
        note.forget()   // ended halfway, or turned down, all of it is to be done again
        var isDone = true
        if work.isAll {
            isDone = (try? await index.deleteAllSearchableItems()) != nil
        } else if !work.out.isEmpty {
            isDone = (try? await index.deleteAppEntities(identifiedBy: work.out, ofType: LogEntryEntity.self)) != nil
        }
        if !work.new.isEmpty, (try? await index.indexAppEntities(work.new)) == nil { isDone = false }
        if isDone { note.keep(entities, filledAt: work.filledAt) }
    }
}

/// What the index was last given, for the next launch, which mostly finds the log as
/// it was left, and for the next entry, the only one of 300 that is new then.
struct SearchNote {
    /// Not among what a new phone gets from a backup. Its index starts out empty.
    var file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("search-index")
    var version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""

    /// What is to be done to the index, in this order.
    struct Work {
        /// Everything out first, not only what is in `out`.
        var isAll = false
        /// What is gone, and what is changed: an entry that lost its picture must not
        /// keep it in Search, whatever iOS makes of a second one with the same id.
        var out: [UUID] = []
        var new: [LogEntryEntity] = []
        /// When all of it last went in.
        var filledAt: Date
    }

    private struct Kept: Codable {
        var version: String
        var filledAt: Date
        var marks: [UUID: UInt64]
    }

    /// Nil when these are in the index as they are. iOS can lose it without a word, so
    /// all of it goes in again once a day, however much was logged since.
    func work(for entities: [LogEntryEntity], now: Date = .now) -> Work? {
        guard let kept = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(Kept.self, from: $0) }),
              kept.version == version, (-1..<86_400).contains(now.timeIntervalSince(kept.filledAt)) else { return Work(isAll: true, new: entities, filledAt: now) }
        let marks = marks(entities), out = kept.marks.filter { marks[$0.key] != $0.value }.map(\.key), new = entities.filter { kept.marks[$0.id] != marks[$0.id] }
        return out.isEmpty && new.isEmpty ? nil : Work(out: out, new: new, filledAt: kept.filledAt)
    }

    func keep(_ entities: [LogEntryEntity], filledAt: Date) {
        try? JSONEncoder().encode(Kept(version: version, filledAt: filledAt, marks: marks(entities))).write(to: file, options: .atomic)
    }
    func forget() { try? FileManager.default.removeItem(at: file) }

    private func marks(_ entities: [LogEntryEntity]) -> [UUID: UInt64] {
        Dictionary(entities.map { ($0.id, mark($0)) }) { $0 &+ $1 }
    }

    /// Swift's own hashes are others in every launch.
    private func mark(_ entity: LogEntryEntity) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325   // FNV-1a
        func add(_ bytes: some Sequence<UInt8>) { for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 } }
        add("\(entity.summary)|\(entity.searchDescription)|\(entity.searchKeywords)|\(entity.time.timeIntervalSince1970)|".utf8)
        add("\(entity.ended?.timeIntervalSince1970 ?? 0)|\(entity.milliliters)|\(entity.loggedBy ?? "")|".utf8)
        add(entity.thumbnail ?? Data())
        return hash
    }
}

@available(iOS 18.0, *)
extension LogEntryEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = summary
        attributes.contentDescription = searchDescription
        attributes.keywords = searchKeywords
        attributes.thumbnailData = thumbnail
        return attributes
    }
}


/// A baby as Siri sees it, so "for Olivia" resolves by name and a two-baby
/// household gets asked "Which baby?" instead of a guess.
struct BabyEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Baby")
    static var defaultQuery = BabyQuery()

    let id: UUID
    @Property(title: "Name") var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(baby: Baby) { self.init(id: baby.id ?? UUID(), name: baby.displayName) }

    init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

struct BabyQuery: EntityQuery, EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [BabyEntity] {
        try await read { Self.entities(for: identifiers, among: $0) }
    }

    /// A shortcut can hold the id of a log that was merged into another, or that
    /// is no longer on this phone. Left out here, she would be nobody in
    /// particular, and the bottle would go to whoever is picked in Mina.
    static func entities(for identifiers: [UUID], among babies: [Baby], logbook: Logbook = .shared) -> [BabyEntity] {
        identifiers.map { BabyEntity(id: $0, name: logbook.baby($0, among: babies)?.displayName ?? "A baby no longer in Mina") }
    }

    func entities(matching string: String) async throws -> [BabyEntity] {
        let needle = string.lowercased()
        return try await suggestedEntities().filter { $0.name.lowercased().hasPrefix(needle) || needle.hasPrefix($0.name.lowercased()) }
    }
    func suggestedEntities() async throws -> [BabyEntity] {
        try await read { Self.one(ofEach: $0, persistence: .shared).map(BabyEntity.init) }
    }

    /// Whoever kept their own log after joining the partner's has her twice,
    /// under one name, and "Which baby?" had no answer. Only the one Mina shows.
    static func one(ofEach babies: [Baby], persistence: PersistenceController) -> [Baby] {
        guard let shown = persistence.preferredBaby(from: babies) else { return [] }
        return FeedAlerts.oneLogEach(babies, shown: shown, isShared: persistence.isShared)
    }

    private func read(_ entities: @escaping ([Baby]) -> [BabyEntity]) async throws -> [BabyEntity] {
        let context = PersistenceController.shared.newBackgroundContext()
        return try await context.perform { entities(try context.fetch(Baby.request())) }
    }
}
