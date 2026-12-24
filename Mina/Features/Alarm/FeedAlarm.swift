import AppIntents
import Foundation
import SwiftUI
import UIKit
#if canImport(AlarmKit)
import AlarmKit
#endif

/// A real alarm for the next feed: rings through silent and Focus and shows the
/// lock-screen alarm UI. Stopping it only means someone is up; it logs nothing.
/// iOS 26 only; older phones keep the notification reminder.
enum FeedAlarm {
    static let onKey = "feedAlarmOn"
    static let gapKey = "feedAlarmGapMinutes"    // 0 = use her predicted next feed
    static let idKey = "feedAlarmID"
    static let dismissedAtKey = "feedAlarmDismissedAt"
    static let armedForKey = "feedAlarmArmedForFeed"      // the last-feed time the current alarm was built from
    static let ringsAtKey = "feedAlarmRingsAt"
    static let isBackupKey = "feedAlarmIsBackup"          // for a feed due in the partner's shift
    static let blockedKey = "feedAlarmBlocked"            // iOS has alarms turned off for Mina

    /// Set when the alarm was dismissed and no feed has been logged since.
    static var pendingDismissal: Date? {
        get { Prefs.defaults.object(forKey: dismissedAtKey) as? Date }
        set { Prefs.defaults.set(newValue, forKey: dismissedAtKey) }
    }
    private static var armedFor: Date? { Prefs.defaults.object(forKey: armedForKey) as? Date }

    /// When the alarm was stopped, while no feed logged since explains it.
    static func unansweredDismissal(lastFeed: Date?) -> Date? {
        guard let dismissed = pendingDismissal,
              !FeedAlarmPlan.answers(feed: lastFeed, dismissedAt: dismissed, armedFor: armedFor) else { return nil }
        return dismissed
    }

    static let gaps: [(minutes: Int, title: String)] = [(0, "Predicted"), (120, "2 h"), (150, "2½ h"), (180, "3 h"), (210, "3½ h"), (240, "4 h")]

