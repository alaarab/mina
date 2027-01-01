import CoreData
import Foundation

/// Taps from the watch's queue that couldn't be saved yet. watchOS hands each
/// one over once, so this phone then has the only copy. Safe on any thread: a
/// tap is stored before the delegate call that brought it returns, because iOS
/// may suspend Mina right after.
final class KeptTaps: @unchecked Sendable {
    private static let key = "watch.keptTaps"
    private let lock = NSLock()
    private var inMemory: [[String: Any]] = []

    var isEmpty: Bool {
        lock.lock(); defer { lock.unlock() }
        return inMemory.isEmpty && Prefs.defaults.object(forKey: Self.key) == nil
    }

    /// Adds a tap, if there is one, and returns those still to log.
    ///
    /// Before the first unlock after a restart nothing can be written, so what
    /// is stored and what is in memory can each hold a tap the other lacks.
    @discardableResult
    func update(adding message: [String: Any]? = nil, handled: [String]) -> [[String: Any]] {
        lock.lock(); defer { lock.unlock() }
        let stored = Prefs.defaults.array(forKey: Self.key) as? [[String: Any]] ?? []
        let waiting = WatchTap.waiting(stored + inMemory + [message].compactMap { $0 }, handled: handled)
        inMemory = waiting
        // Every write wakes the observer that retries; writing the same taps
        // back would have it retry without end.
        if !NSArray(array: stored).isEqual(to: waiting) { Prefs.defaults.set(waiting.isEmpty ? nil : waiting, forKey: Self.key) }
        return waiting
    }
}

extension Logbook {
    /// What the phone tells the watch. The watch keeps what it was last told, so
    /// without a baby this has to say so: saying nothing left the name and the
    /// last feed of a log that was deleted, or is no longer shared, on the wrist.
    ///
    /// `kept` are the taps this phone has but couldn't save. In a log it may only
    /// view that won't change by itself, and the watch had said "Saved".
    func watchStatus(for baby: Baby?, in context: NSManagedObjectContext, now: Date = .now, viewOnly: Bool? = nil, kept: [[String: Any]] = []) -> [String: Any] {
        guard let baby else {
            return ["babyID": "", "babyName": "Mina", "lastFeedTitle": "Open Mina on iPhone", "bottleTitle": ""]
        }
        let last = lastFeed(for: baby, now: now, in: context), bottle = bottleML(for: baby, now: now, in: context)
        var status: [String: Any] = [
            "babyID": baby.id?.uuidString ?? "",
            "babyName": baby.displayName,
            "lastFeedTitle": last?.surfaceTitle(unit: Prefs.unit, now: now, timed: false) ?? "No feeds yet",
            "lastBottleML": bottle,
            "bottleTitle": Prefs.unit.format(ml: bottle),
            "unit": Prefs.unit.rawValue,
            // To the minute, or every setting that is written would send another.
            "asOf": (now.timeIntervalSince1970 / 60).rounded(.down) * 60,
        ]
        if let date = last?.startedAt { status["lastFeed"] = date.timeIntervalSince1970 }
        if let date = currentSleep(for: baby, at: now, in: context)?.startedAt { status["sleepingSince"] = date.timeIntervalSince1970 }
        // The watch shows a queued tap as logged, and the log may know better: her
        // partner had already ended that nap. iOS doesn't send a status that is
        // the same as the last one, so every tap taken makes it a new one.
        if let tap = WatchTap.handled.last { status["lastTap"] = tap }
        let readOnly = viewOnly ?? persistence.isViewOnly(baby)
        if readOnly { status["viewOnly"] = true }
        let babies: [Baby] = kept.isEmpty ? [] : (try? context.fetch(Baby.request())) ?? []
        if kept.contains(where: { message in
            guard let tap = WatchTap(message, now: now), readOnly || now.timeIntervalSince(tap.at) >= 7 * 86_400 else { return false }
            return self.baby(tap.babyID, among: babies) == baby
        }) { status["notSaved"] = true }
        return status
    }
}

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

    /// The taps still to log, in the order they were made: each once, and none
    /// that is already in the log.
    static func waiting(_ messages: [[String: Any]], handled: [String], now: Date = .now) -> [[String: Any]] {
        var seen = Set(handled)
        return messages
            .compactMap { message -> (tap: WatchTap, message: [String: Any])? in
                guard let tap = WatchTap(message, now: now), let id = tap.id,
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

    static let handledKey = "watch.handledTaps"
    static var handled: [String] { Prefs.defaults.stringArray(forKey: handledKey) ?? [] }
    private static let handledLimit = 50

    static func remembering(_ id: UUID, in handled: [String]) -> [String] {
        Array((handled + [id.uuidString]).suffix(handledLimit))
    }
}
