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

    /// How far apart two people put the start of the same thing. The halves of
    /// a split bottle, or a second diaper, are mostly further apart.
    static let closeness: TimeInterval = 5 * 60
    /// With a third of the kind this near, it is a cluster feed, a split bottle
    /// or a run of diapers, and there is no saying which two belong together.
    static let quiet: TimeInterval = 60 * 60

    /// Not medicine, ever: a dose given by each parent looks exactly like one
    /// dose logged twice, and that is the one that must stay in the log. Not
    /// what is often done twice on purpose (temperature, growth, pumping,
    /// stash, tummy time) or is in a parent's own words.
    static let kinds: Set<EntryKind> = [.bottle, .nursing, .diaper, .sleep, .bath]

    /// Pairs in `entries`, oldest first. Pass an hour more than is shown on
    /// either side, or a third entry just outside goes unseen.
    static func find(in entries: [LogEntry]) -> [LikelyDuplicate] {
        struct Group: Hashable { let baby: ObjectIdentifier?, kind: EntryKind }
        let groups = Dictionary(grouping: entries.filter { kinds.contains($0.kind) && $0.startedAt != nil }) {
            Group(baby: $0.baby.map(ObjectIdentifier.init), kind: $0.kind)
        }
        let pairs = groups.values.flatMap { group -> [LikelyDuplicate] in
            let sorted = group.sorted { start($0) < start($1) }
            return sorted.indices.dropLast().compactMap { index in
                let one = sorted[index], other = sorted[index + 1]
                if index > 0, start(one).timeIntervalSince(start(sorted[index - 1])) < quiet { return nil }
                if index + 2 < sorted.count, start(sorted[index + 2]).timeIntervalSince(start(other)) < quiet { return nil }
                return isSameEvent(one, other) ? pair(one, other) : nil
            }
        }
        return pairs.sorted { start($0.first) < start($1.first) }
    }

    private static func start(_ entry: LogEntry) -> Date { entry.startedAt ?? .distantPast }

    private static func isSameEvent(_ one: LogEntry, _ other: LogEntry) -> Bool {
        guard let phone = one.deviceID, let otherPhone = other.deviceID, phone != otherPhone,
              !isFromCamera(one), !isFromCamera(other),
              start(other).timeIntervalSince(start(one)) <= closeness else { return false }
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
        // 3 oz on one phone is 90 ml on the other, 1.5% more.
        let amounts = [one.amountML, other.amountML].filter { $0 > 0 }.sorted()
        if amounts.count == 2, amounts[1] > amounts[0] * 1.02 { return false }
        return agree(one.side, other.side) && agree(one.diaper, other.diaper) && agree(one.note, other.note)
    }

    private static func isFromCamera(_ entry: LogEntry) -> Bool { entry.label?.hasPrefix("nanit:") == true }

    /// The same, or one of them doesn't say.
    private static func agree<Value: Equatable>(_ one: Value?, _ other: Value?) -> Bool { one == nil || other == nil || one == other }

    /// By when they were logged, which no edit changes, so both phones agree.
    private static func pair(_ one: LogEntry, _ other: LogEntry) -> LikelyDuplicate {
        func order(_ entry: LogEntry) -> (Date, String) { (entry.createdAt ?? .distantPast, entry.id?.uuidString ?? "") }
        return order(one) <= order(other) ? LikelyDuplicate(first: one, second: other) : LikelyDuplicate(first: other, second: one)
    }
}
