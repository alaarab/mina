import AppIntents
import Foundation
import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

/// A real alarm for the next feed: rings through silent and Focus, shows the
/// lock-screen alarm UI, and asks about the feed after dismissal. iOS 26 only; older
/// phones keep the notification reminder.
enum FeedAlarm {
    static let onKey = "feedAlarmOn"
    static let gapKey = "feedAlarmGapMinutes"    // 0 = use her predicted next feed
    static let idKey = "feedAlarmID"
    static let dismissedAtKey = "feedAlarmDismissedAt"
    static let armedForKey = "feedAlarmArmedForFeed"      // the last-feed time the current alarm was built from

    struct State {
        let babyID: UUID?
        private func key(_ base: String) -> String {
            babyID.map { base + "." + $0.uuidString } ?? base
        }

        var id: UUID? {
            get { Prefs.defaults.string(forKey: key(idKey)).flatMap(UUID.init(uuidString:)) }
            nonmutating set { Prefs.defaults.set(newValue?.uuidString, forKey: key(idKey)) }
        }
        var armedFor: Date? {
            get { Prefs.defaults.object(forKey: key(armedForKey)) as? Date }
            nonmutating set { Prefs.defaults.set(newValue, forKey: key(armedForKey)) }
        }
        var pendingDismissal: Date? {
            get { Prefs.defaults.object(forKey: key(dismissedAtKey)) as? Date }
            nonmutating set { Prefs.defaults.set(newValue, forKey: key(dismissedAtKey)) }
        }

        func dismiss(_ alarmID: UUID, at date: Date) -> Bool {
            guard id == alarmID else { return false }
            pendingDismissal = date
            id = nil
            return true
        }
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
    static func fireDate(lastFeed: Date?, prediction: FeedPrediction?, now: Date = .now) -> Date? {
        if gapMinutes == 0 { return prediction?.expectedAt }
        guard let lastFeed else { return nil }
        return lastFeed.addingTimeInterval(Double(gapMinutes) * 60)
    }

    /// Runs the scheduling work one at a time. Today re-arms on appear, on
    /// every entry change and on every remote change, so two of these can
    /// easily overlap; without the queue both would pass the "already armed"
    /// check, and the alarm the loser scheduled would ring with no way to
    /// cancel it, since only the last id reaches `idKey`.
    private static let scheduling = SerialTasks()

    /// Schedules the next alarm once per feed. A screen refresh never re-arms
    /// an alarm that already fired; only a newer feed (or a settings change) does.
    static func reschedule(babyID: UUID, lastFeed: Date?, date: Date?, babyName: String, now: Date = .now, force: Bool = false) {
        #if canImport(AlarmKit)
        guard #available(iOS 26.0, *) else { return }
        scheduling.enqueue {
            let manager = AlarmManager.shared
            let state = State(babyID: babyID)
            if !force, isOn, date != nil, state.id != nil || state.pendingDismissal != nil,
               state.armedFor == lastFeed { return }
            if let old = state.id { try? manager.cancel(id: old) }
            state.id = nil
            if let lastFeed, let dismissed = state.pendingDismissal, lastFeed > dismissed {
                state.pendingDismissal = nil
            }
            guard isOn, let date, date > now.addingTimeInterval(60) else {
                state.armedFor = lastFeed
                return
            }
            do {
                let status = try await manager.requestAuthorization()
                guard status == .authorized else { return }
                let alert = AlarmPresentation.Alert(
                    title: LocalizedStringResource(stringLiteral: "\(babyName)'s feed"),
                    stopButton: .init(text: "I'm up", textColor: .white, systemImageName: "sun.max.fill"),
                    secondaryButton: .init(text: "Snooze 10 min", textColor: .white, systemImageName: "zzz"),
                    secondaryButtonBehavior: .countdown)
                let countdown = AlarmPresentation.Countdown(title: LocalizedStringResource(stringLiteral: "Snoozed · \(babyName)'s feed"), pauseButton: nil)
                let attributes = AlarmAttributes<FeedAlarmMetadata>(
                    presentation: AlarmPresentation(alert: alert, countdown: countdown),
                    metadata: FeedAlarmMetadata(babyName: babyName, lastFeedAt: lastFeed),
                    tintColor: Color(hex: 0xE4826F))
                let id = UUID()
                let configuration = AlarmManager.AlarmConfiguration<FeedAlarmMetadata>(
                    countdownDuration: .init(preAlert: nil, postAlert: 600),
                    schedule: .fixed(date), attributes: attributes,
                    stopIntent: DismissFeedAlarmIntent(babyID: babyID, alarmID: id), secondaryIntent: nil, sound: .default)
                _ = try await manager.schedule(id: id, configuration: configuration)
                state.id = id
                state.armedFor = lastFeed
            } catch {
                NSLog("feed alarm: \(error)")
            }
        }
        #endif
    }

    /// Queued behind any scheduling already under way, so a cancel can't clear
    /// the stored id a half-finished `reschedule` is about to write.
    static func cancel(babyID: UUID?) {
        scheduling.enqueue {
            let state = State(babyID: babyID)
            #if canImport(AlarmKit)
            if #available(iOS 26.0, *), let old = state.id { try? AlarmManager.shared.cancel(id: old) }
            #endif
            state.id = nil
            state.armedFor = nil
            state.pendingDismissal = nil
        }
    }
}

/// The alarm's Stop button only dismisses the alarm. Stopping an alarm means
/// someone is up, not that the baby ate; the app asks to log the feed instead.
struct DismissFeedAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Dismiss feed alarm"
    static var isDiscoverable = false

    @Parameter(title: "Baby") var baby: String?
    @Parameter(title: "Alarm") var alarm: String?

    init() {}
    init(babyID: UUID, alarmID: UUID) {
        baby = babyID.uuidString
        alarm = alarmID.uuidString
    }

    func perform() async throws -> some IntentResult {
        // Old alarms have neither parameter. Only they may touch the legacy keys.
        let state = FeedAlarm.State(babyID: baby.flatMap(UUID.init(uuidString:)))
        let id = alarm.flatMap(UUID.init(uuidString:)) ?? (baby == nil ? state.id : nil)
        if let id, state.dismiss(id, at: .now) {
            #if canImport(AlarmKit)
            if #available(iOS 26.0, *) { try? AlarmManager.shared.cancel(id: id) }
            #endif
        }
        return .result()
    }
}
