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

    /// During the turn, "You're on" is what the row above says.
    func title(turn: Date, now: Date, hasOtherPhone: Bool = false) -> String {
        let isLater = turn > now, what: String
        switch self {
        case .off: what = hasOtherPhone ? "the feed alarm is off here" : "your feed alarm is off"
        case .blocked: what = "your feed alarm can't ring"
        case .quiet: what = "this phone is quiet" + (isLater ? " then" : "")
        case .unsupported: what = "nothing here says when a feed is due"
        case .refused: what = "notifications are off for Mina"
        }
        return isLater ? "You're on from \(Format.time(turn)), and \(what)" : what.prefix(1).uppercased() + what.dropFirst()
    }

    static let blockedDetail = "Alarms are off for Mina in this iPhone's settings."

    var detail: String {
        let others = "Nobody else's alarm rings on time during your shift"
        switch self {
        case .off, .quiet: return "\(others)."
        case .blocked: return "\(Self.blockedDetail) \(others)."
        case .unsupported: return "\(others), and this iPhone needs iOS 26 to ring one. A reminder is a notification: silent mode or a Focus keeps it quiet."
        case .refused: return "\(others), and this phone can't say when a feed is due."
        }
    }

    /// Under "Nobody's on". The feed alarm and the reminder are off until a
    /// parent turns them on, so "both phones ring" can be true of neither, and
    /// `NextAlarmLine` says what this one does. `isForHer` is `FeedAlerts.wants`:
    /// they can be on for her sister only. `until` is when the next shift starts: a
    /// feed due after that is not for both.
    static func nobodyOn(isSupported: Bool, isOn: Bool, isBlocked: Bool, remindersOn: Bool, isRefused: Bool, isForHer: Bool = true, isQuiet: Bool = false, hasManyPhones: Bool = false, until: Date? = nil) -> String {
        if isQuiet {
            let text = whileQuiet(isForHer: isForHer, hasManyPhones: hasManyPhones)
            return until.map { "Until \(Format.time($0)), \(text.prefix(1).lowercased())\(text.dropFirst())" } ?? text
        }
        let what = rings(isSupported: isSupported, isOn: isOn, isBlocked: isBlocked, remindersOn: remindersOn, isRefused: isRefused, isForHer: isForHer)
        return "\(what.map { "\($0) and alerts" } ?? "Alerts") go \(whose(hasManyPhones: hasManyPhones))" + (until.map { " until \(Format.time($0))" } ?? "")
    }

    /// The same in one line, instead of "Nobody's on", for parents who have never had a
    /// shift. Beside "I'm on", which is how they find out that there are any.
    static func beforeAnyShift(isSupported: Bool, isOn: Bool, isBlocked: Bool, remindersOn: Bool, isRefused: Bool, isForHer: Bool = true, isQuiet: Bool = false, hasManyPhones: Bool = false) -> String {
        if isQuiet { return whileQuiet(isForHer: isForHer, hasManyPhones: hasManyPhones) }
        let what = rings(isSupported: isSupported, isOn: isOn, isBlocked: isBlocked, remindersOn: remindersOn, isRefused: isRefused, isForHer: isForHer)
        return "\(what ?? "Alerts") go \(whose(hasManyPhones: hasManyPhones))"
    }

    /// Nil when nothing on this phone says that a feed is due.
    private static func rings(isSupported: Bool, isOn: Bool, isBlocked: Bool, remindersOn: Bool, isRefused: Bool, isForHer: Bool) -> String? {
        isForHer && isSupported && isOn && !isBlocked ? "Alarms" : isForHer && remindersOn && !isRefused ? "Reminders" : nil
    }

    private static func whose(hasManyPhones: Bool) -> String { hasManyPhones ? "to every phone" : "to both phones" }

    /// Neither phone can see how the other is set. "Alarms go only to the other
    /// phone" stood on both at once, with quiet hours on both, and none rang.
    private static func whileQuiet(isForHer: Bool, hasManyPhones: Bool) -> String {
        guard isForHer else { return hasManyPhones ? "Alerts go only to the other phones, unless they're quiet too" : "Alerts go only to the other phone, unless it's quiet too" }
        return hasManyPhones ? "Only the other phones can ring, if their alarms are on and they aren't quiet too" : "Only the other phone can ring, if its alarm is on and it isn't quiet too"
    }

    // MARK: On Today

    struct Notice: Equatable {
        let gap: ShiftAlarmGap
        /// Nil when it isn't about a shift.
        let turn: Date?
        /// This parent may have an iPad, and only one of the two is to ring.
        var hasOtherPhone = false

        func title(now: Date) -> String { turn.map { gap.title(turn: $0, now: now, hasOtherPhone: hasOtherPhone) } ?? "Your feed alarm can't ring" }
        var detail: String {
            if turn == nil { return ShiftAlarmGap.blockedDetail }
            return (hasOtherPhone ? "That's fine if your other phone rings. " : "") + gap.detail
        }
    }

    /// An alarm that is on but that iOS doesn't let ring is said without a turn
    /// coming up as well: with no shifts, everybody's phone is to ring.
    static func onToday(turn: Date?, now: Date, hasOtherPhone: Bool = false, isSupported: Bool, isOn: Bool, isBlocked: Bool, remindersOn: Bool, isRefused: Bool = Reminders.areRefused,
                        isForHer: Bool = true, isQuiet: (Date) -> Bool, dismissed: Bool, blockedDismissed: Bool) -> Notice? {
        if !dismissed, let turn, turn.timeIntervalSince(now) < notice,
           let gap = find(isSupported: isSupported, isOn: isOn && isForHer, isBlocked: isBlocked, remindersOn: remindersOn && isForHer, isRefused: isRefused, isQuiet: isQuiet(turn)) {
            return Notice(gap: gap, turn: turn, hasOtherPhone: hasOtherPhone)
        }
        return isSupported && isOn && isBlocked && !blockedDismissed ? Notice(gap: .blocked, turn: nil) : nil
    }

    static func onToday(for baby: Baby, now: Date, isOn: Bool = FeedAlarm.isOn, isBlocked: Bool = Prefs.defaults.bool(forKey: FeedAlarm.blockedKey),
                        remindersOn: Bool = Reminders.feedRemindersOn, isRefused: Bool = Reminders.areRefused, isForHer: Bool, dismissed: Bool, blockedDismissed: Bool) -> Notice? {
        let turn = Shifts.nextTurn(for: baby, from: now)
        return onToday(turn: turn, now: now, hasOtherPhone: turn.map { Shifts.isOnOtherPhone(for: baby, at: $0) } ?? false,
                       isSupported: FeedAlarm.isSupported, isOn: isOn, isBlocked: isBlocked, remindersOn: remindersOn, isRefused: isRefused,
                       isForHer: isForHer, isQuiet: { Quiet.isQuiet(at: $0) }, dismissed: dismissed, blockedDismissed: blockedDismissed)
    }

    static let dismissedKey = "shiftAlarmNotice.dismissed"
    /// Today has shown somebody who was on, here or on the other phone.
    static let hadShiftsKey = "shifts.had"
}