    static var isSupported: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }
    static var isOn: Bool {
        get { Prefs.defaults.bool(forKey: onKey) }
        set { Prefs.defaults.set(newValue, forKey: onKey) }
    }
    static var gapMinutes: Int {
        get { Prefs.defaults.object(forKey: gapKey) as? Int ?? 180 }
        set { Prefs.defaults.set(newValue, forKey: gapKey) }
    }

    /// When the alarm should ring given the last feed and the prediction.
    static func fireDate(lastFeed: Date?, prediction: FeedPrediction?) -> Date? {
        if gapMinutes == 0 { return prediction?.expectedAt }
        guard let lastFeed else { return nil }
        return lastFeed.addingTimeInterval(Double(gapMinutes) * 60)
    }

    /// Makes the system's alarm match what the log asks for. Called only by
    /// `FeedAlerts`, one run at a time: two overlapping runs would each schedule
    /// an alarm, and the loser's would ring with no stored id to cancel it by.
    static func update(for need: FeedAlarmPlan.Need, babyName: String, settingsChanged: Bool, now: Date) async {
        #if canImport(AlarmKit)
        guard #available(iOS 26.0, *) else { return }
        let manager = AlarmManager.shared
        // Ask while the parent is looking at the switch. The first alarm may be
        // armed hours later from the background, where iOS can't show the question.
        if settingsChanged, isOn { _ = try? await manager.requestAuthorization() }
        let blocked = isOn && manager.authorizationState == .denied
        if Prefs.defaults.bool(forKey: blockedKey) != blocked { Prefs.defaults.set(blocked, forKey: blockedKey) }

        if let dismissed = pendingDismissal, FeedAlarmPlan.answers(feed: need.feed, dismissedAt: dismissed, armedFor: armedFor) {
            pendingDismissal = nil
        }
        // An id we stored but the system no longer holds (a restored phone) is no alarm at all.
        let held = try? manager.alarms.map(\.id)
        let stored = Prefs.defaults.string(forKey: idKey).flatMap(UUID.init(uuidString:))
        let armed = FeedAlarmPlan.Armed(
            feed: armedFor,
            // 1.1.1 and earlier didn't store the time; it was this feed's.
            ringsAt: Prefs.defaults.object(forKey: ringsAtKey) as? Date ?? need.due,
            isScheduled: stored.map { held?.contains($0) ?? true } ?? false,
            isBackup: Prefs.defaults.bool(forKey: isBackupKey),
            isDismissed: pendingDismissal != nil)

        let step = FeedAlarmPlan.step(for: need, armed: armed, now: now, settingsChanged: settingsChanged)
        if step == .keep { return }
        // Mina only ever wants one alarm, so drop everything of ours the system holds.
        for id in Set((held ?? []) + [stored].compactMap { $0 }) { try? manager.cancel(id: id) }
        Prefs.defaults.removeObject(forKey: idKey)
        Prefs.defaults.removeObject(forKey: ringsAtKey)
        Prefs.defaults.set(need.feed, forKey: armedForKey)
        guard case .arm(let date) = step else { return }
        let title = FeedAlarmPlan.title(babyName: babyName, backupFor: need.onDutyThen ? nil : need.partner ?? "")
        do {
            guard try await manager.requestAuthorization() == .authorized else { return }
            let alert = AlarmPresentation.Alert(
                title: LocalizedStringResource(stringLiteral: title),
                stopButton: .init(text: "I'm up", textColor: .white, systemImageName: "sun.max.fill"),
                secondaryButton: .init(text: "Snooze 10 min", textColor: .white, systemImageName: "zzz"),
                secondaryButtonBehavior: .countdown)
            let countdown = AlarmPresentation.Countdown(title: LocalizedStringResource(stringLiteral: "Snoozed · \(title)"), pauseButton: nil)
            let attributes = AlarmAttributes<FeedAlarmMetadata>(
                presentation: AlarmPresentation(alert: alert, countdown: countdown),
                metadata: FeedAlarmMetadata(babyName: babyName, lastFeedAt: need.feed, title: title),
                tintColor: Color(hex: 0xE4826F))
            let configuration = AlarmManager.AlarmConfiguration<FeedAlarmMetadata>(
                countdownDuration: .init(preAlert: nil, postAlert: 600),
                schedule: .fixed(date), attributes: attributes,
                stopIntent: DismissFeedAlarmIntent(), secondaryIntent: nil, sound: .default)
            let id = UUID()
            _ = try await manager.schedule(id: id, configuration: configuration)
            Prefs.defaults.set(id.uuidString, forKey: idKey)
            Prefs.defaults.set(date, forKey: ringsAtKey)
            Prefs.defaults.set(!need.onDutyThen, forKey: isBackupKey)
        } catch {
            NSLog("feed alarm: \(error)")
        }
        #endif
    }
}

/// Under the alarm's settings while iOS has alarms turned off for Mina: the
/// switch says on, and nothing would ring.
struct FeedAlarmBlockedNotice: View {
    @AppStorage(FeedAlarm.blockedKey, store: Prefs.defaults) private var blocked = false

    var body: some View {
        if blocked {
            Button("Alarms are off for Mina, so this can't ring. Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.mina(.subheadline))
        }
    }
}

/// The alarm's Stop button only dismisses the alarm. Stopping an alarm means
/// someone is up, not that the baby ate; the app asks to log the feed instead.
struct DismissFeedAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Dismiss feed alarm"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        Prefs.defaults.set(Date.now, forKey: FeedAlarm.dismissedAtKey)
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), let id = Prefs.defaults.string(forKey: FeedAlarm.idKey).flatMap(UUID.init(uuidString:)) {
            try? AlarmManager.shared.cancel(id: id)
        }
        #endif
        Prefs.defaults.removeObject(forKey: FeedAlarm.idKey)
        return .result()
    }
}
