#if canImport(WatchConnectivity)
import CoreData
import Foundation
import UIKit
import WatchConnectivity

/// Relays four glanceable Watch actions through the phone, where the shared
/// Core Data + CloudKit stack and every after-save hook already live, and keeps
/// the watch showing what the log says.
@MainActor
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()
    private static let handledKey = "watch.handledTaps"
    private static let keptKey = "watch.keptTaps"

    /// Taps are logged one at a time in the order they were made: a queued
    /// "asleep" and "awake" arrive together.
    private nonisolated let taps = SerialTasks()
    /// Taps from the watch's queue that couldn't be saved yet. watchOS hands
    /// each one over once, so this phone then has the only copy.
    private var kept: [[String: Any]] = []
    private let changes = Throttle(interval: 1)
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard WCSession.isSupported(), observers.isEmpty else { return }
        // Every save, not only new entries: waking up, an edited feed and a new
        // bottle size all change what the watch should show. Each is also a
        // sign that the log works again, so taps still waiting get another try.
        for name in [Notification.Name.NSManagedObjectContextDidSave, UserDefaults.didChangeNotification, UIApplication.didBecomeActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [changes] _ in
                changes.call { Task { @MainActor in WatchBridge.shared.refresh(); WatchBridge.shared.retryKept() } }
            })
        }
        retryKept()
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
        taps.enqueue { await self.take(userInfo) }
    }

    /// The watch is waiting for the answer and shows it, so a tap that fails
    /// here isn't kept: the parent sees that and taps again.
    func receive(_ message: [String: Any], logbook: Logbook = .shared) async -> [String: Any] {
        defer { refresh() }
        guard let tap = WatchTap(message) else {
            return ["ok": false, "message": LogbookError.notSetUp.localizedDescription]
        }
        do {
            if let error = await logKept(logbook: logbook)[tap.babyID] { throw error }
            return ["ok": true, "message": try await log(tap, logbook: logbook)]
        } catch {
            NSLog("watch tap: \(error)")
            return ["ok": false, "message": error.localizedDescription]
        }
    }

    /// Nobody is waiting for this one, so it stays here until it is saved.
    func take(_ message: [String: Any], logbook: Logbook = .shared) async {
        kept.append(message)
        await logKept(logbook: logbook)
        refresh()
    }

    private func retryKept() {
        guard !kept.isEmpty || Prefs.defaults.object(forKey: Self.keptKey) != nil else { return }
        taps.enqueue { await self.logKept() }
    }

    /// Logs the kept taps in the order they were made and returns why it had to
    /// stop, per baby. One that fails holds back that baby's later ones: "awake"
    /// logged ahead of its "asleep" would leave a nap running.
    @discardableResult
    func logKept(logbook: Logbook = .shared) async -> [UUID: Error] {
        saveKept()
        var failed: [UUID: Error] = [:]
        for tap in kept.compactMap({ WatchTap($0) }) where failed[tap.babyID] == nil {
            do { _ = try await log(tap, logbook: logbook) } catch {
                NSLog("watch tap kept: \(error)")
                failed[tap.babyID] = error
            }
        }
        saveKept()
        return failed
    }

    /// Before the first unlock after a restart nothing can be written, so what
    /// is stored and what is in memory can each hold a tap the other lacks.
    private func saveKept() {
        let stored = Prefs.defaults.array(forKey: Self.keptKey) as? [[String: Any]] ?? []
        kept = WatchTap.waiting(stored + kept, handled: handled)
        // Every write wakes the observer that retries; writing the same taps
        // back would have it retry without end.
        guard !NSArray(array: stored).isEqual(to: kept) else { return }
        Prefs.defaults.set(kept.isEmpty ? nil : kept, forKey: Self.keptKey)
    }

    private var handled: [String] { Prefs.defaults.stringArray(forKey: Self.handledKey) ?? [] }

    private func log(_ tap: WatchTap, logbook: Logbook) async throws -> String {
        if let id = tap.id, handled.contains(id.uuidString) { return "Already logged" }
        let text = try await perform(tap.action, babyID: tap.babyID, at: tap.at, milliliters: tap.milliliters, id: tap.id, logbook: logbook)
        if let id = tap.id { Prefs.defaults.set(WatchTap.remembering(id, in: handled), forKey: Self.handledKey) }
        await FeedAlerts.settle()
        return text
    }

    /// `id` becomes the entry's own, so a tap saved just before the app was
    /// stopped, and not yet marked as handled, isn't logged a second time.
    func perform(_ action: String, babyID: UUID, at date: Date = .now, milliliters: Double? = nil, id: UUID? = nil, logbook: Logbook = .shared) async throws -> String {
        try await logbook.perform(babyID: babyID) { context, baby in
            func add(_ draft: EntryDraft, _ reply: String) throws -> String {
                if let id, try logbook.hasEntry(id, in: context) { return "Already logged" }
                let entry = try logbook.add(draft, to: baby, in: context, save: false)
                entry.id = id ?? entry.id
                try Logbook.commit(context)
                logbook.didChangeEntries(for: baby, in: context, feedChanged: draft.kind.isFeed)
                return reply
            }
            switch action {
            case "bottle":
                var draft = EntryDraft(kind: .bottle, startedAt: date)
                draft.amountML = milliliters ?? Prefs.lastBottleML
                return try add(draft, "Logged \(Prefs.unit.format(ml: draft.amountML))")
            case "pee", "poop":
                var draft = EntryDraft(kind: .diaper, startedAt: date)
                draft.diaper = action == "pee" ? .wet : .dirty
                return try add(draft, action == "pee" ? "Logged pee" : "Logged poop")
            // The watch says which way it meant, like the Control Center toggle:
            // flipping whatever is saved would start a sleep when the partner
            // has already marked her awake.
            case "asleep":
                // One still open behind a newer nap isn't going; it says nothing about this tap.
                let naps = logbook.entries(for: baby, from: date.addingTimeInterval(-86_400), in: context).filter { $0.kind == .sleep && $0.endedAt != nil }
                if naps.contains(where: { WatchTap.isSameNap(tappedAt: date, napStart: $0.startedAt ?? .distantPast, napEnd: $0.endedAt) }) {
                    return "Already logged"
                }
                // Its "awake" can get here first, sent live while this one was
                // still in the watch's queue. The nap is over, then.
                if id != nil, let woke = WatchTap.wake(after: date, for: babyID) {
                    let next = logbook.entries(for: baby, from: date.addingTimeInterval(1), to: woke, in: context).last { $0.kind == .sleep }?.startedAt
                    var draft = EntryDraft(kind: .sleep, startedAt: date)
                    draft.endedAt = next ?? woke
                    return try add(draft, "Logged sleep")
                }
                // She woke from this one and has gone down again since. It goes
                // in behind the nap that is running, for its "awake" to end.
                if let later = logbook.ongoingSleep(for: baby, in: context)?.startedAt, !WatchTap.isSameNap(tappedAt: date, napStart: later, napEnd: nil) {
                    return try add(EntryDraft(kind: .sleep, startedAt: date), "Logged sleep")
                }
                return try logbook.startSleep(for: baby, at: date, in: context).wasAsleep ? "Already asleep" : "Started sleep"
            case "awake":
                // A nap that began after the tap isn't the one it ended.
                let latest = date.addingTimeInterval(60)
                if let sleep = logbook.ongoingSleep(for: baby, in: context), (sleep.startedAt ?? date) <= latest {
                    try logbook.endSleep(for: baby, at: date, in: context)
                    return "Marked awake"
                }
                // A pair that waited can arrive after a newer nap was logged.
                // Its "asleep" is then open behind that one; this ends it.
                guard let earlier = logbook.entries(for: baby, from: date.addingTimeInterval(-86_400), to: latest, in: context).first(where: \.isOngoingSleep) else {
                    if id != nil { WatchTap.rememberWake(at: date, for: babyID) }
                    return "Already awake"
                }
                earlier.endedAt = max(date, earlier.startedAt ?? date)
                try Logbook.commit(context)
                logbook.didChangeEntries(for: baby, in: context, feedChanged: false)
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

private extension Logbook {
    func hasEntry(_ id: UUID, in context: NSManagedObjectContext) throws -> Bool {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "id IN %@", [id])
        request.fetchLimit = 1
        return try !context.fetch(request).isEmpty
    }
}

#endif
