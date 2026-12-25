import CoreData
import Foundation

/// An invite opened on this phone, until its log is here. iCloud takes up to a
/// minute, longer without a connection, and says nothing in the meantime: the
/// first screen offered to start a new log, which is how one baby gets two.
enum Invite {
    static let openedKey = "onboarding.inviteOpenedAt"

    /// "I'm joining a log" was tapped: the first screen shows how, not a form.
    static let waitingKey = "onboarding.waitingForInvite"

    /// When a log last came with an invite.
    static let joinedKey = "onboarding.joinedAt"

    /// Whether this is the phone of somebody who has just come in, or can only look. Mina
    /// says then where to find whom to call, and nothing of an alarm that is off here.
    static func isNewHere(isShared: Bool, isViewOnly: Bool, joinedAt: Double, now: Date = .now) -> Bool {
        isShared && (isViewOnly || (0..<86_400).contains(now.timeIntervalSince1970 - joinedAt))
    }

    /// The logs that were shared with this phone when it was opened.
    static let sharedBeforeKey = "onboarding.inviteSharedBefore"

    static func opened(sharedBefore: [UUID] = [], at now: Date = .now, in defaults: UserDefaults = Prefs.defaults) {
        defaults.set(sharedBefore.map(\.uuidString), forKey: sharedBeforeKey)
        defaults.set(now.timeIntervalSince1970, forKey: openedKey)
    }

    /// The parent who sent it tapped it to see, or both phones use one Apple
    /// Account. iCloud turns that down with words nobody at home could use.
    static let ownWords = "This invite came from the Apple Account this phone uses, so there is nothing to join: the log is already here, or comes by itself from iCloud in a few minutes.\n\nIt's for somebody else's phone, signed in to their own Apple Account."

    /// Whoever comes in may be the other parent, a grandparent or a sitter for one evening,
    /// and nothing on their phone says which. So nothing here calls anyone a partner.
    static let question = "Is her log in Mina already?"
    static let join = "I'm joining a log"
    static let steps = ["1. Ask the parent who has the log for an invite. It is sent from Mina, in Settings, under Sharing.",
                        "2. On this phone, open the invite in Messages.",
                        "3. Keep Mina open. The log appears here by itself, usually within a minute."]

    /// iOS hands an invite over once, so it has to be opened again.
    static func failed(in defaults: UserDefaults = Prefs.defaults) {
        defaults.removeObject(forKey: openedKey)
    }

    /// Called as logs come and go. The one the invite was for is what this
    /// parent is waiting to see, even if another baby was picked here once.
    static func arrived(_ babies: [Baby], isShared: (Baby) -> Bool, now: Date = .now) {
        let defaults = Prefs.defaults
        // The wait is over. Left on, the first screen would go on waiting, and hide
        // the backup and the form, on the day the last log is gone from this phone.
        if !babies.isEmpty { defaults.removeObject(forKey: waitingKey) }
        guard isOnItsWay(openedAt: defaults.double(forKey: openedKey), now: now) else { return }
        let before = defaults.stringArray(forKey: sharedBeforeKey) ?? []
        guard let id = babies.first(where: { isShared($0) && !before.contains($0.id?.uuidString ?? "") })?.id else { return }
        defaults.removeObject(forKey: openedKey)
        defaults.set(now.timeIntervalSince1970, forKey: joinedKey)
        Prefs.selectedBabyID = id
    }

    static func isOnItsWay(openedAt: Double, now: Date = .now) -> Bool {
        openedAt > 0 && now.timeIntervalSince1970 - openedAt < 86_400
    }
}

/// The logs a partner shares with this phone. When one goes, its alarm and
/// reminders go with it, and the parent who counted on them has to know.
enum SharedLogs {
    static let key = "sharing.logsHere"   // [baby id: name]

    /// Called as logs come and go. What to say when one that was shared is gone,
    /// unless her log is here still: then the two were merged.
    static func look(_ babies: [Baby], isShared: (Baby) -> Bool) -> String? {
        let before = known
        let now = Dictionary(babies.filter(isShared).compactMap { baby in baby.id.map { ($0.uuidString, baby.displayName) } }) { first, _ in first }
        if now != before { known = now }
        let here = Set(babies.map { $0.displayName.lowercased() })
        let gone = before.filter { now[$0.key] == nil && !here.contains($0.value.lowercased()) }.map(\.value).sorted()
        guard !gone.isEmpty else { return nil }
        return "\(gone.map { "\($0)'s" }.joined(separator: " and ")) log isn't on this phone any more, because sharing was stopped or this phone signed out of iCloud. There is no feed alarm and no reminder for it here now.\n\nIf the parent who shared it stopped that, the log is still on their phone, and a new invite brings it back."
    }

    /// This parent is leaving the log by hand, and needn't be told.
    static func leave(_ id: UUID) { known[id.uuidString] = nil }

    private static var known: [String: String] {
        get { Prefs.defaults.dictionary(forKey: key) as? [String: String] ?? [:] }
        set { Prefs.defaults.set(newValue, forKey: key) }
    }
}
