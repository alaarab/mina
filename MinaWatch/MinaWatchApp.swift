import SwiftUI
import AppIntents
import WatchConnectivity
import WatchKit

@main
struct MinaWatchApp: App {
    @StateObject private var model = WatchModel()

    var body: some Scene {
        WindowGroup { WatchHome().environmentObject(model) }
    }
}

@MainActor
final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published var babyName = "Mina"
    @Published var lastFeedTitle = "Open Mina on iPhone"
    @Published var lastFeed: Date?
    @Published var sleepingSince: Date?
    @Published var message = ""
    @Published var working = false
    /// "4 oz": what the bottle button logs. Empty until the phone has said.
    @Published var bottleTitle = ""
    private var bottleML: Double?
    private var babyID: String?
    private static let queuedMessage = "Saved. Logs when your iPhone is near."

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        apply(WCSession.default.receivedApplicationContext)
    }

    /// Every tap carries its own id, the time it was made and the amount on the
    /// button, so the phone logs it once, at the right time, however late it
    /// arrives.
    func send(_ action: String) {
        guard !working else { return }
        guard let babyID, UUID(uuidString: babyID) != nil else { return show("Choose your baby in Mina on iPhone", .failure) }
        let session = WCSession.default
        guard session.activationState == .activated else { return show("Still connecting. Try again.", .failure) }
        var tap: [String: Any] = ["action": action, "babyID": babyID, "id": UUID().uuidString, "at": Date.now.timeIntervalSince1970]
        if action == "bottle", let bottleML { tap["ml"] = bottleML }
        // Behind taps that are still queued, this one has to queue as well: sent
        // at once, "awake" would reach the phone before its "asleep".
        guard session.isReachable, session.outstandingUserInfoTransfers.isEmpty else { return queue(tap) }
        working = true
        session.sendMessage(tap, replyHandler: { reply in
            Task { @MainActor in
                self.working = false
                self.show(reply["message"] as? String ?? "Done", reply["ok"] as? Bool == false ? .failure : .success)
            }
        }, errorHandler: { _ in
            // The phone may have logged it and only the reply got lost. The same
            // id goes again, and the phone skips a tap it already has.
            Task { @MainActor in self.queue(tap) }
        })
    }

    /// watchOS keeps the tap, even past a restart, until the phone is back.
    private func queue(_ tap: [String: Any]) {
        WCSession.default.transferUserInfo(tap)
        applyPending(tap)
        show(Self.queuedMessage, .success)
        // There's no reply to wait for, so hold the buttons against a double tap.
        working = true
        Task { try? await Task.sleep(for: .seconds(1.5)); working = false }
    }

    private func show(_ text: String, _ haptic: WKHapticType) {
        message = text
        WKInterfaceDevice.current().play(haptic)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        Task { @MainActor in self.apply(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in self.apply(applicationContext) }
    }

    private func apply(_ value: [String: Any]) {
        babyID = value["babyID"] as? String
        babyName = value["babyName"] as? String ?? babyName
        lastFeedTitle = value["lastFeedTitle"] as? String ?? lastFeedTitle
        lastFeed = (value["lastFeed"] as? Double).map(Date.init(timeIntervalSince1970:))
        sleepingSince = (value["sleepingSince"] as? Double).map(Date.init(timeIntervalSince1970:))
        bottleTitle = value["bottleTitle"] as? String ?? bottleTitle
        bottleML = value["lastBottleML"] as? Double ?? bottleML
        guard WCSession.default.activationState == .activated else { return }
        let waiting = WCSession.default.outstandingUserInfoTransfers
        if waiting.isEmpty, message == Self.queuedMessage { message = "" }
        for transfer in waiting { applyPending(transfer.userInfo) }
    }

    /// Shows a queued tap as if the phone had it, so a nap started out of reach
    /// can be ended from here too.
    private func applyPending(_ tap: [String: Any]) {
        guard tap["babyID"] as? String == babyID, let seconds = tap["at"] as? Double else { return }
        let at = Date(timeIntervalSince1970: seconds)
        switch tap["action"] as? String {
        case "bottle" where at > lastFeed ?? .distantPast:
            lastFeed = at
            lastFeedTitle = bottleTitle.isEmpty ? "Bottle" : "Bottle · \(bottleTitle)"
        case "asleep": sleepingSince = sleepingSince ?? at
        case "awake": sleepingSince = nil
        default: break
        }
    }
}

private struct WatchHome: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text(model.babyName).font(.headline)
                if let sleepingSince = model.sleepingSince {
                    Label { Text(sleepingSince, style: .timer).monospacedDigit() } icon: { Image(systemName: "moon.zzz.fill") }
                        .foregroundStyle(.indigo)
                }
                VStack(spacing: 2) {
                    Text(model.lastFeedTitle).font(.caption).multilineTextAlignment(.center)
                    if let lastFeed = model.lastFeed { (Text(lastFeed, style: .relative) + Text(" ago")).font(.caption2).foregroundStyle(.secondary) }
                }
                Button { model.send("bottle") } label: {
                    Label(model.bottleTitle.isEmpty ? "Bottle" : "Bottle · \(model.bottleTitle)", systemImage: "waterbottle.fill")
                }
                .disabled(model.working)
                HStack {
                    Button { model.send("pee") } label: { Image(systemName: "drop.fill") }.tint(.green).accessibilityLabel("Log pee")
                    Button { model.send("poop") } label: { Image(systemName: "drop.circle.fill") }.tint(.brown).accessibilityLabel("Log poop")
                    Button { model.send(model.sleepingSince == nil ? "asleep" : "awake") } label: { Image(systemName: model.sleepingSince == nil ? "moon.zzz.fill" : "sun.max.fill") }.tint(.indigo)
                        .accessibilityLabel(model.sleepingSince == nil ? "Start sleep" : "End sleep")
                }
                .disabled(model.working)
                if model.working { ProgressView() }
                if !model.message.isEmpty { Text(model.message).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            }
        }
    }
}
