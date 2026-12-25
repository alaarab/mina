import Accessibility
import SwiftUI
import AppIntents
import WatchConnectivity
import WatchKit

@main
struct MinaWatchApp: App {
    @StateObject private var model = WatchModel()

    var body: some Scene {
        WindowGroup { WatchHome().environmentObject(model).asPosed() }
    }
}

@MainActor
final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published var babyName = "Mina"
    @Published var lastFeedTitle = "Open Mina on iPhone"
    @Published var lastFeed: Date?
    @Published var sleepingSince: Date?
    /// What the last tap did, for a moment. Left up, "Logged 4 oz" would still be
    /// there at the next feed.
    @Published var message = ""
    /// Taps are in the watch's queue, not in the log yet.
    @Published var waiting = false
    @Published var working = false
    /// This parent may only look at the shared log, so nothing tapped here can be
    /// saved. Phones before this version don't say; the reply to a tap still does.
    @Published var viewOnly = false
    /// The phone has a tap from this watch that it couldn't save for that reason.
    @Published var notSaved = false
    /// "4 oz": what the bottle button logs. Empty until the phone has said.
    @Published var bottleTitle = ""
    /// Another amount than that is being picked.
    @Published var isPicking = false
    private var bottleML: Double?
    private var babyID: String?
    private(set) var phone = WatchPhone(status: [:])
    private var clearing: Task<Void, Never>?
    /// The tap the phone hasn't answered yet, by its id.
    private var unanswered: String?

    /// After a restart, by an update at night say, the iPhone takes nothing until it is
    /// unlocked, however near it is.
    var queuedMessage: String {
        let session = WCSession.default
        let isLocked = session.activationState == .activated && session.iOSDeviceNeedsUnlockAfterRebootForReachability
        return isLocked ? "Saved. Unlock your iPhone to log it." : "Saved. Logs when your iPhone is near."
    }

    override init() {
        super.init()
        #if DEBUG
        if let state = Pose.state {
            pose(state)
            return
        }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        apply(WCSession.default.receivedApplicationContext)
    }

    /// Every tap carries its own id, the time it was made and the amount on the
    /// button, so the phone logs it once, at the right time, however late it
    /// arrives.
    func send(_ action: String, milliliters: Double? = nil) {
        guard !working else { return }
        let at = Date.now
        message = ""
        working = true
        Task {
            // The first tap can come before the connection is up. It counts, too.
            let session = WCSession.default
            for _ in 0..<50 where session.activationState != .activated { try? await Task.sleep(for: .milliseconds(100)) }
            working = false
            guard session.activationState == .activated else { return show("Not saved. Open Mina again.", .failure) }
            if babyID == nil { apply(session.receivedApplicationContext) }
            deliver(action, milliliters: milliliters, at: at, through: session)
        }
    }

    private func deliver(_ action: String, milliliters: Double?, at: Date, through session: WCSession) {
        guard let babyID, UUID(uuidString: babyID) != nil else { return show("Choose your baby in Mina on iPhone", .failure) }
        let id = UUID().uuidString
        var tap: [String: Any] = ["action": phone.action(action), "babyID": babyID, "id": id, "at": at.timeIntervalSince1970]
        if action == "bottle", let ml = milliliters ?? bottleML { tap["ml"] = ml }
        // Behind taps that are still queued, this one has to queue as well: sent
        // at once, "awake" would reach the phone before its "asleep".
        guard session.isReachable, session.outstandingUserInfoTransfers.isEmpty else { return queue(tap) }
        working = true
        unanswered = id
        session.sendMessage(tap, replyHandler: { reply in
            Task { @MainActor in
                guard self.unanswered == id else { return }
                self.unanswered = nil
                self.working = false
                self.show(reply["message"] as? String ?? "Done", reply["ok"] as? Bool == false ? .failure : .success)
            }
        }, errorHandler: { _ in
            Task { @MainActor in self.giveUp(on: tap, id: id) }
        })
        // Nobody says how long an error can take, and until then no button works.
        Task {
            try? await Task.sleep(for: .seconds(10))
            giveUp(on: tap, id: id)
        }
    }

    /// The phone may have logged it and only the reply got lost. The same id goes
    /// again, and the phone skips a tap it already has.
    private func giveUp(on tap: [String: Any], id: String) {
        guard unanswered == id else { return }
        unanswered = nil
        if phone.takesQueuedTaps { return queue(tap) }
        working = false
        show("No answer. Check Mina on your iPhone.", .failure)
    }

    /// Has the phone say how things are now. It does by itself when the log
    /// changes, but not while it was out of reach or locked after a restart.
    func ask() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable, !phone.is111 else { return }
        session.sendMessage(["action": "status"], replyHandler: { _ in }, errorHandler: { _ in })
    }

    func asOf(at date: Date) -> String? { phone.asOf(at: date) }

    /// watchOS keeps the tap, even past a restart, until the phone is back.
    private func queue(_ tap: [String: Any]) {
        guard phone.takesQueuedTaps else { return show("Not saved. Open Mina on your iPhone.", .failure) }
        WCSession.default.transferUserInfo(tap)
        applyPending(tap)
        waiting = true
        show(queuedMessage, .success)
        // There's no reply to wait for, so hold the buttons against a double tap.
        working = true
        Task { try? await Task.sleep(for: .seconds(1.5)); working = false }
    }

    private func show(_ text: String, _ haptic: WKHapticType) {
        message = text
        WKInterfaceDevice.current().play(haptic)
        // The words take the place of others at the top, where VoiceOver isn't.
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            AccessibilityNotification.Announcement(text).post()
        }
        clearing?.cancel()
        clearing = Task {
            // A failure is longer to read, and has to be seen.
            guard (try? await Task.sleep(for: .seconds(haptic == .failure ? 60 : 8))) != nil else { return }
            message = ""
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in self.apply(context); self.ask() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.ask() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.apply(applicationContext) }
    }

    /// The phone has a queued tap. It may have nothing new to say after one, a
    /// diaper changes nothing shown here, so don't wait for that.
    ///
    /// Or watchOS gave up on it, and has forgotten it. This parent was told "Saved".
    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        let failed = error == nil ? nil : userInfoTransfer.userInfo
        Task { @MainActor in
            if let failed {
                if let again = WatchPhone.again(failed) { WCSession.default.transferUserInfo(again) } else {
                    self.show("A tap wasn't saved. Look on your iPhone.", .failure)
                }
            }
            self.waiting = !WCSession.default.outstandingUserInfoTransfers.isEmpty
        }
    }

    private func apply(_ value: [String: Any]) {
        phone = WatchPhone(status: value)
        babyID = value["babyID"] as? String
        babyName = value["babyName"] as? String ?? babyName
        lastFeedTitle = value["lastFeedTitle"] as? String ?? lastFeedTitle
        lastFeed = (value["lastFeed"] as? Double).map(Date.init(timeIntervalSince1970:))
        sleepingSince = (value["sleepingSince"] as? Double).map(Date.init(timeIntervalSince1970:))
        bottleTitle = value["bottleTitle"] as? String ?? bottleTitle
        bottleML = value["lastBottleML"] as? Double ?? bottleML
        viewOnly = value["viewOnly"] as? Bool ?? false
        notSaved = value["notSaved"] as? Bool ?? false
        guard WCSession.default.activationState == .activated else { return }
        let queued = WCSession.default.outstandingUserInfoTransfers.map(\.userInfo)
        waiting = !queued.isEmpty
        // The last tap the phone took, and any before it, are in its status
        // already. Shown again on top, they would hide what happened since.
        let taken = queued.first { $0["id"] as? String == value["lastTap"] as? String }?["at"] as? Double ?? 0
        for tap in queued where tap["at"] as? Double ?? 0 > taken { applyPending(tap) }
    }

    /// The phone's rule for a nap nobody ended, `Logbook.forgottenAfter`.
    nonisolated static func isForgotten(_ since: Date, at date: Date) -> Bool { date.timeIntervalSince(since) > 86_400 }

    /// Shows a queued tap as if the phone had it, so a nap started out of reach
    /// can be ended from here too.
    private func applyPending(_ tap: [String: Any]) {
        guard tap["babyID"] as? String == babyID, let seconds = tap["at"] as? Double else { return }
        let at = Date(timeIntervalSince1970: seconds)
        switch tap["action"] as? String {
        case "bottle" where at > lastFeed ?? .distantPast:
            lastFeed = at
            let amount = (tap["ml"] as? Double).flatMap(phone.title(ml:)) ?? bottleTitle
            lastFeedTitle = amount.isEmpty ? "Bottle" : "Bottle · \(amount)"
        case "asleep":
            if let since = sleepingSince, !Self.isForgotten(since, at: at) { return }
            sleepingSince = at
        case "awake": sleepingSince = nil
        default: break
        }
    }
}

