#if canImport(WatchConnectivity)
import CoreData
import Foundation
import WatchConnectivity

/// Relays four glanceable Watch actions through the phone, where the shared
/// Core Data + CloudKit stack and every after-save hook already live, and keeps
/// the watch showing what the log says.
@MainActor
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()
    private static let handledKey = "watch.handledTaps"

    /// Taps are logged one at a time in the order they were made: a queued
    /// "asleep" and "awake" arrive together.
    private nonisolated let taps = SerialTasks()
    private let changes = Throttle(interval: 1)
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard WCSession.isSupported(), observers.isEmpty else { return }
        // Every save, not only new entries: waking up, an edited feed and a new
        // bottle size all change what the watch should show.
        for name in [Notification.Name.NSManagedObjectContextDidSave, UserDefaults.didChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [changes] _ in
                changes.call { Task { @MainActor in WatchBridge.shared.refresh() } }
            })
        }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func refresh(for baby: Baby? = nil, in suppliedContext: NSManagedObjectContext? = nil) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let context = suppliedContext ?? PersistenceController.shared.container.viewContext
        let babyID = baby?.objectID
        context.perform {
            let requestedBaby: Baby? = babyID.flatMap { id in
                (try? context.existingObject(with: id)) as? Baby
            }
            guard let baby = requestedBaby ?? Logbook.shared.currentBaby(in: context) else { return }
            let last = Logbook.shared.lastFeed(for: baby, in: context)
            let sleep = Logbook.shared.currentSleep(for: baby, in: context)
            var payload: [String: Any] = [
                "babyID": baby.id?.uuidString ?? "",
                "babyName": baby.displayName,
                "lastFeedTitle": last?.surfaceTitle(unit: Prefs.unit, now: .now, timed: false) ?? "No feeds yet",
                "lastBottleML": Prefs.lastBottleML,
                "bottleTitle": Prefs.unit.format(ml: Prefs.lastBottleML),
                "unit": Prefs.unit.rawValue,
            ]
            if let date = last?.startedAt { payload["lastFeed"] = date.timeIntervalSince1970 }
            if let date = sleep?.startedAt { payload["sleepingSince"] = date.timeIntervalSince1970 }
            try? WCSession.default.updateApplicationContext(payload)
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor in self.refresh() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        taps.enqueue { replyHandler(await self.receive(message)) }
    }

    /// Taps made while the phone was out of reach, or whose reply never came.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        taps.enqueue { _ = await self.receive(userInfo) }
    }

    private func receive(_ message: [String: Any]) async -> [String: Any] {
        defer { refresh() }
        guard let tap = WatchTap(message) else {
            return ["ok": false, "message": LogbookError.notSetUp.localizedDescription]
        }
        let handled = Prefs.defaults.stringArray(forKey: Self.handledKey) ?? []
        if let id = tap.id, handled.contains(id.uuidString) { return ["ok": true, "message": "Already logged"] }
        do {
            let text = try await perform(tap.action, babyID: tap.babyID, at: tap.at, milliliters: tap.milliliters)
            if let id = tap.id { Prefs.defaults.set(WatchTap.remembering(id, in: handled), forKey: Self.handledKey) }
            await FeedAlerts.settle()
            return ["ok": true, "message": text]
        } catch {
            NSLog("watch tap: \(error)")
            return ["ok": false, "message": error.localizedDescription]
        }
    }

    func perform(_ action: String, babyID: UUID, at date: Date = .now, milliliters: Double? = nil, logbook: Logbook = .shared) async throws -> String {
        try await logbook.perform(babyID: babyID) { context, baby in
            switch action {
            case "bottle":
                var draft = EntryDraft(kind: .bottle, startedAt: date)
                draft.amountML = milliliters ?? Prefs.lastBottleML
                try logbook.add(draft, to: baby, in: context)
                return "Logged \(Prefs.unit.format(ml: draft.amountML))"
            case "pee", "poop":
                var draft = EntryDraft(kind: .diaper, startedAt: date)
                draft.diaper = action == "pee" ? .wet : .dirty
                try logbook.add(draft, to: baby, in: context)
                return action == "pee" ? "Logged pee" : "Logged poop"
            // The watch says which way it meant, like the Control Center toggle:
            // flipping whatever is saved would start a sleep when the partner
            // has already marked her awake.
            case "asleep":
                // One still open behind a newer nap isn't going; it says nothing about this tap.
                let naps = logbook.entries(for: baby, from: date.addingTimeInterval(-86_400), in: context).filter { $0.kind == .sleep && $0.endedAt != nil }
                if naps.contains(where: { WatchTap.isSameNap(tappedAt: date, napStart: $0.startedAt ?? .distantPast, napEnd: $0.endedAt) }) {
                    return "Already logged"
                }
                return try logbook.startSleep(for: baby, at: date, in: context).wasAsleep ? "Already asleep" : "Started sleep"
            case "awake":
                // A nap that began after the tap isn't the one it ended.
                guard let sleep = logbook.ongoingSleep(for: baby, in: context), (sleep.startedAt ?? date) <= date.addingTimeInterval(60) else { return "Already awake" }
                try logbook.endSleep(for: baby, at: date, in: context)
                return "Marked awake"
            case "sleep":   // the 1.1.1 watch app's toggle
                guard try logbook.startSleep(for: baby, at: date, in: context).wasAsleep else { return "Started sleep" }
                try logbook.endSleep(for: baby, at: date, in: context)
                return "Marked awake"
            default:
                return "Unknown action"
            }
        }
    }
}

#endif
