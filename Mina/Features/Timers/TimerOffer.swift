import SwiftUI

/// Under a running timer on Today: the Lock Screen can have its buttons. They are
/// off until somebody finds the switch in Settings, and are of use just now.
struct TimerOffer: View {
    let timer: LogEntry
    @AppStorage private var isOn: Bool?
    @Environment(\.todaysQuestion) private var question
    private static var policy: CareTimerPolicy { CareTimerPolicy(defaults: Prefs.defaults, deviceID: Prefs.deviceID) }
    private var policy: CareTimerPolicy { Self.policy }

    init(timer: LogEntry) {
        self.timer = timer
        _isOn = AppStorage(CareTimerPolicy.key(for: timer.kind), store: Prefs.defaults)
    }

    static func isDue(for timer: LogEntry) -> Bool { policy.offers(timer) && CareTimerActivities.areAllowed }

    var body: some View {
        if question == .lockScreenTimer(timer.kind), isOn == nil, Self.isDue(for: timer) {
            StatusRow(symbol: "lock.iphone", color: MinaTheme.textMuted, small: true) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(timer.kind == .nursing ? "Switch sides from the Lock Screen" : "End her sleep from the Lock Screen")
                        .font(.mina(.subheadline, weight: .semibold))
                    HStack(spacing: 10) {
                        Button("Turn on") {
                            policy.turnOn(from: timer)
                            CareTimerActivities.refresh()
                            Announce.say("The timer is on the Lock Screen now", after: Announce.afterATap)
                        }
                        .accessibilityLabel("Turn on the timer on the Lock Screen")
                        Button("Not now") { policy.setEnabled(false, for: timer.kind) }.tint(MinaTheme.textSecondary)
                            .accessibilityHint("The switch stays in Settings, under Display")
                    }
                    .buttonStyle(.bordered).font(.mina(.subheadline, weight: .semibold))
                }
            }
            .task(id: timer.id) { policy.noteOffer(of: timer) }
        }
    }
}

extension CareTimerPolicy {
    static let offeredTimers = 3

    /// The switch is nil until it is first touched, there or by an answer here.
    func offers(_ timer: LogEntry, now: Date = .now) -> Bool {
        guard defaults.object(forKey: Self.key(for: timer.kind)) == nil, canShow(timer, now: now), let id = timer.id?.uuidString else { return false }
        let offered = offered(timer.kind)
        return offered.contains(id) || offered.count < Self.offeredTimers
    }

    func noteOffer(of timer: LogEntry) {
        var offered = offered(timer.kind)
        guard let id = timer.id?.uuidString, !offered.contains(id) else { return }
        offered.append(id)
        defaults.set(offered, forKey: Self.key(for: timer.kind) + ".offered")
    }

    /// With this timer, though it started before.
    func turnOn(from timer: LogEntry) { setEnabled(true, for: timer.kind, now: timer.startedAt ?? .now) }

    private func offered(_ kind: EntryKind) -> [String] { defaults.stringArray(forKey: Self.key(for: kind) + ".offered") ?? [] }
}
