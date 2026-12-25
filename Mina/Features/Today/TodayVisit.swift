import Combine

/// From opening Mina to leaving it. A parent who joined a log at 3 AM got the
/// question about notifications and the one about their name on top of each
/// other. Now what has asked keeps the others waiting until the next visit.
@MainActor
final class TodayVisit: ObservableObject {
    static let shared = TodayVisit()

    /// Whether a card on Today may ask something. Not before it is clear that
    /// the question about notifications won't come up over it.
    @Published private(set) var hasRoom = false
    /// Whether Today may say that there is a feed alarm.
    @Published private(set) var offersAlarm = false
    private var hasAsked = false
    private var hasBegun = false

    func began(hasFeeds: @autoclosure () -> Bool) {
        guard !hasBegun else { return }
        hasBegun = true
        offersAlarm = FeedAlarmOffer.comesUp(hasFeeds: hasFeeds())
    }

    func asksAboutNotifications() {
        hasAsked = true
        hasRoom = false
    }

    /// Nothing to ask, or something else covers the screen.
    func asksNothing(putOff: Bool = false) {
        if putOff { hasAsked = false }
        if !hasAsked { hasRoom = true }
    }

    /// A card that shows goes on showing: a name half typed is in it.
    func ended() { (hasAsked, hasBegun) = (false, false) }
}
