import Combine
import CoreData
import Foundation

/// What Today asks her log beyond the two days it shows, each looked up at most
/// once. The time has no index, and one would be a new schema, so every one of
/// these reads all of her entries. At 14,000 of them, two years in, that was 4 to
/// 11 ms apiece and 40 together, in SQLite alone, and Today asked again whenever
/// anything on it was drawn: for a tap, before the button moved.
///
/// Anything new that Today's body needs from the store goes in here. The rows of
/// an entry have it too, wherever they are shown, and so has the growth sheet.
final class TodayFacts {
    let baby: Baby
    let now: Date
    private let logbook: Logbook
    private let context: NSManagedObjectContext
    private var titles: [String: String] = [:]
    private var births: [NSManagedObjectID?: BirthWeight?] = [:]

    init(baby: Baby, now: Date, logbook: Logbook = .shared, in context: NSManagedObjectContext) {
        (self.baby, self.now, self.logbook, self.context) = (baby, now, logbook, context)
    }

    private(set) lazy var weight = logbook.latestWeight(for: baby, in: context)
    private(set) lazy var mostlyNurses = logbook.mostlyNurses(baby, now: now, in: context)
    private(set) lazy var logsDiapers = logbook.logsDiapers(for: baby, now: now, in: context)
    private(set) lazy var sleepBefore = logbook.sleepBefore(for: baby, now: now, in: context)
    private(set) lazy var nextFeed = TodayLog.nextFeed(for: baby, now: now, logbook: logbook, in: context)
    private(set) lazy var bottleML = logbook.bottleML(for: baby, now: now, in: context)
    private(set) lazy var stashML = logbook.stashBalance(for: baby, in: context)
    private(set) lazy var layout = TodayLayout(months: baby.guideStage(on: now)?.startMonth) {
        let from = Calendar.current.date(byAdding: .day, value: -TodayLayout.days, to: now) ?? now
        return Set(logbook.entries(for: baby, from: from, in: context).map(\.kind))
    }
    private lazy var previousFeed = logbook.lastFeed(for: baby, now: now, in: context)?.startedAt
    private(set) lazy var noFeedTitle = layout.isToddler
        ? TodayLog.noFeedTitle(for: baby, now: now, layout: layout, logbook: logbook, in: context)
        : TodayLog.feedTitle(last: previousFeed, now: now)
    private(set) lazy var isNew = TodayLog.isNew(baby, in: context)
    private(set) lazy var isViewOnly = logbook.persistence.isViewOnly(baby)
    /// Each child here once, for `FeedAlerts.wants`.
    private(set) lazy var children = FeedAlerts.children(shown: baby, logbook: logbook, in: context)

    /// Asked here, not in the view, where no test would notice that the weight she
    /// was born with, say, was left out.
    func goals(for summary: DaySummary, lastFeed: Date?, newborn: NewbornLog? = nil, custom: [Goal.Kind: Double]) -> [Goal] {
        Goals.evaluate(summary: summary, lastFeed: lastFeed ?? previousFeed, stage: baby.guideStage(on: now), ageDays: baby.ageDays(on: now),
                       weightGrams: weight?.grams, weighedAt: weight?.at, birth: weight?.birth, nurses: mostlyNurses, logsDiapers: logsDiapers, sleepBefore: sleepBefore,
                       lastWet: newborn?.lastWet, onlyBottles: newborn?.onlyBottles ?? false, custom: custom, now: now)
    }

    private lazy var diaperBefore: Date? = {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@ AND startedAt < %@", baby, EntryKind.diaper.rawValue, now.addingTimeInterval(-86_400) as NSDate)
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first?.startedAt
    }()

    func concern(_ goals: [Goal], summary: DaySummary, newborn: NewbornLog) -> String? {
        newborn.message(goals, summary: summary, weight: weight, birthDate: baby.birthDate, ageDays: baby.ageDays(on: now), diaperBefore: { self.diaperBefore })
    }

    /// What a row says under a weight. Only a weight looks anything up.
    func line(under entry: LogEntry) -> (text: String, isCall: Bool)? {
        guard entry.kind == .growth, entry.weightGrams > 0 else { return nil }
        return WeightAdvice.line(for: entry, newest: weight, birthDate: baby.birthDate, now: now)
    }

    /// What the weight being typed is held against; `edited` as in `Logbook.birthWeight`.
    func birthWeight(apartFrom edited: LogEntry?) -> BirthWeight? {
        if let known = births[edited?.objectID] { return known }
        let birth = logbook.birthWeight(for: baby, apartFrom: edited, in: context)
        births.updateValue(birth, forKey: edited?.objectID)
        return birth
    }

