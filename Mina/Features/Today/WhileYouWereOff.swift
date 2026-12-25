import SwiftUI

/// What others logged on other phones, for whoever comes on: once this phone has been
/// quiet or somebody else on, and on the first day with a log. The rows below have all of
/// it, but at 6 AM nobody reads down to the Tylenol of 11 PM, which no alert told of.
///
/// The card above has her last meal and the sleep she is in, so they aren't here.
struct Missed: Equatable {
    struct Child: Equatable, Identifiable {
        let id: Int
        /// Only with more than one here.
        let name: String?
        /// Each medicine that isn't plainly a vitamin and each fever of the last 24 hours, the
        /// latest first. One from before the shift matters no less.
        let doses: [String]
        /// "Since 10:00 PM: 3 feeds · 2 diapers, 1 dirty · slept 4:50 AM to 6:10 AM"
        let line: String?
        let notes: [String]
        let numbers: Numbers
    }

    struct Numbers: Equatable { var feeds = 0, foods = 0, wet = 0, dirty = 0, diapers = 0, milk = 0.0 }

    /// What there is of a child to look through.
    struct Log {
        let entries: [LogEntry]
        let name: String?
        /// When this phone was back, and when it was told of the time before that.
        let ended: Date
        let before: Date?
        /// Today shows her, and has a card of her above.
        let isOnScreen: Bool
        let isToddler: Bool
    }

    /// "Logged by Kim"
    let title: String
    let children: [Child]

    /// More than this and it only says how many: they are in the rows below.
    static let fewNotes = 2

    init?(_ logs: [Log], due: WhileOff.Due, unit: VolumeUnit, now: Date, calendar: Calendar = .current) {
        // Whoever logs has taken over, and seen what was there.
        if let shown = due.shown, logs.contains(where: { $0.entries.contains { $0.deviceID == Prefs.deviceID && !$0.isFromCamera && $0.createdAt ?? .distantPast > shown } }) { return nil }
        var told: [LogEntry] = []
        children = logs.enumerated().compactMap { index, log in
            let others = log.entries.filter { $0.isFromPartner && !Shifts.isMine($0) && $0.startedAt != nil }.sorted { $0.startedAt ?? now > $1.startedAt ?? now }
            let doses = others.filter { PartnerAlerts.mustBeTold($0) && now.timeIntervalSince($0.startedAt ?? now) < PartnerAlerts.mustBeToldWindow }
            // A sleep from before can have ended since.
            let news = others.filter { $0.startedAt ?? now >= due.since || $0.kind == .sleep && OpenTimers.end(of: $0, in: log.entries, now: now) >= due.since }
            // What came later was announced here, or could be. The other phone's clock may be ahead.
            func isFromThen(_ entry: LogEntry) -> Bool { min(entry.startedAt ?? now, entry.createdAt ?? now) <= log.ended.addingTimeInterval(5 * 60) }
            // This one was in it the last time.
            func wasShown(_ dose: LogEntry) -> Bool { log.before.map { max(dose.startedAt ?? now, dose.createdAt ?? now) <= $0 } ?? false }
            guard news.contains(where: isFromThen) || doses.contains(where: { isFromThen($0) && !wasShown($0) }) else { return nil }
            let child = Child(index, log, doses: doses, news: news, since: due.since, unit: unit, now: now, calendar: calendar)
            guard !child.doses.isEmpty || child.line != nil || !child.notes.isEmpty else { return nil }
            told += doses + news.filter { !doses.contains($0) }
            return child
        }
        guard !children.isEmpty else { return nil }
        title = Self.title(told.sorted { $0.startedAt ?? now > $1.startedAt ?? now })
    }

