import SwiftUI
import UIKit

/// Why nothing would ring during this phone's own turn. While one parent is on,
/// the other's alarm is at most a late backup, and neither phone can see the
/// other's settings, so the parent whose turn it is has to hear it from their
/// own phone.
enum ShiftAlarmGap: Equatable {
    case off, blocked, quiet
    /// Before iOS 26, with the reminder notification off as well.
    case unsupported
    /// Before iOS 26, with the reminder on, and Mina's notifications off in iOS.
    case refused

    /// A turn further off than this can wait to be mentioned.
    static let notice: TimeInterval = 12 * 3600

    static func find(isSupported: Bool, isOn: Bool, isBlocked: Bool, remindersOn: Bool, isRefused: Bool = Reminders.areRefused, isQuiet: Bool) -> ShiftAlarmGap? {
        if isSupported {
            if !isOn { return .off }
            if isBlocked { return .blocked }
        } else {
            if !remindersOn { return .unsupported }
            if isRefused { return .refused }
        }
        return isQuiet ? .quiet : nil
    }

    func title(turn: Date, now: Date, hasOtherPhone: Bool = false) -> String {
        let when = turn > now ? "You're on from \(Format.time(turn))" : "You're on"
        switch self {
        case .off, .blocked: return "\(when), and \(hasOtherPhone ? "the feed alarm is off here" : "your feed alarm is off")"
        case .quiet: return "\(when), and this phone is quiet" + (turn > now ? " then" : "")
        case .unsupported: return "\(when), and nothing here says when a feed is due"
        case .refused: return "\(when), and notifications are off for Mina"
        }
    }

    var detail: String { detail(hasManyPhones: false) }

    func detail(hasManyPhones: Bool) -> String {
        let others = hasManyPhones ? "Nobody else's alarm rings on time during your shift" : "Your partner's alarm won't ring on time during your shift"
        switch self {
        case .off, .blocked, .quiet: return "\(others)."
        case .unsupported: return "\(others), and this iPhone needs iOS 26 to ring one. A reminder is a notification: silent mode or a Focus keeps it quiet."
        case .refused: return "\(others), and this phone can't say when a feed is due."
        }
    }

    /// Under "Nobody's on". The feed alarm and the reminder are off until a
    /// parent turns them on, so "both phones ring" can be true of neither. `isForHer`
    /// is `FeedAlerts.wants`: they can be on for her sister only.
    static func nobodyOn(isSupported: Bool, isOn: Bool, isBlocked: Bool, remindersOn: Bool, isRefused: Bool, isForHer: Bool = true, hasManyPhones: Bool = false) -> String {
        let all = hasManyPhones ? "every phone" : "both phones"
        if isForHer, isSupported, isOn, !isBlocked { return "Alarms and alerts go to \(all)" }
        if isForHer, remindersOn, !isRefused { return "Reminders and alerts go to \(all)" }
        return "Alerts go to \(all), but nothing on this one says when a feed is due. You can turn that on in Settings, under Notifications."
    }

    // MARK: On Today

    struct Notice: Equatable {
        let gap: ShiftAlarmGap
        /// Nil when it isn't about a shift.
        let turn: Date?
        /// This parent may have an iPad, and only one of the two is to ring.
        var hasOtherPhone = false
        var hasManyPhones = false

        func title(now: Date) -> String { turn.map { gap.title(turn: $0, now: now, hasOtherPhone: hasOtherPhone) } ?? "Your feed alarm can't ring" }
        var detail: String {
            if turn == nil { return "Alarms are off for Mina in this iPhone's settings." }
            return (hasOtherPhone ? "That's fine if your other phone rings. " : "") + gap.detail(hasManyPhones: hasManyPhones)
        }
    }

