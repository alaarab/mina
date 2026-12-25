import CloudKit
import CoreData
import SwiftUI
import UserNotifications

/// When iOS's question about notifications comes up. It can be asked only once,
/// and right after Start nobody could know what it was for. So it waits until
/// something on this phone needs the answer. The feed alarm isn't here: iOS asks
/// about alarms on its own.
enum NotificationAsk {
    enum Reason: Equatable {
        /// A reminder is on, which nobody has without turning it on.
        case reminder
        /// Someone else logs too. Partner alerts are on unless turned off.
        case partner
        /// The Sunday digest, also on unless turned off, has something to say.
        case digest
    }

    /// Nil while there is nothing to ask for. In a calm visit only a reminder
    /// can't wait, see `TodayVisit.isCalm(at:)`.
    static func reason(hasPartner: Bool, hasWeek: @autoclosure () -> Bool, isCalm: Bool = false, now: Date = .now, calendar: Calendar = .current) -> Reason? {
        if Reminders.feedRemindersOn || CareSchedule.remindersOn { return .reminder }
        if isCalm { return nil }
        if hasPartner, Prefs.partnerAlerts { return .partner }
        // Not at the 3 AM feed. The digest can wait for the morning.
        let isNight = NightMode.isActive(at: now, calendar: calendar, enabled: true)
        return WeeklyDigest.isOn && !isNight && hasWeek() ? .digest : nil
    }

    /// Fewer full days than this don't make a digest worth being asked about.
    static let daysWorthSummingUp = 3

    /// Whether Sunday's digest would already have daily numbers in it.
    static func hasWeek(in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now, calendar: Calendar = .current) -> Bool {
        let sunday = WeeklyDigest.nextFireDate(after: now, calendar: calendar)
        return WeeklyDigest.weeks(until: sunday, in: context, logbook: logbook, now: now, calendar: calendar)
            .contains { $0.this.nights >= daysWorthSummingUp }
    }
}

extension NotificationAsk.Reason {
    var title: String { self == .partner ? "Know when \(Prefs.manyPhones.isEmpty ? "your partner logs" : "others log")" : "The week, on Sunday evening" }

    var message: String {
        let what = self == .partner
            ? "Mina can tell this phone what was just logged on \(Prefs.manyPhones.isEmpty ? "the other one" : "another one"), so nobody has to ask when she last ate."
            : "On Sundays at \(Format.time(WeeklyDigest.nextFireDate())), Mina can sum up the week's feeds, diapers and sleep next to the week before."
        return what + " You'll be asked to allow notifications next."
    }
}

// MARK: Asking

/// Asks when the time has come: as Mina opens, after an invite, and at once when
/// something that notifies is turned on in Settings. Whether it was ever
/// answered is only for iOS to say, so a question that didn't get through comes
/// back the next time.
@MainActor
struct NotificationAsking: ViewModifier {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var sharing = ShareManager.shared
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var feedReminders = false
    @AppStorage(CareSchedule.remindersKey, store: Prefs.defaults) private var visitReminders = false
    @AppStorage(Prefs.partnerAlertsKey, store: Prefs.defaults) private var partnerAlerts = true
    @AppStorage(WeeklyDigest.onKey, store: Prefs.defaults) private var digest = true
    @State private var reason = NotificationAsk.Reason.partner
    @State private var isExplaining = false

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase) { if scenePhase == .active { await askIfDue() } }
            .onChange(of: scenePhase) { _, phase in if phase == .background { TodayVisit.shared.ended() } }
            .onChange(of: sharing.item == nil) { _, closed in if closed { Task { await askIfDue() } } }
            .onChange(of: [feedReminders, visitReminders, partnerAlerts, digest]) { before, after in
                if zip(before, after).contains(where: { !$0 && $1 }) { Task { await ask() } }
            }
            .alert(reason.title, isPresented: $isExplaining) {
                Button("Continue") { Task { await ask() } }
            } message: {
                Text(reason.message)
            }
    }

    private var babies: [Baby] { (try? context.fetch(Baby.request())) ?? [] }

    /// Joined someone's log, or invited someone to this one.
    private var hasPartner: Bool {
        babies.contains { PersistenceController.shared.isShared($0) || (sharing.existingShare(for: $0)?.participants.count ?? 1) > 1 }
    }

    private func isUnanswered() async -> Bool {
        guard !DebugLaunch.isDemo else { return false }
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
    }

    private func askIfDue() async {
        guard !isExplaining else { return }
        TodayVisit.shared.began(hasFeeds: FeedAlarmOffer.hasFeeds(in: context), calm: TodayVisit.isCalm())
        guard await isUnanswered(),
              let due = NotificationAsk.reason(hasPartner: hasPartner, hasWeek: NotificationAsk.hasWeek(in: context), isCalm: TodayVisit.shared.isCalm) else { return TodayVisit.shared.asksNothing() }
        TodayVisit.shared.asksAboutNotifications()
        if due == .reminder { return await ask() }
        // Once the screen has settled, or the sharing sheet has gone.
        try? await Task.sleep(for: .seconds(1))
        guard !Task.isCancelled else { return }
        guard !Screen.isCovered else { return TodayVisit.shared.asksNothing(putOff: true) }
        reason = due
        isExplaining = true
    }

    private func ask() async {
        guard await isUnanswered() else { return }
        let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        guard allowed == true else { return }
        // iOS doesn't take a notification before it may show one.
        FeedAlerts.refresh()
        WeeklyDigest.schedule(in: context)
        VisitReminders.refresh(in: context)
    }
}