    /// Nothing here knows whether a phone without a name is the other parent's or a sitter's.
    private static func title(_ entries: [LogEntry]) -> String {
        let people = entries.filter { !$0.isFromCamera }
        var names: [String] = [], isUnnamed = false
        for name in (people.isEmpty ? entries : people).map({ $0.loggedBy ?? "" }) {
            if Shifts.isUnnamed(name) { isUnnamed = true } else if !names.contains(name) { names.append(name) }
        }
        guard let last = names.last else { return "Logged on another phone" }
        if isUnnamed { return "Logged by \(names.joined(separator: ", ")) and on another phone" }
        return "Logged by \(names.count == 1 ? last : "\(names.dropLast().joined(separator: ", ")) and \(last)")"
    }
}

extension Spoken {
    /// All of one child's in a sentence, after the title.
    static func missed(_ child: Missed.Child) -> String { sentence([child.name] + child.doses + [child.line] + child.notes) }
}

extension Missed.Child {
    fileprivate init(_ id: Int, _ log: Missed.Log, doses: [LogEntry], news: [LogEntry], since: Date, unit: VolumeUnit, now: Date, calendar: Calendar) {
        (self.id, name) = (id, log.name)
        self.doses = doses.map { entry in
            "\(entry.title(unit: unit, now: now)) at \(PartnerAlerts.time(of: entry, now: now))" + (Self.words(of: entry).map { ": \($0)" } ?? "")
        }

        // Up to midnight, as on the tiles: the other phone's clock may be a little ahead.
        let end = calendar.dateInterval(of: .day, for: now)?.end ?? now
        let sum = DaySummary(entries: news, from: since, to: end, now: now, calendar: calendar)
        numbers = Missed.Numbers(feeds: sum.feeds, foods: sum.foods, wet: sum.wet, dirty: sum.dirty, diapers: sum.diapers, milk: sum.bottleML)

        let written = news.filter { !doses.contains($0) && $0.visitMark == nil && ($0.kind == .note || Self.words(of: $0) != nil) }
        let areFew = written.count <= Missed.fewNotes
        notes = areFew ? written.map { entry in
            "\(entry.kind == .note && Self.words(of: entry) == nil ? "Photo" : entry.kind.title) at \(PartnerAlerts.time(of: entry, now: now))" + (Self.words(of: entry).map { ": \($0)" } ?? "")
        } : []

        let parts = Self.meals(sum, log, news: news, unit: unit, now: now)
            + [Self.diapers(sum), Self.sleep(log, news: news, now: now), areFew ? nil : Format.count(written.count, "note")].compactMap { $0 }
        let when = Shifts.since(since, now: now, calendar: calendar)
        line = parts.isEmpty ? nil : "\(when.prefix(1).uppercased())\(when.dropFirst()): \(parts.joined(separator: " · "))"
    }

    private static func words(of entry: LogEntry) -> String? {
        let words = PartnerAlerts.clip(entry.note ?? "")
        return words.isEmpty ? nil : "“\(words)”"
    }

    /// What she eats at the table and her milk, each if there was any.
    private static func meals(_ sum: DaySummary, _ log: Missed.Log, news: [LogEntry], unit: VolumeUnit, now: Date) -> [String] {
        let newest = log.entries.filter { $0.startedAt != nil }.sorted { $0.startedAt ?? now > $1.startedAt ?? now }
        // Which the card above is about, or would be.
        let last = TodayLog.lastMeal(among: newest, lastFeed: newest.first(where: \.kind.isFeed), isToddler: log.isToddler)
        func words(_ count: Int, _ name: String, isLast: Bool, _ what: @autoclosure () -> String) -> String? {
            guard count > 0 else { return nil }
            let counted = Format.count(count, name)
            // This parent's own is the last one then, and theirs says no more.
            guard isLast, let last, news.contains(last) else { return counted }
            if log.isOnScreen { return count == 1 ? nil : counted }
            return "\(counted), \(count == 1 ? "" : "the last ")\(what())at \(PartnerAlerts.time(of: last, now: now))"
        }
        return [words(sum.foods, "meal", isLast: last?.kind == .solid, ""),
                words(sum.feeds, "feed", isLast: last?.kind.isFeed ?? false, last.map { feed in
                    feed.kind == .nursing ? feed.side.map { "\($0.spoken) " } ?? "" : feed.amountML > 0 ? "\(unit.format(ml: feed.amountML)) " : ""
                } ?? "")].compactMap { $0 }
    }

