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
        guard napStart <= tappedAt.addingTimeInterval(15 * 60) else { return false }
        return napEnd.map { $0 > tappedAt } ?? true
    }

    // MARK: Taps that couldn't be saved yet

    /// A tap that still can't be saved after this long never will be: its baby
    /// is no longer on this phone.
    static let keptFor: TimeInterval = 7 * 86_400

    /// The taps still to log, in the order they were made: each once, and none
    /// that is already in the log.
    static func waiting(_ messages: [[String: Any]], handled: [String], now: Date = .now) -> [[String: Any]] {
        var seen = Set(handled)
        return messages
            .compactMap { message -> (tap: WatchTap, message: [String: Any])? in
                guard let tap = WatchTap(message, now: now), let id = tap.id, now.timeIntervalSince(tap.at) < keptFor,
                      seen.insert(id.uuidString).inserted else { return nil }
                return (tap, message)
            }
            .sorted { $0.tap.at < $1.tap.at }
            .map(\.message)
    }

    // MARK: Taps out of order

    /// By baby, the last "awake" that found no nap to end.
    private static let wakesKey = "watch.awakeWithoutNap"

    static func rememberWake(at date: Date, for babyID: UUID) {
        let wakes = Prefs.defaults.dictionary(forKey: wakesKey) ?? [:]
        Prefs.defaults.set(wakes.merging([babyID.uuidString: date.timeIntervalSince1970]) { $1 }, forKey: wakesKey)
    }

    /// When she woke from a nap whose "asleep" is only arriving now.
    static func wake(after date: Date, for babyID: UUID) -> Date? {
        guard let stamp = Prefs.defaults.dictionary(forKey: wakesKey)?[babyID.uuidString] as? Double else { return nil }
        let woke = Date(timeIntervalSince1970: stamp)
        return woke > date && woke.timeIntervalSince(date) < Logbook.forgottenAfter ? woke : nil
    }

    // MARK: Taps already logged

    private static let handledLimit = 50

    static func remembering(_ id: UUID, in handled: [String]) -> [String] {
        Array((handled + [id.uuidString]).suffix(handledLimit))
    }
}
