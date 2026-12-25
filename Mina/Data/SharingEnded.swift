import CoreData
import Foundation

/// After sharing ends. The other parent's shifts and "I'm on" are still in the
/// log then, for a phone that no longer has it: this one gave that phone its
/// half hour to ring, every night, and Today said "Kim is on".
///
/// A log that isn't shared can still be on two parents' phones, when both use
/// one Apple Account. So shifts go only if somebody was on the share and is not
/// any more, or if what a phone logged shows that it is another account's.
/// Where that leaves a doubt they go: with nobody on, every phone rings.
///
/// With three on it, a sitter perhaps, it can also end for one of them.
enum SharingEnded {
    /// Who is on the share, besides this parent.
    enum Others { case accepted, invited, nobody }

    private static let sharedKey = "sharing.withOthers"     // [baby id]
    private static let goneKey = "sharing.gonePhones"       // [baby id: [device id]]
    private static let clearedKey = "shifts.clearedAt"      // [baby id: seconds]
    private static let peopleKey = "sharing.people"         // [baby id: [iCloud's names for them]]
    static let keys = [sharedKey, goneKey, clearedKey, peopleKey]

    /// `others` is nil when the share can't be read, and so is `isOnThisAccount`
    /// for a phone that nothing is known of. `people` are iCloud's names for those
    /// who accepted, empty for one it hasn't named, and `account` is the one a
    /// phone logs with. Returns whether shifts were cleared.
    @discardableResult
    static func check(_ baby: Baby, in context: NSManagedObjectContext, others: () -> Others?, isOnThisAccount: (String) -> Bool?,
                      people: () -> [String]? = { nil }, account: (String) -> String? = { _ in nil }, now: Date = .now) throws -> Bool {
        let blocks = Shifts.blocks(for: baby)
        let takenOver = baby.onDutyDeviceID != nil && !Shifts.tookOver(baby)
        // Reading the share costs a search, and most logs have no shifts.
        guard let id = baby.id?.uuidString, takenOver || !blocks.allSatisfy(Shifts.isMine), let others = others() else { return false }
        let wasShared = shared.contains(id)
        if others == .accepted {
            if !wasShared { shared.append(id) }
            let on = people()
            // Whoever is back rings again.
            if let out = gone[id] {
                let still = out.filter { phone in on.flatMap { on in account(phone).map { !on.contains($0) } } ?? false }
                if still != out { gone[id] = still.isEmpty ? nil : still }
            }
            guard let on else { return false }
            let before = known[id] ?? []
            let isOneLess = on.count < before.count || !(before + on).contains("") && !Set(before).subtracting(on).isEmpty
            // Whoever is shown to be on it still keeps their shifts, and nobody else.
            // Apple says that the name on the share and the one on an entry are both of
            // a person's user record, not that they are spelled alike. If they aren't,
            // too many shifts go, and every phone rings; the other way round, each feed
            // would wait half an hour for a phone that no longer has the log.
            let wasCleared = try isOneLess && clear { phone in
                guard let phone else { return true }
                return isOnThisAccount(phone) != true && !(account(phone).map(on.contains) ?? false)
            }
            if known[id].map(Set.init) != Set(on) || on.count != before.count { known[id] = on }
            return wasCleared
        }
        // An invite taken a minute ago can still read as open here.
        guard wasShared || others == .nobody else { return false }
        func isGone(_ phone: String?) -> Bool {
            guard let phone, let isOurs = isOnThisAccount(phone) else { return wasShared }
            return !isOurs && (wasShared || gone[id]?.contains(phone) != true)
        }
        shared.removeAll { $0 == id }
        known[id] = nil
        return try clear(isGone)

        func clear(_ isGone: (String?) -> Bool) throws -> Bool {
            let left = blocks.filter { Shifts.isMine($0) || !isGone($0.deviceID) }
            let dropsTap = takenOver && isGone(baby.onDutyDeviceID)
            guard left != blocks || dropsTap else { return false }
            gone[id] = Array(Set((gone[id] ?? []) + blocks.filter { !left.contains($0) }.compactMap(\.deviceID) + (dropsTap ? [baby.onDutyDeviceID].compactMap { $0 } : [])))
            cleared[id] = now.timeIntervalSince1970
            if dropsTap { (baby.onDutyDeviceID, baby.onDutyName, baby.onDutySince) = (nil, nil, nil) }
            if left != blocks { baby.shiftsJSON = String(data: try JSONEncoder().encode(left), encoding: .utf8) }
            try Logbook.commit(context)
            return true
        }
    }

    /// Whether two phones log with one Apple Account, by who iCloud says made
    /// their entries. It names this account's own by a stand-in, `thisAccount`, so
    /// another name is another account's only next to one of those.
    static func isOneAccount(_ ours: String?, _ theirs: String?, thisAccount: String) -> Bool? {
        guard let theirs else { return nil }
        if theirs == thisAccount || theirs == ours { return true }
        return ours == thisAccount ? false : nil
    }

    /// The phones that had her log until sharing ended.
    static func phones(without baby: Baby) -> [String] { baby.id.flatMap { gone[$0.uuidString] } ?? [] }

    /// When that last took shifts away here, until there is a new plan.
    static func clearedAt(_ baby: Baby) -> Date? { baby.id.flatMap { cleared[$0.uuidString] }.map(Date.init(timeIntervalSince1970:)) }

    /// Said on the Shifts screen.
    static func notice(_ cleared: Date) -> String {
        "Sharing ended for a phone, and its shifts and “I'm on” were cleared on \(cleared.formatted(date: .abbreviated, time: .omitted)). It can't ring any more. When nobody is on, every phone with the log rings."
    }

    static func planned(_ baby: Baby) {
        guard let id = baby.id?.uuidString, cleared[id] != nil else { return }
        cleared[id] = nil
    }

    /// Her log was removed here.
    static func forget(_ baby: UUID) {
        let id = baby.uuidString
        shared.removeAll { $0 == id }
        (gone[id], cleared[id], known[id]) = (nil, nil, nil)
    }

    // MARK: Remembered on this phone

    private static var shared: [String] {
        get { Prefs.defaults.stringArray(forKey: sharedKey) ?? [] }
        set { Prefs.defaults.set(newValue, forKey: sharedKey) }
    }
    private static var gone: [String: [String]] {
        get { Prefs.defaults.dictionary(forKey: goneKey) as? [String: [String]] ?? [:] }
        set { Prefs.defaults.set(newValue, forKey: goneKey) }
    }
    private static var known: [String: [String]] {
        get { Prefs.defaults.dictionary(forKey: peopleKey) as? [String: [String]] ?? [:] }
        set { Prefs.defaults.set(newValue, forKey: peopleKey) }
    }
    private static var cleared: [String: Double] {
        get { Prefs.defaults.dictionary(forKey: clearedKey) as? [String: Double] ?? [:] }
        set { Prefs.defaults.set(newValue, forKey: clearedKey) }
    }
}