    /// The small line of a row. Without "by Kim" on Kim's own phone, where it stood under
    /// every row of the day; one that has it is somebody else's.
    func subtitle(of entry: LogEntry) -> String? {
        let mine = Prefs.yourName, subtitle = entry.subtitle
        return !mine.isEmpty && !entry.isFromPartner && entry.loggedBy == mine && subtitle == "by \(mine)" ? nil : subtitle
    }

    /// An open timer looks up what came after it to say how long it ran.
    func title(of entry: LogEntry, unit: VolumeUnit) -> String {
        guard entry.isOngoingSleep || entry.isOngoingNursing, let id = entry.id?.uuidString else { return entry.title(unit: unit, now: now) }
        let key = id + unit.rawValue
        if let title = titles[key] { return title }
        let title = entry.title(unit: unit, now: now)
        titles[key] = title
        return title
    }

    /// What this phone wasn't told of, see `Missed`. `entries` are Today's; those of a twin are read here.
    func missed(_ due: WhileOff.Due, among entries: [LogEntry], unit: VolumeUnit) -> Missed? {
        // The entries come from the view, which can be a step behind the log.
        if let asked, asked.due == due, asked.unit == unit, asked.entries == entries { return asked.missed }
        let logs = children.compactMap { child -> Missed.Log? in
            guard let id = child.id, let ended = due.ended[id] else { return nil }
            let read = child == baby ? entries : (try? context.fetch(TodayLog.request(for: child, now: now))) ?? []
            return Missed.Log(entries: read, name: logbook.nameToShow(for: child, in: context), ended: ended, before: due.before[id], isOnScreen: child == baby,
                              isToddler: child == baby ? layout.isToddler : (child.guideStage(on: now)?.startMonth ?? 0) >= 12)
        }
        let missed = Missed(logs, due: due, unit: unit, now: now)
        asked = (due, entries, unit, missed)
        return missed
    }

    func due(_ noted: WhileOff) -> WhileOff.Due? { noted.due(for: children, isShared: logbook.persistence.isShared, isViewOnly: canOnlyView, now: now) }

    func canOnlyView(_ child: Baby) -> Bool { child == baby ? isViewOnly : viewOnly.contains(child) }
    private lazy var viewOnly = children.filter { $0 != baby && logbook.persistence.isViewOnly($0) }
    private var asked: (due: WhileOff.Due, entries: [LogEntry], unit: VolumeUnit, missed: Missed?)?

    /// The questions for the pediatrician, on the day of a visit. `entries` are Today's.
    func visitLine(among entries: [LogEntry]) -> String? {
        VisitQuestion.todaysLine(among: entries, now: now) { openQuestions }
    }
    private lazy var openQuestions = (try? context.count(for: VisitQuestion.request(for: baby, marked: [.open]))) ?? 0
}

/// Keeps the facts from one redraw to the next, for as long as they are true:
/// until anything in the log changes here, a sync brings something, or the next
/// minute, which also covers midnight and whatever told nobody. Goals and which
/// child the alarm is for come from the settings, not the store, and aren't kept.
final class TodayLookups: ObservableObject {
    private var kept: (facts: TodayFacts, settings: [String])?
    private var watched: NSManagedObjectContext?
    private var observers: [NSObjectProtocol] = []

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func facts(for baby: Baby, now: Date, logbook: Logbook = .shared, in context: NSManagedObjectContext) -> TodayFacts {
        watch(context)
        // What `bottleML` falls back on. A widget's bottle changes it before the
        // entry itself gets here.
        let settings = ["\(Prefs.lastBottleML)", Prefs.unit.rawValue]
        if let kept, kept.facts.baby == baby, kept.facts.now == now, kept.settings == settings { return kept.facts }
        let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context)
        kept = (facts, settings)
        return facts
    }

    /// For a change from another process or iCloud, on hearing of it: the context
    /// may say so only after Today was drawn again.
    func forget() { kept = nil }

    private func watch(_ context: NSManagedObjectContext) {
        guard watched !== context else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        forget()
        watched = context
        // The second is for an entry that isn't loaded here, such as a weight of
        // last month her partner put right.
        observers = [Notification.Name.NSManagedObjectContextObjectsDidChange, .NSManagedObjectContextDidMergeChangesObjectIDs].map { name in
            NotificationCenter.default.addObserver(forName: name, object: context, queue: nil) { [weak self] _ in self?.forget() }
        }
    }
}
