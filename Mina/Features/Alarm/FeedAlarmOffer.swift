import CoreData
import SwiftUI

/// Said once on Today to a parent with one phone and no shifts: there is a feed
/// alarm. It is off until somebody finds it in Settings.
enum FeedAlarmOffer {
    static let readyKey = "feedAlarmOffer.ready"   // there was something to ring for in an earlier visit
    static let answeredKey = "feedAlarmOffer.answered"
    /// Before that a parent is still finding out what logging is.
    static let feedsFirst = 3

    /// Whether this visit may bring it up. The one it could first be in doesn't:
    /// that can be the evening Mina was installed, or put back on a new phone.
    static func comesUp(hasFeeds: Bool) -> Bool {
        guard !Prefs.defaults.bool(forKey: readyKey) else { return true }
        if hasFeeds { Prefs.defaults.set(true, forKey: readyKey) }
        return false
    }

    static func hasFeeds(in context: NSManagedObjectContext) -> Bool {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "kindRaw IN %@", [EntryKind.bottle.rawValue, EntryKind.nursing.rawValue])
        request.fetchLimit = feedsFirst
        return ((try? context.fetch(request)) ?? []).count >= feedsFirst
    }

    /// `alarm` is the switch, nil until it is first touched. Whoever has the
    /// reminder has seen both.
    static func isOpen(alarm: Bool?, remindersOn: Bool, answered: Bool, isSupported: Bool = FeedAlarm.isSupported) -> Bool {
        isSupported && alarm == nil && !remindersOn && !answered
    }

    /// Whether the row below is on Today, unless who is on stands there instead.
    @MainActor
    static func isUp(isForHer: Bool, visit: TodayVisit? = nil) -> Bool {
        let visit = visit ?? .shared
        return isForHer && visit.hasRoom && visit.offersAlarm && isOpen(
            alarm: Prefs.defaults.object(forKey: FeedAlarm.onKey) as? Bool,
            remindersOn: Prefs.defaults.bool(forKey: Reminders.feedKey),
            answered: Prefs.defaults.bool(forKey: answeredKey))
    }

    static var detail: String {
        "It rings \(Format.duration(Double(FeedAlarm.gapMinutes) * 60)) after the last feed, through silent mode."
    }
}

struct FeedAlarmOfferRow: View {
    /// It would ring for the child on screen, not only for the other one here.
    let isForHer: Bool
    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var alarm: Bool?
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var remindersOn = false
    @AppStorage(FeedAlarmOffer.answeredKey, store: Prefs.defaults) private var answered = false
    @Environment(\.todaysQuestion) private var question

    var body: some View {
        if question == .alarm, isForHer, FeedAlarmOffer.isOpen(alarm: alarm, remindersOn: remindersOn, answered: answered) {
            Divider()
            StatusRow(symbol: "alarm", color: MinaTheme.accent) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mina can wake you for the next feed").font(.mina(.headline))
                        Text(FeedAlarmOffer.detail).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    HStack(spacing: 10) {
                        Button("Turn on") { alarm = true; answered = true; FeedAlerts.refresh(settingsChanged: true) }
                            .accessibilityLabel("Turn on the feed alarm")
                        Button("Not now") { answered = true }.tint(MinaTheme.textSecondary)
                            .accessibilityHint("The switch stays in Settings, under Notifications")
                    }
                    .buttonStyle(.bordered).font(.mina(.subheadline, weight: .semibold))
                }
            }
        }
    }
}