struct NobodyIsOn: View {
    let isForHer: Bool
    let hasManyPhones: Bool
    let isQuiet: Bool
    let until: Date?
    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var isOn = false
    @AppStorage(FeedAlarm.blockedKey, store: Prefs.defaults) private var isBlocked = false
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var remindersOn = false
    @AppStorage(Reminders.refusedKey, store: Prefs.defaults) private var isRefused = false
    @AppStorage(ShiftAlarmGap.hadShiftsKey, store: Prefs.defaults) private var hadShifts = false

    var body: some View {
        if hadShifts || until != nil {
            Text("Nobody's on").font(.mina(.headline))
            Text(ShiftAlarmGap.nobodyOn(isSupported: FeedAlarm.isSupported, isOn: isOn, isBlocked: isBlocked, remindersOn: remindersOn, isRefused: isRefused, isForHer: isForHer, isQuiet: isQuiet, hasManyPhones: hasManyPhones, until: until))
                .font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
        } else {
            Text(ShiftAlarmGap.beforeAnyShift(isSupported: FeedAlarm.isSupported, isOn: isOn, isBlocked: isBlocked, remindersOn: remindersOn, isRefused: isRefused, isForHer: isForHer, isQuiet: isQuiet, hasManyPhones: hasManyPhones))
                .font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.textSecondary)
        }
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
                        Text("Did she eat?").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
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
    /// "Did she eat?" is up, after this phone's alarm was stopped.
    let asksIfSheAte: Bool
    @ObservedObject private var alarms = NextAlarms.shared
    @AppStorage(ShiftAlarmGap.dismissedKey, store: Prefs.defaults) private var dismissed = false
    @AppStorage(FeedAlarm.blockedDismissedKey, store: Prefs.defaults) private var blockedDismissed = false
    @Environment(\.managedObjectContext) private var context
    /// The one that "Try again" didn't help.
    @State private var tried: NextAlarm?

