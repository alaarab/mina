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
    /// Whose it is, for Spotlight, on a phone with more than one baby.
    var babyName: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(summary)", subtitle: "\(time.formatted(date: .abbreviated, time: .shortened))")
    }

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
    func matches(_ text: String) -> Bool {
        let needle = text.lowercased(), medicines = Medicines.named(in: text)
        return summary.lowercased().contains(needle) || kind.lowercased().contains(needle) || Medicines.named(in: summary).contains(where: medicines.contains)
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
        try await fetch { request in request.predicate = NSPredicate(format: "id IN %@", identifiers) }
    }

    func entities(matching string: String) async throws -> [LogEntryEntity] {
        let all = try await fetch { $0.fetchLimit = 300 }
        return all.filter { $0.matches(string) }
    }

    func suggestedEntities() async throws -> [LogEntryEntity] {
        try await fetch { $0.fetchLimit = 10 }
    }

    private func fetch(_ configure: @escaping (NSFetchRequest<LogEntry>) -> Void) async throws -> [LogEntryEntity] {
        let unit = Prefs.unit
        return try await Logbook.shared.perform { context, baby in
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "baby == %@", baby)
            configure(request)
            if let extra = request.predicate, !(extra.predicateFormat.contains("baby")) {
                request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [NSPredicate(format: "baby == %@", baby), extra])
            }
            return try context.fetch(request).map { LogEntryEntity(entry: $0, unit: unit) }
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

    let id: String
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

    init(day: Date, summary: DaySummary, unit: VolumeUnit, babyName: String, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: day)
        id = ISO8601DateFormatter().string(from: start)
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
        var parts = summary.feeds > 0 || summary.foods == 0 ? [Format.count(summary.feeds, "feed")] : []
        if summary.foods > 0 { parts.append(Format.count(summary.foods, "food entry", "food entries")) }
        if summary.bottleML > 0 { parts.append("\(unit.format(ml: summary.bottleML)) by bottle") }
        if summary.nursingSeconds > 0 { parts.append("\(Format.count(Int(summary.nursingSeconds / 60), "minute")) nursing") }
        parts.append("\(summary.wet) wet and \(summary.dirty) dirty \(summary.diapers == 1 ? "diaper" : "diapers")")
        if summary.sleepSeconds > 0 { parts.append("\(Format.spokenDuration(summary.sleepSeconds)) of sleep") }
        spoken = "\(babyName) had " + parts.joined(separator: ", ") + "." + (summary.sleepSeconds > 0 ? "" : " No sleep was logged.")
    }

    static func load(day: Date, babyID: UUID? = nil, now: Date = .now) async throws -> DaySummaryEntity {
        let unit = Prefs.unit
        return try await Logbook.shared.perform(babyID: babyID) { context, baby in
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: day)
            let from = calendar.date(byAdding: .day, value: -1, to: start) ?? start
            // The day after too: a timer nobody stopped ends where the next one starts.
            let to = calendar.date(byAdding: .day, value: 2, to: start) ?? start
            let entries = Logbook.shared.entries(for: baby, from: from, to: to, in: context)
            return DaySummaryEntity(day: start, summary: DaySummary(entries: entries, day: start, now: now), unit: unit, babyName: baby.displayName)
        }
    }
}

struct DaySummaryQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [DaySummaryEntity] {
        var result: [DaySummaryEntity] = []
        for identifier in identifiers {
            if let day = ISO8601DateFormatter().date(from: identifier) {
                result.append(try await DaySummaryEntity.load(day: day))
            }
        }
        return result
    }

    func suggestedEntities() async throws -> [DaySummaryEntity] {
        [try await DaySummaryEntity.load(day: .now)]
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

    static var parameterSummary: some ParameterSummary { Summary("Summary for \(\.$day)") }

    func perform() async throws -> some IntentResult & ReturnsValue<DaySummaryEntity> & ProvidesDialog {
        let entity = try await DaySummaryEntity.load(day: day, babyID: BabyChoice.resolve(nil))
        return .result(value: entity, dialog: "\(entity.spoken)")
    }
}

struct RecentEntriesIntent: AppIntent {
    static var title: LocalizedStringResource = "Get recent entries"
    static var description = IntentDescription("The most recent log entries, newest first.")
    static var openAppWhenRun = false

    @Parameter(title: "How many", default: 10)
    var count: Int

    func perform() async throws -> some IntentResult & ReturnsValue<[LogEntryEntity]> {
        let unit = Prefs.unit
        let count = max(1, min(count, 200))
        let entries = try await Logbook.shared.perform(babyID: BabyChoice.resolve(nil)) { context, baby in
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "baby == %@", baby)
            request.fetchLimit = count
            return try context.fetch(request).map { LogEntryEntity(entry: $0, unit: unit) }
        }
        return .result(value: entries)
    }
}

// MARK: Spotlight

/// Spotlight and Siri semantic search over recent entries (iOS 18+).
///
/// A refresh reads 300 entries and rewrites the whole index, so it is both
/// coalesced and serialised: a burst of saves rebuilds once a few seconds
/// later, and two rebuilds never interleave (one's delete landing after the
/// other's write would leave Spotlight empty).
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
        guard let entities = await LogEntryEntity.forSearch() else { return }
        try? await CSSearchableIndex.default().deleteAllSearchableItems()
        if !entities.isEmpty { try? await CSSearchableIndex.default().indexAppEntities(entities) }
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
