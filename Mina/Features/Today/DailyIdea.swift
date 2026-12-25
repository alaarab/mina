import SwiftUI

/// One idea a day from Learning & play, a quiet line under Today's log buttons.

// MARK: Rules

enum DailyIdea {
    static let onKey = "dailyIdea"

    /// Today's idea for her age. It goes by the date and her birthday and
    /// nothing kept on a phone, so both parents read the same one. Nil until
    /// she is born, or while nobody has said when that was.
    static func pick(birthDate: Date?, on now: Date, calendar: Calendar = .current) -> String? {
        guard let birthDate, calendar.startOfDay(for: birthDate) <= now else { return nil }
        let ideas = Development.checklist(birthDate: birthDate, on: now, calendar: calendar).ideas
        guard !ideas.isEmpty else { return nil }
        let local = now.timeIntervalSinceReferenceDate + Double(calendar.timeZone.secondsFromGMT(for: now))
        let day = Int((local / 86_400).rounded(.down)) % ideas.count
        return ideas[day < 0 ? day + ideas.count : day]
    }

    /// Nobody practices smiling with her at 3 AM.
    static func isDay(_ now: Date, calendar: Calendar = .current) -> Bool { !NightMode.isActive(at: now, calendar: calendar, enabled: true) }

    /// Whether nothing on Today needs her parents first: no alarm to answer, no
    /// feed overdue, nothing short or worth a call, and no fever since yesterday.
    static func hasRoom(isAlarmWaiting: Bool, feedDue: Date?, goals: [Goal], entries: [LogEntry], now: Date) -> Bool {
        if isAlarmWaiting || goals.contains(where: { $0.status == .short || $0.guideShortOf != nil }) { return false }
        // As late as this the next feed turns to the warning color.
        if let feedDue, feedDue < now.addingTimeInterval(-15 * 60) { return false }
        return !entries.contains { $0.kind == .temperature && EntryInput.isFever($0.temperatureC, imperial: false) }
    }
}

// MARK: View

struct DailyIdeaLine: View {
    @ObservedObject var baby: Baby
    let now: Date
    /// See `FeedAlerts.wants`.
    let children: [Baby]
    /// Called once it is off, to offer it back.
    let onTurnOff: () -> Void

    @AppStorage(DailyIdea.onKey, store: Prefs.defaults) private var isOn = true
    @AppStorage(Changelog.seenKey, store: Prefs.defaults) private var versionSeen: String?
    // What `ShiftAlarmNotice` above goes by.
    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var alarmOn = false
    @AppStorage(FeedAlarm.blockedKey, store: Prefs.defaults) private var alarmBlocked = false
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var remindersOn = false
    @AppStorage("shiftAlarmNotice.dismissed", store: Prefs.defaults) private var noticeDismissed = false
    @AppStorage(FeedAlarm.blockedDismissedKey, store: Prefs.defaults) private var blockedDismissed = false

    var body: some View {
        if Changelog.isDue(seen: versionSeen, current: Changelog.current, at: now), Changelog.hasCurrent, !DebugLaunch.isDemo {
            WhatsNewLine()
        } else if isOn, !isShiftNoticeShowing, DailyIdea.isDay(now), let idea = DailyIdea.pick(birthDate: baby.birthDate, on: now) {
            HStack(alignment: .top, spacing: 4) {
                NavigationLink { DevelopmentView(baby: baby) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "lightbulb").accessibilityHidden(true)
                        // Never cut short: some end with what keeps her safe.
                        Text(idea)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.mina(.footnote))
                    .foregroundStyle(MinaTheme.textSecondary)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Idea for today: \(idea)")
                .accessibilityInputLabels([idea, "Idea for today"])
                .accessibilityHint("Opens Learning & play")
                .accessibilityIdentifier("daily-idea")
                Button {
                    isOn = false
                    onTurnOff()
                } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(MinaTheme.textMuted)
                .accessibilityLabel("Turn off the idea of the day")
            }
            .padding(.leading, 4)
        }
    }

    private var isShiftNoticeShowing: Bool {
        ShiftAlarmGap.onToday(turn: Shifts.nextTurn(for: baby, from: now), now: now, isSupported: FeedAlarm.isSupported, isOn: alarmOn, isBlocked: alarmBlocked,
                              remindersOn: remindersOn, isForHer: FeedAlerts.wants(baby, among: children, now: now), isQuiet: { Quiet.isQuiet(at: $0) }, dismissed: noticeDismissed, blockedDismissed: blockedDismissed) != nil
    }
}