    private var next: NextAlarm? {
        guard let next = baby.id.flatMap({ alarms.found[$0.uuidString] }) else { return nil }
        // Not again to a parent who said so. Alone, only one who has had it on needs
        // to hear that it's off.
        if next.isOff, dismissed || isAlone && Prefs.defaults.object(forKey: FeedAlarm.onKey) == nil { return nil }
        var isForHer = true
        if case .none(.offForHer, _) = next { isForHer = false }
        let hasNotice = ShiftAlarmGap.onToday(for: baby, now: now, isForHer: isForHer, dismissed: dismissed, blockedDismissed: blockedDismissed) != nil
        return next.isSaid(byNotice: hasNotice, quietUntil: Quiet.end(now: now), asksIfSheAte: asksIfSheAte) ? nil : next
    }

    var body: some View {
        if let next {
            Group {
                if let fix = next.fix {
                    StatusRow(symbol: next.symbol, color: next.isOff ? MinaTheme.textMuted : MinaTheme.warning, small: true) { words(next) } trailing: { button(fix, for: next) }
                } else {
                    StatusRow(symbol: next.symbol, color: MinaTheme.textMuted, small: true) { words(next) }
                }
            }
            // It has gone off, and may have been stopped since.
            .onChange(of: now) { _, now in if next.isOver(now) { FeedAlerts.refresh() } }
        }
    }

    private func words(_ next: NextAlarm) -> some View {
        Text(next == tried ? next.textAfterTrying : next.text).font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.textSecondary)
    }

    @ViewBuilder private func button(_ fix: NextAlarm.Fix, for next: NextAlarm) -> some View {
        switch fix {
        case .turnOn:
            smallButton("Turn on") {
                next.turnOn(for: baby, in: context, now: now)
                look(settingsChanged: true)
            }
            .accessibilityLabel(next.isAlarm ? "Turn on the feed alarm" : "Remind me when a feed is due")
        case .openSettings:
            smallButton("Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .accessibilityLabel("Open Mina's page in the iPhone's settings")
        case .tryAgain:
            smallButton("Try again") { look { tried = next } }
                .accessibilityLabel("Try to set it again")
        }
    }

    /// What became of the tap is in the line itself, which VoiceOver has left.
    private func look(settingsChanged: Bool = false, then: @escaping () -> Void = {}) {
        Task {
            FeedAlerts.refresh(settingsChanged: settingsChanged)
            await FeedAlerts.settle()
            then()
            if let next { Announce.say(next == tried ? next.textAfterTrying : next.text) }
        }
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.bordered).font(.mina(.subheadline, weight: .semibold))
            .accessibilityInputLabels([title])
    }
}

/// On Today, under "You're on" when that shows, until it is fixed or waved away.
struct ShiftAlarmNotice: View {
    @ObservedObject var baby: Baby
    let now: Date
    /// See `FeedAlerts.wants`.
    let children: [Baby]

    @AppStorage(FeedAlarm.onKey, store: Prefs.defaults) private var isOn = false
    @AppStorage(FeedAlarm.blockedKey, store: Prefs.defaults) private var isBlocked = false
    @AppStorage(Reminders.feedKey, store: Prefs.defaults) private var remindersOn = false
    @AppStorage(Reminders.refusedKey, store: Prefs.defaults) private var isRefused = false
    /// A parent who doesn't want an alarm is told once, not every night.
    @AppStorage(ShiftAlarmGap.dismissedKey, store: Prefs.defaults) private var dismissed = false
    @AppStorage(FeedAlarm.blockedDismissedKey, store: Prefs.defaults) private var blockedDismissed = false
    @Environment(\.managedObjectContext) private var context
    /// Goes up when it is turned on for her here: nothing else draws this again.
    @State private var choiceTick = 0

    var body: some View {
        OtherBabyAlarmPrompt(shown: baby, now: now)
        if let notice = ShiftAlarmGap.onToday(for: baby, now: now, isOn: isOn, isBlocked: isBlocked, remindersOn: remindersOn, isRefused: isRefused,
                                              isForHer: choiceTick >= 0 && FeedAlerts.wants(baby, among: children, now: now),
                                              dismissed: dismissed, blockedDismissed: blockedDismissed) {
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

    private func turnOnForHer() {
        if FeedAlerts.turnOnForHer(baby, in: context, now: now) { choiceTick += 1 }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.bordered).font(.mina(.subheadline, weight: .semibold))
    }
}
