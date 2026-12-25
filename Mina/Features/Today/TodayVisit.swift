import Combine
import SwiftUI

/// From opening Mina to leaving it, and the one question it may bring. A parent
/// who joined a log at 3 AM got the question about notifications and the one
/// about their name on top of each other, and after an answer the next one came.
@MainActor
final class TodayVisit: ObservableObject {
    static let shared = TodayVisit()

    /// What Mina asks by itself and that can wait. A warning about tonight, "Did
    /// she eat?" and "One dose or two?" are not among them. With what it is
    /// about, so that the next one of a kind counts as another question.
    enum Question: Equatable {
        /// Two logs of one child, so each parent misses half of it.
        case merge
        /// A sleep so long that the day's total is probably wrong.
        case longSleep(String?)
        case loggedTwice(String)
        case name
        case alarm
        case lockScreenTimer(EntryKind)
    }

    /// Whether anything may ask. Not before it is clear that the question about
    /// notifications won't come up over it.
    @Published private(set) var hasRoom = false
    /// Whether Today may say that there is a feed alarm.
    @Published private(set) var offersAlarm = false
    /// Merging is asked over any screen, once its turn comes. Today waits for it.
    @Published var hasLogsToMerge = false
    /// This visit's question, also once it is answered.
    private var asked: Question?
    private var hasAsked = false
    private var hasBegun = false
    private(set) var isCalm = false
    private let defaults: UserDefaults

    init(defaults: UserDefaults = Prefs.defaults) { self.defaults = defaults }

    /// `calm` for a visit that asks nothing, see `isCalm(at:)`.
    func began(hasFeeds: @autoclosure () -> Bool, calm: @autoclosure () -> Bool = false) {
        guard !hasBegun else { return }
        hasBegun = true
        objectWillChange.send()
        asked = nil
        isCalm = calm()
        if isCalm { hasRoom = false }
        offersAlarm = FeedAlarmOffer.comesUp(hasFeeds: hasFeeds())
    }

    func asksAboutNotifications() {
        hasAsked = true
        hasRoom = false
    }

    /// Nothing to ask, or something else covers the screen.
    func asksNothing(putOff: Bool = false) {
        if putOff { hasAsked = false }
        if !hasAsked, !isCalm { hasRoom = true }
    }

    /// The one of these that Today asks now, the most pressing first. Once a visit
    /// has had its question there is no other, whatever the answer was. `begun` is one
    /// that has something typed in it already, and comes before the rest. The name, whose
    /// card can go unseen below the log buttons, comes after them once it had its visits.
    func question(among due: [Question], begun: Question? = nil) -> Question? {
        guard hasRoom else { return nil }
        // Not published: it is settled while Today is drawn, from what it draws.
        if asked == nil, !hasLogsToMerge { asked = due.first { $0 == begun } ?? due.first { $0 != .name || defaults.integer(forKey: Self.nameKey) < Self.nameVisits } ?? due.first }
        return asked.flatMap { due.contains($0) ? $0 : nil }
    }

    /// Whether the question about two logs may come up now.
    func asksToMerge() -> Bool {
        guard hasBegun, hasRoom, asked == nil || asked == .merge else { return false }
        asked = .merge
        return true
    }

    /// A card that shows goes on showing: a name half typed is in it.
    func ended() {
        if hasBegun, asked == .name { defaults.set(defaults.integer(forKey: Self.nameKey) + 1, forKey: Self.nameKey) }
        (hasAsked, hasBegun) = (false, false)
    }

    private static let nameKey = "todayVisit.name"
    private static let nameVisits = 3
}

// MARK: Visits that ask nothing

extension TodayVisit {
    static let versionKey = "todayVisit.version"

    /// At night whatever Mina wants to know can wait for the morning. And right
    /// after an update a parent wants to log as ever, not to meet everything the
    /// new version would like to know.
    static func isCalm(at now: Date = .now, version: String = Changelog.current, in defaults: UserDefaults = Prefs.defaults, calendar: Calendar = .current) -> Bool {
        // The setup marks its own version as seen: a new install isn't an update.
        let isUpdate = defaults.string(forKey: versionKey) ?? defaults.string(forKey: Changelog.seenKey) != version
        defaults.set(version, forKey: versionKey)
        return isUpdate || NightMode.isActive(at: now, calendar: calendar, enabled: true)
    }
}

extension EnvironmentValues {
    /// What Today asks in this visit, for the card that asks it.
    var todaysQuestion: TodayVisit.Question? {
        get { self[TodaysQuestionKey.self] }
        set { self[TodaysQuestionKey.self] = newValue }
    }
}

private struct TodaysQuestionKey: EnvironmentKey {
    static let defaultValue: TodayVisit.Question? = nil
}
