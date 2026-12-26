import Foundation

/// What the Mina on the phone can do with a tap, going by the status it sent.
/// The watch app is updated on its own and can be days ahead of the phone.
///
/// The watch app compiles this file as well; its tests run here.
struct WatchPhone: Identifiable {
    let babyID: String?
    var id: String? { babyID }

    /// 1.1.1 is the only version whose status doesn't name the bottle.
    let is111: Bool

    /// When the phone said so. The watch keeps the last it heard, for days if need be.
    private let said: Date?
    private let isInOunces: Bool?
    private let usualML: Double?

    init(status: [String: Any]) {
        babyID = status["babyID"] as? String
        is111 = status["babyID"] != nil && status["bottleTitle"] == nil
        said = (status["asOf"] as? Double).map(Date.init(timeIntervalSince1970:))
        isInOunces = (status["unit"] as? String).map { $0 == "ounces" }
        usualML = status["lastBottleML"] as? Double
    }

    // MARK: Bottles

    struct Amount: Hashable {
        let title: String
        let milliliters: Double
    }

    private static let ounce = 29.5735

    /// "4.25 oz", the words of the phone's `VolumeUnit.format`.
    func title(ml: Double) -> String? {
        guard let isInOunces else { return nil }
        guard isInOunces else { return "\(Int(ml.rounded())) ml" }
        let quarters = Int((ml / Self.ounce * 4).rounded())
        return "\(quarters / 4)\(["", ".25", ".5", ".75"][quarters % 4]) oz"
    }

    /// What one tap on the bottle logs.
    var usual: Amount? {
        guard let usualML, usualML > 0, let title = title(ml: usualML) else { return nil }
        return Amount(title: title, milliliters: usualML)
    }

    /// Every amount to pick from, up to the most the phone takes. None for 1.1.1, which
    /// logs its usual one whatever the tap says.
    var amounts: [Amount] {
        guard !is111, let usual, let isInOunces else { return [] }
        let steps = isInOunces ? stride(from: 0.5, through: 20, by: 0.5).map { $0 * Self.ounce } : Array(stride(from: 5, through: 600, by: 5))
        let others = steps.compactMap { ml in title(ml: ml).map { Amount(title: $0, milliliters: ml) } }.filter { $0.title != usual.title }
        return (others + [usual]).sorted { $0.milliliters < $1.milliliters }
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

    /// Keep the baby and amount on the button. Only the very first tap may
    /// have to wait for the phone to say whose log it is.
    func tap(_ action: String, milliliters: Double? = nil, at date: Date, connected: WatchPhone) -> [String: Any]? {
        let shown = babyID == nil ? connected : self
        guard let id = shown.babyID, UUID(uuidString: id) != nil else { return nil }
        var tap: [String: Any] = ["action": connected.action(action), "babyID": id, "id": UUID().uuidString, "at": date.timeIntervalSince1970]
        if action == "bottle", let ml = milliliters ?? shown.usualML { tap["ml"] = ml }
        return tap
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
