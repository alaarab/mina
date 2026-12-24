import CoreData
import Foundation

/// After sharing ends. The other parent's shifts and "I'm on" are still in the
/// log then, for a phone that no longer has it: this one gave that phone its
/// half hour to ring, every night, and Today said "Kiley is on".
///
/// A log that isn't shared can still be on two parents' phones, when both use
/// one Apple Account. So shifts go only if somebody was on the share and is not
/// any more, or if what a phone logged shows that it is another account's.
/// Where that leaves a doubt they go: with nobody on, every phone rings.
enum SharingEnded {
    /// Who is on the share, besides this parent.
    enum Others { case accepted, invited, nobody }

    private static let sharedKey = "sharing.withOthers"     // [baby id]
    private static let goneKey = "sharing.gonePhones"       // [baby id: [device id]]
    private static let clearedKey = "shifts.clearedAt"      // [baby id: seconds]
    static let keys = [sharedKey, goneKey, clearedKey]

    /// `others` is nil when the share can't be read, and so is `isOnThisAccount`
    /// for a phone that nothing is known of. Returns whether shifts were cleared.
    @discardableResult
    static func check(_ baby: Baby, in context: NSManagedObjectContext, others: () -> Others?, isOnThisAccount: (String) -> Bool?,
                      now: Date = .now) throws -> Bool {
        let blocks = Shifts.blocks(for: baby)
        let takenOver = baby.onDutyDeviceID != nil && !Shifts.tookOver(baby)
        // Reading the share costs a search, and most logs have no shifts.
        guard let id = baby.id?.uuidString, takenOver || !blocks.allSatisfy(Shifts.isMine), let others = others() else { return false }
        let wasShared = shared.contains(id)
        if others == .accepted {
            if !wasShared { shared.append(id) }
            if gone[id] != nil { gone[id] = nil }
            return false
        }
        // An invite taken a minute ago can still read as open here.
        guard wasShared || others == .nobody else { return false }
        func isGone(_ phone: String?) -> Bool {
            guard let phone, let isOurs = isOnThisAccount(phone) else { return wasShared }
            return !isOurs && (wasShared || gone[id]?.contains(phone) != true)
        }
        let left = blocks.filter { Shifts.isMine($0) || !isGone($0.deviceID) }
        let dropsTap = takenOver && isGone(baby.onDutyDeviceID)
        shared.removeAll { $0 == id }
        guard left != blocks || dropsTap else { return false }
        gone[id] = Array(Set((gone[id] ?? []) + blocks.filter { !left.contains($0) }.compactMap(\.deviceID) + (dropsTap ? [baby.onDutyDeviceID].compactMap { $0 } : [])))
        cleared[id] = now.timeIntervalSince1970
        if dropsTap { (baby.onDutyDeviceID, baby.onDutyName, baby.onDutySince) = (nil, nil, nil) }
        if left != blocks { baby.shiftsJSON = String(data: try JSONEncoder().encode(left), encoding: .utf8) }
        try Logbook.commit(context)
        return true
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
        "Sharing ended, and the shifts and “I'm on” of a phone without this log were cleared on \(cleared.formatted(date: .abbreviated, time: .omitted)). That phone can't ring any more. When nobody is on, every phone with the log rings."
    }

    static func planned(_ baby: Baby) {
        guard let id = baby.id?.uuidString, cleared[id] != nil else { return }
        cleared[id] = nil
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
    private static var cleared: [String: Double] {
        get { Prefs.defaults.dictionary(forKey: clearedKey) as? [String: Double] ?? [:] }
        set { Prefs.defaults.set(newValue, forKey: clearedKey) }
    }
}
