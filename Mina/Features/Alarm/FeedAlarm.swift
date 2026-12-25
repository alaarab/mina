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
    static let blockedKey = "feedAlarmBlocked"            // iOS has alarms turned off for Mina
    static let unaskedKey = "feedAlarmUnasked"            // iOS hasn't asked on this phone yet: it was set up from another's backup
    static let blockedDismissedKey = "feedAlarmBlockedDismissed"   // and Today needn't say so, until it happens again

    /// Set when the alarm of the baby Today shows was dismissed and no feed has
    /// been logged for her since.
    static var pendingDismissal: Date? {
        get { FeedAlarmSlot.shown.dismissedAt }
        set { FeedAlarmSlot.shown.dismissedAt = newValue }
    }

    /// When the alarm was stopped, while no feed logged since explains it. For
    /// the baby Today shows, like the feed that is passed in.
    static func unansweredDismissal(lastFeed: Date?) -> Date? { FeedAlarmSlot.shown.unansweredDismissal(lastFeed: lastFeed) }

    static let gaps: [(minutes: Int, title: String)] = [(0, "Predicted"), (120, "2 h"), (150, "2½ h"), (180, "3 h"), (210, "3½ h"), (240, "4 h")]
    static let longestGap = Double(gaps.map(\.minutes).max() ?? 0) * 60

    static var isSupported: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }
    static var isOn: Bool {
        get { Prefs.defaults.bool(forKey: onKey) }
        set { Prefs.defaults.set(newValue, forKey: onKey) }
    }
    /// On, on an iPhone that has alarms, and allowed by iOS.
    static var canRing: Bool {
        canRing(isSupported: isSupported, isOn: isOn, isBlocked: Prefs.defaults.bool(forKey: blockedKey), isUnasked: Prefs.defaults.bool(forKey: unaskedKey))
    }
    static func canRing(isSupported: Bool, isOn: Bool, isBlocked: Bool, isUnasked: Bool) -> Bool { isSupported && isOn && !isBlocked && !isUnasked }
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

    /// The alarms iOS has of Mina's, or nil when it can't say. A snoozed one is
    /// among them, counting down: iOS drops an alarm once it "fires and stops".
    static func held() -> (all: [UUID], snoozed: [UUID])? {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            guard let alarms = try? AlarmManager.shared.alarms else { return nil }
            return (alarms.map(\.id), alarms.filter { $0.state == .countdown }.map(\.id))
        }
        #endif
        return ([], [])
    }

    enum Permission { case notAsked, denied, allowed }

    /// iOS can show its question only while the parent has Mina open. Asked in the
    /// background it may not answer until then, and every alarm and reminder after
    /// it would wait as well.
    static func permission(isOn: Bool, isOpen: Bool, state: () -> Permission, ask: () async -> Void) async -> Permission {
        if isOn, isOpen, state() == .notAsked { await ask() }
        return state()
    }

    /// Makes the system's alarms match what the log asks for. Called only by
    /// `FeedAlerts`, one run at a time: two overlapping runs would each schedule
    /// an alarm, and the loser's would ring with no stored id to cancel it by.
    static func update(for babies: [FeedAlerts.Outlook], forgetting gone: [String], isOpen: Bool, settingsChanged: Bool, logOpened: Bool, now: Date) async {
        #if canImport(AlarmKit)
        guard #available(iOS 26.0, *) else { return }
        let answer = await permission(isOn: isOn, isOpen: isOpen, state: {
            let state = AlarmManager.shared.authorizationState
            return state == .authorized ? .allowed : state == .denied ? .denied : .notAsked
        }, ask: { _ = try? await AlarmManager.shared.requestAuthorization() })
        let blocked = isOn && answer == .denied, unasked = isOn && answer == .notAsked
        if Prefs.defaults.bool(forKey: unaskedKey) != unasked { Prefs.defaults.set(unasked, forKey: unaskedKey) }
        if Prefs.defaults.bool(forKey: blockedKey) != blocked {
            Prefs.defaults.set(blocked, forKey: blockedKey)
            Prefs.defaults.removeObject(forKey: blockedDismissedKey)
        }
        await FeedAlarmSlot.sync(babies, forgetting: gone, with: .alarmKit, settingsChanged: settingsChanged, logOpened: logOpened, now: now)
        #endif
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
extension AlarmSystem {
    static var alarmKit: AlarmSystem { AlarmSystem(
        held: { try? AlarmManager.shared.alarms.map(\.id) },
        cancel: { try? AlarmManager.shared.cancel(id: $0) },
        schedule: { id, date, baby in
            let manager = AlarmManager.shared
            // Asked for in `update`, and never from here: see `permission`.
            guard manager.authorizationState == .authorized else { return false }
            let title = FeedAlarmPlan.title(babyName: baby.babyName, backupFor: baby.alarm.partner)
            let alert = AlarmPresentation.Alert(
                title: LocalizedStringResource(stringLiteral: title),
                stopButton: .init(text: "I'm up", textColor: .white, systemImageName: "sun.max.fill"),
                secondaryButton: .init(text: "Snooze 10 min", textColor: .white, systemImageName: "zzz"),
                secondaryButtonBehavior: .countdown)
            let countdown = AlarmPresentation.Countdown(title: LocalizedStringResource(stringLiteral: "Snoozed · \(title)"), pauseButton: nil)
            let attributes = AlarmAttributes<FeedAlarmMetadata>(
                presentation: AlarmPresentation(alert: alert, countdown: countdown),
                metadata: FeedAlarmMetadata(babyName: baby.babyName, lastFeedAt: baby.alarm.feed, title: title),
                tintColor: Color(hex: 0xE4826F))
            let configuration = AlarmManager.AlarmConfiguration<FeedAlarmMetadata>(
                countdownDuration: .init(preAlert: nil, postAlert: 600),
                schedule: .fixed(date), attributes: attributes,
                stopIntent: DismissFeedAlarmIntent(babyID: baby.babyID), secondaryIntent: nil, sound: .default)
            _ = try await manager.schedule(id: id, configuration: configuration)
            return true
        })
    }
}
#endif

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

/// Under the switches for the feed alarm and the reminder, with several children on
/// this phone: which of them they are for.
struct FeedAlertChildren: View {
    let babies: [Baby]
    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var alarmOn = false
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var remindersOn = false
    /// Read here so that a tap redraws the switches.
    @State private var choices = Prefs.feedAlertChoices

    var body: some View {
        if babies.count > 1, alarmOn || remindersOn {
            ForEach(babies, id: \.objectID) { baby in
                Toggle("For \(baby.displayName)'s feeds", isOn: Binding(
                    get: { choices[baby.id?.uuidString ?? ""] ?? FeedAlerts.wants(baby, among: babies) },
                    set: { isOn in
                        guard let id = baby.id?.uuidString else { return }
                        Prefs.feedAlertChoices[id] = isOn
                        choices = Prefs.feedAlertChoices
                        FeedAlerts.refresh()
                    }))
                    .padding(.leading, 16)
            }
        }
    }
}

/// The alarm's Stop button only dismisses the alarm. Stopping an alarm means
/// someone is up, not that the baby ate; the app asks to log the feed instead.
struct DismissFeedAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Dismiss feed alarm"
    static var isDiscoverable = false

    /// Whose alarm it was. Nil on one armed before each baby had her own.
    @Parameter(title: "Baby")
    var babyID: String?

    init() {}
    init(babyID: String) { self.babyID = babyID }

    func perform() async throws -> some IntentResult {
        let slot = babyID.map(FeedAlarmSlot.init(babyID:)) ?? .ringing()
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { slot.stop(with: .alarmKit) }
        #endif
        return .result()
    }
}
