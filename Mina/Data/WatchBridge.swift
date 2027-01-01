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

    /// Taps are logged one at a time in the order they were made: a queued
    /// "asleep" and "awake" arrive together.
    private nonisolated let taps = SerialTasks()
    private nonisolated let statuses = SerialTasks()
    private nonisolated let kept = KeptTaps()
    private nonisolated let awake = BackgroundTime("Logging a tap from the watch")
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

    /// Off the screen's thread: this follows every save and every setting that is
    /// written, and looks through all of her entries three times. One at a time,
    /// or the older of two could be sent last.
    func refresh(for baby: Baby? = nil) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let babyID = baby?.objectID
        statuses.enqueue { [kept] in
            let context = PersistenceController.shared.newBackgroundContext()
            await context.perform {
                let requestedBaby: Baby? = babyID.flatMap { id in
                    (try? context.existingObject(with: id)) as? Baby
                }
                let baby = requestedBaby ?? Logbook.shared.currentBaby(in: context)
                // A log that can't be opened yet still has its baby. The watch goes on
                // showing her, not the one whose log did open.
                guard baby != nil || PersistenceController.shared.loadError == nil, Logbook.shared.knowsWhichBaby(in: context) else { return }
                let waiting = kept.isEmpty ? [] : kept.update(handled: Self.handled)
                try? WCSession.default.updateApplicationContext(Logbook.shared.watchStatus(for: baby, in: context, kept: waiting))
            }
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
        kept.update(adding: userInfo, handled: Self.handled)
        awake.begin()
        awake.claim()
        taps.enqueue {
            await self.logKept()
            await self.refresh()
            self.statuses.enqueue { self.awake.end() }
        }
    }

    /// The watch is waiting for the answer and shows it, so a tap that fails
    /// here isn't kept: the parent sees that and taps again.
    func receive(_ message: [String: Any], logbook: Logbook = .shared) async -> [String: Any] {
        defer { refresh() }
        // The watch was opened and wants to know how things are. `refresh` says so.
        if message["action"] as? String == "status" { return ["ok": true] }
        guard let tap = WatchTap(message) else {
            return ["ok": false, "message": LogbookError.notSetUp.localizedDescription]
        }
        do {
            if let error = await logKept(logbook: logbook, incoming: tap)[tap.babyID] { throw error }
            return ["ok": true, "message": try await log(tap, logbook: logbook)]
        } catch {
            NSLog("watch tap: \(error)")
            // "Set up your baby first" is wrong when the log only isn't open yet.
            return ["ok": false, "message": LogNotOpenError.instead(of: error, logOpened: logbook.persistence.loadError == nil).localizedDescription]
        }
    }

    /// Nobody is waiting for this one, so it stays here until it is saved.
    func take(_ message: [String: Any], logbook: Logbook = .shared) async {
        kept.update(adding: message, handled: Self.handled)
        await logKept(logbook: logbook)
        refresh()
    }

    private func retryKept() {
        guard !kept.isEmpty else { return }
        taps.enqueue { await self.logKept() }
    }

    private struct WaitingForWake: Error {}

    /// Logs the kept taps in the order they were made and returns why it had to
    /// stop, per baby. One that fails holds back that baby's later ones: "awake"
    /// logged ahead of its "asleep" would leave a nap running.
    @discardableResult
    func logKept(logbook: Logbook = .shared, incoming: WatchTap? = nil) async -> [UUID: Error] {
        var failed: [UUID: Error] = [:]
        var saved: [String] = []
        let waiting = kept.update(handled: Self.handled).compactMap { WatchTap($0) }
        for (index, tap) in waiting.enumerated() where failed[tap.babyID] == nil {
            var wake: Date?
            if tap.action == "asleep" {
                let next = waiting.dropFirst(index + 1).first {
                    $0.babyID == tap.babyID && ($0.action == "awake" || $0.action == "asleep")
                } ?? incoming
                if let next, next.action == "awake", next.babyID == tap.babyID, next.at > tap.at {
                    wake = next.at
                }
            }
            do {
                _ = try await log(tap, logbook: logbook, queued: true, wake: wake)
                if let id = tap.id { saved.append(id.uuidString) }
            } catch is WaitingForWake {
                continue
            } catch {
                NSLog("watch tap kept: \(error)")
                failed[tap.babyID] = error
            }
        }
        // A long backlog can outgrow the last 50 remembered IDs.
        kept.update(handled: Self.handled + saved)
        return failed
    }

    private nonisolated static var handled: [String] { WatchTap.handled }

    private func log(_ tap: WatchTap, logbook: Logbook, queued: Bool = false, wake: Date? = nil) async throws -> String {
        if let id = tap.id, Self.handled.contains(id.uuidString) { return "Already logged" }
        let text = try await perform(tap.action, babyID: tap.babyID, at: tap.at, milliliters: tap.milliliters, id: tap.id, logbook: logbook, queued: queued, wake: wake)
        if let id = tap.id { Prefs.defaults.set(WatchTap.remembering(id, in: Self.handled), forKey: WatchTap.handledKey) }
        await FeedAlerts.settle()
        return text
    }

    /// `id` becomes the entry's own, so a tap saved just before the app was
    /// stopped, and not yet marked as handled, isn't logged a second time.
    func perform(_ action: String, babyID: UUID, at date: Date = .now, milliliters: Double? = nil, id: UUID? = nil, logbook: Logbook = .shared, queued: Bool = false, wake: Date? = nil) async throws -> String {
        try await logbook.perform(babyID: babyID) { context, baby in
            func add(_ draft: EntryDraft, _ reply: String) throws -> String {
                if let id, try logbook.hasEntry(id, in: context) { return "Already logged" }
                let entry = try logbook.add(draft, to: baby, in: context, save: false)
                entry.id = id ?? entry.id
                try Logbook.commit(context)
                Logbook.rememberForUndo(entry)
                Logbook.loggedHere?(entry, context)
                logbook.didChangeEntries(for: baby, in: context, feedChanged: draft.kind.isFeed)
                return reply
            }
            func close(_ sleep: LogEntry, at end: Date) throws {
                try logbook.requireWriteAccess(to: baby)
                sleep.endedAt = end
                try Logbook.commit(context)
                logbook.didChangeEntries(for: baby, in: context, feedChanged: false)
            }
            switch action {
            case "bottle":
                var draft = EntryDraft(kind: .bottle, startedAt: date)
                draft.amountML = milliliters ?? logbook.bottleML(for: baby, in: context)
                return try add(draft, "Logged \(Prefs.unit.format(ml: draft.amountML))")
            case "pee", "poop":
                var draft = EntryDraft(kind: .diaper, startedAt: date)
                draft.diaper = action == "pee" ? .wet : .dirty
                return try add(draft, action == "pee" ? "Logged pee" : "Logged poop")
            // The watch says which way it meant, like the Control Center toggle:
            // flipping whatever is saved would start a sleep when the partner
            // has already marked her awake.
            case "asleep":
                let woke = wake ?? (id == nil ? nil : WatchTap.wake(after: date, for: babyID))
                if let woke, woke.timeIntervalSince(date) >= Logbook.forgottenAfter { throw WaitingForWake() }
                if queued, woke == nil, Date.now.timeIntervalSince(date) >= Logbook.forgottenAfter { throw WaitingForWake() }
                let sleeps = logbook.entries(for: baby, from: date.addingTimeInterval(-86_400), in: context).filter { $0.kind == .sleep }
                if let original = sleeps.first(where: { $0.startedAt == date && $0.endedAt == nil }) {
                    guard let woke, woke > date else { return "Already asleep" }
                    if original == logbook.ongoingSleep(for: baby, in: context) {
                        try logbook.endSleep(for: baby, at: woke, in: context)
                    } else {
                        try close(original, at: woke)
                    }
                    return "Logged sleep"
                }
                let naps = sleeps.filter { $0.endedAt != nil }
                let later = logbook.ongoingSleep(for: baby, in: context)?.startedAt
                // A nearby start may be the next nap. Keep the queued tap until
                // its wake tells us whether the two intervals overlap.
                if queued, woke == nil, (naps.compactMap(\.startedAt) + [later].compactMap { $0 }).contains(where: {
                    $0 > date && $0 <= date.addingTimeInterval(15 * 60)
                }) { throw WaitingForWake() }
                if naps.contains(where: { nap in
                    let start = nap.startedAt ?? .distantPast
                    if let woke { return start < woke && (nap.endedAt ?? .distantFuture) > date }
                    return WatchTap.isSameNap(tappedAt: date, napStart: start, napEnd: nap.endedAt)
                }) { return "Already logged" }
                if let woke, woke > date {
                    if let later, later < woke, date.timeIntervalSince(later) < Logbook.forgottenAfter {
                        return "Already asleep"
                    }
                    var draft = EntryDraft(kind: .sleep, startedAt: date)
                    draft.endedAt = woke
                    return try add(draft, "Logged sleep")
                }
                // She woke from this one and has gone down again since. It goes
                // in behind the nap that is running, for its "awake" to end.
                if let later, !WatchTap.isSameNap(tappedAt: date, napStart: later, napEnd: nil) {
                    return try add(EntryDraft(kind: .sleep, startedAt: date), "Logged sleep")
                }
                return try logbook.startSleep(for: baby, at: date, in: context).wasAsleep ? "Already asleep" : "Started sleep"
            case "awake":
                // A nap that began after the tap isn't the one it ended.
                if id != nil, logbook.entries(for: baby, from: date.addingTimeInterval(-86_400), to: date, in: context)
                    .contains(where: { $0.kind == .sleep && $0.endedAt == date }) { return "Marked awake" }
                if let start = logbook.ongoingSleep(for: baby, in: context)?.startedAt, start <= date,
                   date.timeIntervalSince(start) < Logbook.forgottenAfter {
                    try logbook.endSleep(for: baby, at: date, in: context)
                    return "Marked awake"
                }
                // A pair that waited can arrive after a newer nap was logged.
                // Its "asleep" is then open behind that one; this ends it.
                let naps = logbook.entries(for: baby, from: date.addingTimeInterval(-Logbook.forgottenAfter), in: context)
                    .filter { $0.kind == .sleep && ($0.startedAt ?? .distantFuture) <= date }
                guard let earlier = naps.first(where: \.isOngoingSleep),
                      date.timeIntervalSince(earlier.startedAt ?? date) < Logbook.forgottenAfter else {
                    if id != nil { WatchTap.rememberWake(at: date, for: babyID) }
                    return "Already awake"
                }
                if naps.contains(where: { $0.endedAt != nil && ($0.startedAt ?? .distantPast) >= (earlier.startedAt ?? date) }) {
                    return "Already awake"
                }
                try close(earlier, at: date)
                return "Marked awake"
            case "sleep":   // the 1.1.1 watch app's toggle
                if let start = logbook.ongoingSleep(for: baby, in: context)?.startedAt, start > date { return "Already awake" }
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
