import Foundation

/// What the Mina on the phone can do with a tap, going by the status it sent.
/// The watch app is updated on its own and can be days ahead of the phone.
///
/// The watch app compiles this file as well; its tests run here.
struct WatchPhone {
    /// 1.1.1 is the only version whose status doesn't name the bottle.
    let is111: Bool

    /// When the phone said so. The watch keeps the last it heard, for days if need be.
    private let said: Date?

    init(status: [String: Any]) {
        is111 = status["babyID"] != nil && status["bottleTitle"] == nil
        said = (status["asOf"] as? Double).map(Date.init(timeIntervalSince1970:))
    }

    /// The watch asks for news when it's opened, so what is still this old then
    /// is from a phone that is out of reach, or can't read its log yet.
    private static let current: TimeInterval = 15 * 60

    /// "As of yesterday, 2:15 PM", once her partner may have fed her since.
    /// Nil while it's current, and from a phone that doesn't say.
    func asOf(at now: Date, calendar: Calendar = .current) -> String? {
        guard let said, now.timeIntervalSince(said) > Self.current else { return nil }
        let time = said.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(said, inSameDayAs: now) { return "As of \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(said, inSameDayAs: yesterday) { return "As of yesterday, \(time)" }
        let day: Date.FormatStyle = now.timeIntervalSince(said) < 6 * 86_400 ? .dateTime.weekday(.wide) : .dateTime.month(.abbreviated).day()
        return "As of \(said.formatted(day)), \(time)"
    }

    /// 1.1.1 has one sleep button, which flips what it has saved. It answers
    /// "Unknown action" to being told which way, and saves nothing.
    func action(_ action: String) -> String {
        is111 && ["asleep", "awake"].contains(action) ? "sleep" : action
    }

    /// 1.1.1 throws away what the watch queues for it.
    var takesQueuedTaps: Bool { !is111 }

    /// A queued tap that watchOS couldn't hand over, to queue once more: the same tap,
    /// so that the phone logs it once even if it did get there. Nil after five times.
    static func again(_ tap: [String: Any]) -> [String: Any]? {
        let tries = tap["tries"] as? Int ?? 1
        return tries < 5 ? tap.merging(["tries": tries + 1]) { $1 } : nil
    }
}