    /// An alarm that is on but that iOS doesn't let ring is said without a turn
    /// coming up as well: with no shifts, everybody's phone is to ring.
    static func onToday(turn: Date?, now: Date, hasOtherPhone: Bool = false, hasManyPhones: Bool = false, isSupported: Bool, isOn: Bool, isBlocked: Bool, remindersOn: Bool, isRefused: Bool = Reminders.areRefused,
                        isForHer: Bool = true, isQuiet: (Date) -> Bool, dismissed: Bool, blockedDismissed: Bool) -> Notice? {
        if !dismissed, let turn, turn.timeIntervalSince(now) < notice,
           let gap = find(isSupported: isSupported, isOn: isOn && isForHer, isBlocked: isBlocked, remindersOn: remindersOn && isForHer, isRefused: isRefused, isQuiet: isQuiet(turn)) {
            return Notice(gap: gap, turn: turn, hasOtherPhone: hasOtherPhone, hasManyPhones: hasManyPhones)
        }
        return isSupported && isOn && isBlocked && !blockedDismissed ? Notice(gap: .blocked, turn: nil) : nil
    }
}

struct NobodyIsOn: View {
    let isForHer: Bool
    let hasManyPhones: Bool
    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var isOn = false
    @AppStorage(FeedAlarm.blockedKey, store: Prefs.defaults) private var isBlocked = false
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var remindersOn = false
    @AppStorage(Reminders.refusedKey, store: Prefs.defaults) private var isRefused = false

    var body: some View {
        Text("Nobody's on").font(.mina(.headline))
        Text(ShiftAlarmGap.nobodyOn(isSupported: FeedAlarm.isSupported, isOn: isOn, isBlocked: isBlocked, remindersOn: remindersOn, isRefused: isRefused, isForHer: isForHer, hasManyPhones: hasManyPhones))
            .font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
    }
}

/// What is logged here doesn't reach the other parent's phone.
struct FullICloudNotice: View {
    let inPartnersLog: Bool

    @EnvironmentObject private var sync: SyncMonitor
    @AppStorage private var dismissed: Bool

    init(inPartnersLog: Bool) {
        self.inPartnersLog = inPartnersLog
        _dismissed = AppStorage(wrappedValue: false, SyncTroubles.dismissedKey(inPartnersLog ? SyncTroubles.sharedExport : SyncTroubles.ownExport), store: Prefs.defaults)
    }

    var body: some View {
        if !dismissed, let notice = sync.troubles.notSent(inPartnersLog: inPartnersLog) {
            StatusRow(symbol: "exclamationmark.icloud", color: MinaTheme.warning) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(notice.title).font(.mina(.headline))
                    Text(notice.detail).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                }
                .accessibilityElement(children: .combine)
            } trailing: {
                Button { dismissed = true } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(MinaTheme.textMuted).accessibilityLabel("Dismiss")
            }
        }
    }
}

/// An alarm that was stopped for the twin Today isn't showing. Today asks about
/// the one it shows, and "Log it" there would log for the wrong baby.
private struct OtherBabyAlarmPrompt: View {
    let shown: Baby
    let now: Date
    @FetchRequest(fetchRequest: Baby.request()) private var babies: FetchedResults<Baby>
    @State private var waved: Set<UUID> = []

    var body: some View {
        ForEach(babies.filter { $0 != shown }) { baby in
            if let id = baby.id, !waved.contains(id), let stopped = FeedAlarmSlot(babyID: id.uuidString).dismissedAt {
                StatusRow(symbol: "alarm.fill", color: MinaTheme.warning) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(baby.displayName)'s feed alarm went off \(Format.ago(from: stopped, to: now))").font(.mina(.headline))
                            .accessibilityLabel(Spoken.text("\(baby.displayName)'s feed alarm went off \(Format.ago(from: stopped, to: now))"))
                        Text("Nothing logged for \(baby.displayName) since. Did she eat?").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                } trailing: {
                    Button("Open") { Prefs.selectedBabyID = id }.buttonStyle(.bordered).font(.mina(.subheadline, weight: .semibold))
                        .accessibilityLabel("Open \(baby.displayName)'s log")
                    Button {
                        FeedAlarmSlot(babyID: id.uuidString).dismissedAt = nil
                        waved.insert(id)
                    } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(MinaTheme.textMuted).accessibilityLabel("Dismiss, she didn't eat")
                }
            }
        }
    }
}

