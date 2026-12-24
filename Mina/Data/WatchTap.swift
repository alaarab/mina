import Foundation

/// One tap on the watch, as the phone receives it: at once when the phone is in
/// reach, or minutes later from the watch's queue.
struct WatchTap: Equatable {
    let action: String
    let babyID: UUID
    /// The same for every delivery of one tap, so a tap whose reply got lost is
    /// logged once. Nil from the 1.1.1 watch app.
    let id: UUID?
    /// When the button was tapped, never in the future.
    let at: Date
    /// The bottle amount the button showed.
    let milliliters: Double?

    init?(_ message: [String: Any], now: Date = .now) {
        guard let action = message["action"] as? String,
              let babyID = (message["babyID"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
        self.action = action
        self.babyID = babyID
        id = (message["id"] as? String).flatMap(UUID.init(uuidString:))
        at = min(now, (message["at"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? now)
        milliliters = (message["ml"] as? Double).flatMap { $0 > 0 ? $0 : nil }
    }

    /// Whether a logged nap is the one an "asleep" tap meant. A queued tap can
    /// land after the partner logged the same nap a few minutes later, and even
    /// after it ended; it must not start a second one.
    static func isSameNap(tappedAt: Date, napStart: Date, napEnd: Date?) -> Bool {
        guard let napEnd else { return true }
        return napEnd > tappedAt && napStart <= tappedAt.addingTimeInterval(15 * 60)
    }

    // MARK: Taps already logged

    private static let handledLimit = 50

    static func remembering(_ id: UUID, in handled: [String]) -> [String] {
        Array((handled + [id.uuidString]).suffix(handledLimit))
    }
}
