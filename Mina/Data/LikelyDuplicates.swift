import Foundation

/// Two entries that are probably one event both parents logged: each noted the
/// 6 o'clock bottle, and the day shows two.
///
/// This only finds them, for a parent to answer. Nothing here changes the log.
/// It would rather miss a pair than offer a wrong one, since a wrong yes
/// deletes something that happened. What it still can't tell apart is twins
/// fed at the same time into one log, so it has to stay a question.
struct LikelyDuplicate {
    let first: LogEntry
    /// The one logged later, the same one on every phone. Only the phone that
    /// logged it should offer to delete it: with both offline, each parent
    /// could otherwise delete the other's, and the event would be gone.
    let second: LogEntry
    let firstShown: EntryDraft
    let secondShown: EntryDraft

    init(first: LogEntry, second: LogEntry) {
        self.first = first
        self.second = second
        firstShown = EntryDraft(entry: first)
        secondShown = EntryDraft(entry: second)
    }

    /// How far apart two people put the start of the same thing. The halves of
    /// a split bottle, or a second diaper, are mostly further apart.
    static let closeness: TimeInterval = 5 * 60
    /// With a third of the kind this near, it is a cluster feed, a split bottle
    /// or a run of diapers, and there is no saying which two belong together.
    static let quiet: TimeInterval = 60 * 60

    /// Medicine too, and anywhere within the hour, whatever the amounts. "Tylenol" and
    /// "acetaminophen" are one dose logged twice, or a dose from each parent, and the
    /// question is right in both cases: neither phone knew of the other's, so nothing else
    /// tells them. The sheet says to keep both unless a parent is sure. A vitamin is like a bottle.
    /// Not what is often done twice on purpose (temperature, growth, pumping,
    /// stash, tummy time) or is in a parent's own words.
    static let kinds: Set<EntryKind> = [.bottle, .nursing, .diaper, .sleep, .bath, .medicine]

    /// Pairs in `entries`, oldest first. Pass an hour more than is shown on
    /// either side, or a third entry just outside goes unseen.
    static func find(in entries: [LogEntry]) -> [LikelyDuplicate] {
        struct Group: Hashable { let baby: ObjectIdentifier?, kind: EntryKind, medicine: String? }
        let groups = Dictionary(grouping: entries.filter { kinds.contains($0.kind) && $0.startedAt != nil }) {
            // Vitamin D given along with it says nothing about the Tylenol.
            Group(baby: $0.baby.map(ObjectIdentifier.init), kind: $0.kind, medicine: $0.kind == .medicine ? Medicines.key(of: $0.label ?? "") : nil)
        }
        let pairs = groups.values.flatMap { group -> [LikelyDuplicate] in
            let sorted = group.sorted { start($0) < start($1) }
            return sorted.indices.dropLast().compactMap { index in
                let one = sorted[index], other = sorted[index + 1]
                // Three doses in an hour are no cluster feed: each may be one too many.
                if !areDoses(one, other) {
                    if index > 0, start(one).timeIntervalSince(start(sorted[index - 1])) < quiet { return nil }
                    if index + 2 < sorted.count, start(sorted[index + 2]).timeIntervalSince(start(other)) < quiet { return nil }
                }
                return isSameEvent(one, other) ? pair(one, other) : nil
            }
        }
        return pairs.sorted { start($0.first) < start($1.first) }
    }

    private static func start(_ entry: LogEntry) -> Date { entry.startedAt ?? .distantPast }

    // MARK: One dose or two

    /// In seconds.
    var apart: TimeInterval { abs(Self.start(first).timeIntervalSince(Self.start(second))) }
    var amountsDiffer: Bool { first.kind == .medicine && !Self.sayTheSameDose(first, second) }
    /// More like two doses than the rest of what is found.
    var mayBeTwoDoses: Bool { first.kind == .medicine && (amountsDiffer || apart > Self.closeness) }

    // MARK: Rules

    private static func isSameEvent(_ one: LogEntry, _ other: LogEntry) -> Bool {
        guard let phone = one.deviceID, let otherPhone = other.deviceID, phone != otherPhone,
              !one.isFromCamera, !other.isFromCamera else { return false }
        let apart = start(other).timeIntervalSince(start(one))
        if areDoses(one, other) { return apart < quiet && Medicines.key(of: one.label ?? "") != nil }
        guard apart <= closeness else { return false }
        if one.kind == .sleep || one.kind == .nursing {
            // Still running, or nobody has said otherwise: when it ends is not
            // known yet. Open but over is a nap a later one followed, or
            // nursing told to Siri on 1.1.1.
            guard ![one, other].contains(where: { $0.openTimer(now: start($0))?.isRunning == true }) else { return false }
            // Without a length, it ends when it starts.
            let end = one.endedAt ?? start(one), otherEnd = other.endedAt ?? start(other)
            let bothHaveLength = end > start(one) && otherEnd > start(other)
            if bothHaveLength, abs(end.timeIntervalSince(otherEnd)) > closeness { return false }
        }
        if one.kind == .medicine, !sayTheSameDose(one, other) { return false }
        // 3 oz on one phone is 90 ml on the other, 1.5% more.
        let amounts = [one.amountML, other.amountML].filter { $0 > 0 }.sorted()
        if amounts.count == 2, amounts[1] > amounts[0] * 1.02 { return false }
        return agree(one.side, other.side) && agree(one.diaper, other.diaper) && agree(one.note, other.note)
    }

    /// Of a medicine that isn't plainly a vitamin.
    private static func areDoses(_ one: LogEntry, _ other: LogEntry) -> Bool {
        one.kind == .medicine && ![one, other].allSatisfy { Medicines.isPlainlyAVitamin($0.label ?? "") }
    }

    /// "2.5 ml" and "2.5mL", or one doesn't say. In two units nobody here can tell, so that's a no.
    private static func sayTheSameDose(_ one: LogEntry, _ other: LogEntry) -> Bool {
        let doses = [one, other].map { MedicineName.dose(in: $0.label ?? "").lowercased().filter { !$0.isWhitespace } }
        return doses.contains("") || doses[0] == doses[1]
    }

    /// The same, or one of them doesn't say.
    private static func agree<Value: Equatable>(_ one: Value?, _ other: Value?) -> Bool { one == nil || other == nil || one == other }

    /// By when they were logged, which no edit changes, so both phones agree.
    private static func pair(_ one: LogEntry, _ other: LogEntry) -> LikelyDuplicate {
        func order(_ entry: LogEntry) -> (Date, String) { (entry.createdAt ?? .distantPast, entry.id?.uuidString ?? "") }
        return order(one) <= order(other) ? LikelyDuplicate(first: one, second: other) : LikelyDuplicate(first: other, second: one)
    }
}

extension LogEntry {
    /// Written down by itself, on whichever phone looked first.
    var isFromCamera: Bool { label?.hasPrefix("nanit:") == true }
}