/// Under the last feed on Today: when this phone rings for the next one, or why not.
struct NextAlarmLine: View {
    @ObservedObject var baby: Baby
    let now: Date
    let isAlone: Bool
    @ObservedObject private var alarms = NextAlarms.shared

    /// "Nobody's on" above says that it's off, and how to turn it on. Alone, only
    /// a parent who has had it on needs to hear.
    private var needsNoOff: Bool {
        isAlone ? Prefs.defaults.object(forKey: FeedAlarm.onKey) == nil : Shifts.onDutyName(for: baby, at: now) == nil
    }

    var body: some View {
        if let next = baby.id.flatMap({ alarms.found[$0.uuidString] }), !(next.isOff && needsNoOff) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: next.symbol).accessibilityHidden(true)
                Text(next.text)
            }
            .font(.mina(.footnote, weight: .semibold))
            .foregroundStyle(MinaTheme.textSecondary)
            // It has gone off, and may have been stopped since.
            .onChange(of: now) { _, now in if next.isOver(now) { FeedAlerts.refresh() } }
        }
    }
}

/// On Today, under "You're on" when that shows, until it is fixed or waved away.
struct ShiftAlarmNotice: View {
    @ObservedObject var baby: Baby
    let now: Date

    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var isOn = false
    @AppStorage(FeedAlarm.blockedKey, store: Prefs.defaults) private var isBlocked = false
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var remindersOn = false
    @AppStorage(Reminders.refusedKey, store: Prefs.defaults) private var isRefused = false
    /// A parent who doesn't want an alarm is told once, not every night.
    @AppStorage("shiftAlarmNotice.dismissed", store: Prefs.defaults) private var dismissed = false
    @AppStorage(FeedAlarm.blockedDismissedKey, store: Prefs.defaults) private var blockedDismissed = false
    @Environment(\.managedObjectContext) private var context
    /// Goes up when it is turned on for her here: nothing else draws this again.
    @State private var choiceTick = 0

    var body: some View {
        OtherBabyAlarmPrompt(shown: baby, now: now)
        let turn = Shifts.nextTurn(for: baby, from: now)
        if let notice = ShiftAlarmGap.onToday(turn: turn, now: now, hasOtherPhone: turn.map { Shifts.isOnOtherPhone(for: baby, at: $0) } ?? false,
                                              hasManyPhones: baby.hasManyPhones, isSupported: FeedAlarm.isSupported, isOn: isOn, isBlocked: isBlocked,
                                              remindersOn: remindersOn, isRefused: isRefused, isForHer: choiceTick >= 0 && FeedAlerts.wants(baby, in: context, now: now),
                                              isQuiet: { Quiet.isQuiet(at: $0) }, dismissed: dismissed, blockedDismissed: blockedDismissed) {
            StatusRow(symbol: "alarm", color: MinaTheme.warning) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(notice.title(now: now)).font(.mina(.headline))
                    Text(notice.detail).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                }
                .accessibilityElement(children: .combine)
            } trailing: {
                fix(notice.gap)
                Button {
                    if notice.turn != nil { dismissed = true }
                    if notice.gap == .blocked { blockedDismissed = true }
                } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(MinaTheme.textMuted).accessibilityLabel("Don't tell me again")
            }
        }
    }

    @ViewBuilder private func fix(_ gap: ShiftAlarmGap) -> some View {
        switch gap {
        case .off:
            button("Turn on") { isOn = true; turnOnForHer(); FeedAlerts.refresh(settingsChanged: true) }
                .accessibilityLabel("Turn on the feed alarm")
        case .blocked, .refused:
            button("Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        case .unsupported:
            button("Remind me") { remindersOn = true; turnOnForHer(); FeedAlerts.refresh() }
                .accessibilityLabel("Remind me when a feed is due")
        case .quiet:
            EmptyView()
        }
    }

    /// The switch can be on for the others and off for her.
    private func turnOnForHer() {
        guard let id = baby.id?.uuidString, !FeedAlerts.wants(baby, in: context, now: now) else { return }
        Prefs.feedAlertChoices[id] = true
        choiceTick += 1
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.bordered).font(.mina(.subheadline, weight: .semibold))
    }
}