private struct WatchHome: View {
    @EnvironmentObject private var model: WatchModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.redactionReasons) private var redactionReasons
    /// The buttons, a moment ago.
    @State private var haveMoved = false

    var body: some View {
        NavigationStack {
            // Redrawn each minute, so a nap nobody ended stops counting after a day,
            // as on the phone, without the phone having to say so.
            TimelineView(.everyMinute) { timeline in
                home(sleepingSince: model.sleepingSince.flatMap { WatchModel.isForgotten($0, at: timeline.date) ? nil : $0 }, asOf: model.asOf(at: timeline.date))
            }
            // Beside the clock, where a long name takes no room from the buttons. A title
            // can't be marked as private, so on a lowered wrist there is none.
            .navigationTitle(redactionReasons.contains(.privacy) ? "" : model.babyName)
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $model.isPicking) {
            if let usual = model.phone.usual {
                BottleAmount(amounts: model.phone.amounts, picked: usual) { amount in
                    model.isPicking = false
                    model.send("bottle", milliliters: amount.milliliters)
                }
            }
        }
        .task(id: scenePhase) {
            while scenePhase == .active, !Task.isCancelled {
                model.ask()
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    /// While the wrist is down the screen stays on, for anyone to read. Her name, her feeds
    /// and her sleep are hidden then, as in a timer on the Lock Screen. A tap that wasn't
    /// saved isn't: it has to be seen.
    ///
    /// On the smallest watch 156 points are left under the clock. The last feed takes 35 of
    /// them and a row of buttons 45, so both rows are there without scrolling.
    private func home(sleepingSince: Date?, asOf: String?) -> some View {
        ScrollView {
            VStack(spacing: 6) {
                VStack(spacing: 1) {
                    if let sleepingSince {
                        Label { Text("Asleep ") + Text(sleepingSince, style: .timer).monospacedDigit() } icon: { Image(systemName: "moon.zzz.fill").foregroundStyle(.indigo) }
                            .oneLine().privacySensitive()
                    }
                    news(asOf: asOf)
                }
                if !model.viewOnly {
                    buttons(isAsleep: sleepingSince != nil).allowsHitTesting(!haveMoved)
                } else if model.message.isEmpty {
                    Text(model.notSaved ? "Your last tap isn't saved. You can only view this log." : "You can only view this log.")
                        .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if model.waiting, model.message.isEmpty { Text(model.queuedMessage).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            }
        }
        // Her partner may have ended the nap this moment, and a thumb on its way to the
        // bottle would land on another button.
        .onChange(of: sleepingSince == nil) {
            haveMoved = true
            Task {
                try? await Task.sleep(for: .seconds(0.7))
                haveMoved = false
            }
        }
    }

    /// The last feed, and in its place the answer to a tap: under the buttons it was off the
    /// bottom of a small watch. The feed goes on taking its two lines, so the buttons don't
    /// move under a thumb.
    private func news(asOf: String?) -> some View {
        let isShown = model.message.isEmpty && !model.working
        return ZStack {
            VStack(spacing: 1) {
                Text(model.lastFeedTitle).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                if let lastFeed = model.lastFeed { (Text(lastFeed, style: .relative) + Text(" ago")).font(.caption2).foregroundStyle(.secondary) }
                // Away from the phone, all of this is how things were.
                if let asOf { Text(asOf).font(.caption2).foregroundStyle(.orange).oneLine() }
            }
            .frame(minHeight: 35)
            .privacySensitive()
            .accessibilityElement(children: .combine)
            .accessibilityHidden(!isShown)
            .opacity(isShown ? 1 : 0)
            .overlay { if model.message.isEmpty, model.working { ProgressView() } }
            if !model.message.isEmpty { Text(model.message).font(.caption).multilineTextAlignment(.center) }
        }
    }

    private func buttons(isAsleep: Bool) -> some View {
        VStack(spacing: 6) {
            if isAsleep {
                Button { model.send("awake") } label: { Label("Woke up", systemImage: "sun.max.fill").oneLine().privacySensitive() }
                    .buttonStyle(.borderedProminent).tint(.indigo)
            }
            Button { model.send("bottle") } label: {
                // Blurred as a whole, nobody could tell what it does.
                Label(model.bottleTitle.isEmpty || redactionReasons.contains(.privacy) ? "Bottle" : "Bottle · \(model.bottleTitle)", systemImage: "waterbottle.fill").oneLine()
            }
            .accessibilityLabel(model.bottleTitle.isEmpty ? "Log a bottle" : "Log a bottle, \(model.bottleTitle)")
            HStack {
                Button { model.send("pee") } label: { Image(systemName: "drop.fill") }.tint(.green).accessibilityLabel("Log pee")
                Button { model.send("poop") } label: { Image(systemName: "drop.circle.fill") }.tint(.brown).accessibilityLabel("Log poop")
                if !isAsleep { Button { model.send("asleep") } label: { Image(systemName: "moon.zzz.fill") }.tint(.indigo).accessibilityLabel("Start sleep") }
            }
            if !model.phone.amounts.isEmpty { Button { model.isPicking = true } label: { Text("Other amount").oneLine() } }
        }
        .disabled(model.working)
    }
}

/// Another amount than the usual, with the crown. Not on the bottle button itself: a sleeve
/// that brushes the crown would change what one tap logs.
private struct BottleAmount: View {
    /// As they were when this opened. The list goes by the last bottle, and that may change.
    @State var amounts: [WatchPhone.Amount]
    @State var picked: WatchPhone.Amount
    let log: (WatchPhone.Amount) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Picker("Amount", selection: $picked) {
                ForEach(amounts, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            Button { log(picked) } label: { Label("Log \(picked.title)", systemImage: "waterbottle.fill").oneLine() }
        }
    }
}

private extension View {
    /// Smaller rather than on a second line, which would push a button off the screen.
    func oneLine() -> some View { lineLimit(1).minimumScaleFactor(0.6) }
}

// MARK: - Pictures

private extension View {
    /// See `Pose`.
    func asPosed() -> some View {
        #if DEBUG
        return Group {
            if Pose.has("-dimmed") {
                environment(\.redactionReasons, .privacy).environment(\.isLuminanceReduced, true)
            } else if Pose.has("-largest") {
                dynamicTypeSize(.accessibility3)
            } else {
                self
            }
        }
        #else
        return self
        #endif
    }
}

#if DEBUG
/// Launch arguments of the Debug build, for scripts/watch-pictures.py: `-state asleep`
/// shows what the watch shows then, without a phone; with `-dimmed` as on a lowered
/// wrist, with `-largest` in the largest text.
private enum Pose {
    static func has(_ argument: String) -> Bool { ProcessInfo.processInfo.arguments.contains(argument) }

    static var state: String? {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-state").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }
}

private extension WatchModel {
    /// Out of the same words from the phone as ever, `Logbook.watchStatus`.
    func pose(_ state: String) {
        let now = Date.now.timeIntervalSince1970
        var status: [String: Any] = ["babyID": UUID().uuidString, "babyName": "Mina", "lastFeedTitle": "Bottle · 4.25 oz", "lastFeed": now - 80 * 60, "bottleTitle": "4.25 oz", "lastBottleML": 4.25 * 29.5735, "unit": "ounces", "asOf": now]
        switch state {
        case "asleep": status["sleepingSince"] = now - 45 * 60
        case "nursing": (status["lastFeedTitle"], status["lastFeed"]) = ("Nursing · right", now - 14 * 60)
        case "nothing": (status["lastFeedTitle"], status["lastFeed"]) = ("No feeds yet", nil)
        case "two": status.merge(["babyName": "Alexandra-Rose", "lastFeedTitle": "Nursed · right · 1h 14m", "bottleTitle": "180 ml", "lastBottleML": 180.0, "unit": "milliliters", "sleepingSince": now - 3 * 3600]) { $1 }
        case "old": status.merge(["lastFeed": now - 27 * 3600, "asOf": now - 26 * 3600]) { $1 }
        case "viewonly": status.merge(["viewOnly": true, "notSaved": true]) { $1 }
        case "setup": status = [:]
        default: break
        }
        apply(status)
        switch state {
        case "amount": isPicking = true
        case "sending": working = true
        case "queued": (waiting, message) = (true, queuedMessage)
        case "failed": message = "A tap wasn't saved. Look on your iPhone."
        default: break
        }
    }
}
#endif
