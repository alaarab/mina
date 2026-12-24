import CoreData
import Foundation

/// An invite opened on this phone, until its log is here. iCloud takes up to a
/// minute, longer without a connection, and says nothing in the meantime: the
/// first screen offered to start a new log, which is how one baby gets two.
enum Invite {
    static let openedKey = "onboarding.inviteOpenedAt"

    /// "I'm joining my partner" was tapped: the first screen shows how, not a form.
    static let waitingKey = "onboarding.waitingForInvite"

    /// The logs that were shared with this phone when it was opened.
    static let sharedBeforeKey = "onboarding.inviteSharedBefore"

    static func opened(sharedBefore: [UUID] = [], at now: Date = .now, in defaults: UserDefaults = Prefs.defaults) {
        defaults.set(sharedBefore.map(\.uuidString), forKey: sharedBeforeKey)
        defaults.set(now.timeIntervalSince1970, forKey: openedKey)
    }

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
        Prefs.selectedBabyID = id
    }

    static func isOnItsWay(openedAt: Double, now: Date = .now) -> Bool {
        openedAt > 0 && now.timeIntervalSince1970 - openedAt < 86_400
    }
}