    private static func diapers(_ sum: DaySummary) -> String? {
        guard sum.diapers > 0 else { return nil }
        if sum.dirty == 0 { return Format.count(sum.diapers, "wet diaper") }
        return sum.dirty == sum.diapers ? Format.count(sum.diapers, "dirty diaper") : "\(sum.diapers) diapers, \(sum.dirty) dirty"
    }

    /// The one she is in, or the last. Not when this parent logged it.
    private static func sleep(_ log: Missed.Log, news: [LogEntry], now: Date) -> String? {
        if let asleep = TodayLog.running(.sleep, in: log.entries, now: now) {
            return log.isOnScreen || !news.contains(asleep) ? nil : "asleep since \(PartnerAlerts.time(of: asleep, now: now))"
        }
        let sleeps = log.entries.filter { $0.kind == .sleep }.map { (entry: $0, end: OpenTimers.end(of: $0, in: log.entries, now: now)) }
        guard let last = sleeps.max(by: { $0.end < $1.end }), let start = last.entry.startedAt, last.end > start, news.contains(last.entry) else { return nil }
        return "slept \(Format.time(start)) to \(Format.time(last.end))"
    }
}

// MARK: On Today

/// Over the log buttons, and not there at all most of the time.
struct WhileYouWereOff: View {
    let facts: TodayFacts
    let entries: [LogEntry]
    let questions: [DuplicateQuestion]
    let unit: VolumeUnit
    let onAsk: (DuplicateQuestion) -> Void
    @AppStorage(WhileOff.key, store: Prefs.defaults) private var noted: String?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if let due = facts.due(WhileOff.read(noted)), let missed = facts.missed(due, among: entries, unit: unit) {
            MissedCard(missed: missed, question: questions.filter(\.isAboutADose).max { $0.at < $1.at }, onAsk: onAsk) { WhileOff.close(for: facts.children, isViewOnly: facts.canOnlyView) }
                // Mina can be running with nobody looking.
                .onChange(of: scenePhase, initial: true) { _, phase in if phase == .active { WhileOff.shown(for: facts.children, isViewOnly: facts.canOnlyView) } }
        }
    }
}

private struct MissedCard: View {
    let missed: Missed
    let question: DuplicateQuestion?
    let onAsk: (DuplicateQuestion) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(missed.title)
                    .font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(MinaTheme.textMuted).accessibilityLabel("Dismiss what was logged")
                .accessibilitySortPriority(-1)   // after what it closes
            }
            // Before anybody goes by the times below.
            if let question {
                Button { onAsk(question) } label: {
                    Label(question.title, systemImage: "questionmark.circle").multilineTextAlignment(.leading)
                }
                .buttonStyle(.bordered).tint(MinaTheme.accentText).font(.mina(.subheadline, weight: .semibold))
                .accessibilityHint("Shows both entries")
            }
            ForEach(missed.children) { child in
                VStack(alignment: .leading, spacing: 4) {
                    if let name = child.name { Text(name).font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.text) }
                    ForEach(Array(child.doses.enumerated()), id: \.offset) { _, dose in
                        Text(dose).font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.text)
                    }
                    if let line = child.line { Text(line).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary) }
                    ForEach(Array(child.notes.enumerated()), id: \.offset) { _, note in
                        Text(note).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Spoken.missed(child))
            }
        }
        .minaCard()
        .accessibilityElement(children: .contain)
    }
}

extension DuplicateQuestion {
    fileprivate var at: Date { pair.second.startedAt ?? .distantPast }
    /// Of a medicine that isn't plainly a vitamin.
    var isAboutADose: Bool { PartnerAlerts.mustBeTold(pair.first) || PartnerAlerts.mustBeTold(pair.second) }
}
