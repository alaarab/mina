import Foundation

/// An invite opened on this phone, until its log is here. iCloud takes up to a
/// minute, longer without a connection, and says nothing in the meantime: the
/// first screen offered to start a new log, which is how one baby gets two.
enum Invite {
    static let openedKey = "onboarding.inviteOpenedAt"

    static func opened(at now: Date = .now, in defaults: UserDefaults = Prefs.defaults) {
        defaults.set(now.timeIntervalSince1970, forKey: openedKey)
    }

    /// iOS hands an invite over once, so it has to be opened again.
    static func failed(in defaults: UserDefaults = Prefs.defaults) {
        defaults.removeObject(forKey: openedKey)
    }

    static func isOnItsWay(openedAt: Double, now: Date = .now) -> Bool {
        openedAt > 0 && now.timeIntervalSince1970 - openedAt < 86_400
    }
}
