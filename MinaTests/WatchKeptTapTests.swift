import CoreData
import XCTest
@testable import Mina

/// Taps handed over by the watch's queue while the log can't take them. Here
/// that is a phone set up again, whose baby hasn't come back from iCloud yet.
@MainActor
final class WatchKeptTapTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let babyID = UUID()
    private let earlier = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded() - 3 * 3600)

    override func setUp() async throws {
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
    }

    override func tearDown() async throws {
        clear()
        await WatchBridge.shared.logKept(logbook: logbook)   // nothing left in memory for the next test
        logbook = nil
    }

    private func clear() {
        for key in ["watch.keptTaps", "watch.handledTaps", "watch.awakeWithoutNap"] { Prefs.defaults.removeObject(forKey: key) }
    }

    private func message(_ action: String, minutes: Double = 0, id: UUID = UUID()) -> [String: Any] {
        ["action": action, "babyID": babyID.uuidString, "id": id.uuidString, "at": earlier.addingTimeInterval(minutes * 60).timeIntervalSince1970, "ml": 90.0]
    }

    private func babyArrives() throws -> Baby {
        let baby = try logbook.createBaby(name: "Mina", birthDate: earlier, in: context)
        baby.id = babyID
        try context.save()
        return baby
    }

    private func entries(_ baby: Baby) -> [LogEntry] {
        context.refreshAllObjects()
        return logbook.entries(for: baby, from: .distantPast, in: context)
    }

    func testATapThatCannotBeSavedYetIsLoggedOnceAtItsOwnTime() async throws {
        let tap = message("bottle")
        await WatchBridge.shared.take(tap, logbook: logbook)
        await WatchBridge.shared.take(tap, logbook: logbook)   // delivered again
        XCTAssertEqual(Prefs.defaults.array(forKey: "watch.keptTaps")?.count, 1)

        let baby = try babyArrives()
        await WatchBridge.shared.logKept(logbook: logbook)
        await WatchBridge.shared.logKept(logbook: logbook)
        await WatchBridge.shared.take(tap, logbook: logbook)
        let logged = entries(baby)
        XCTAssertEqual(logged.count, 1)
        XCTAssertEqual(logged.first?.startedAt, earlier)
        XCTAssertEqual(logged.first?.amountML, 90)
        XCTAssertNil(Prefs.defaults.object(forKey: "watch.keptTaps"))
    }

    /// The app was stopped after the save and before the tap was ticked off.
    func testATapSavedButNotTickedOffIsNotLoggedAgain() async throws {
        let baby = try babyArrives()
        let tap = message("pee")
        await WatchBridge.shared.take(tap, logbook: logbook)
        Prefs.defaults.removeObject(forKey: "watch.handledTaps")
        await WatchBridge.shared.take(tap, logbook: logbook)
        XCTAssertEqual(entries(baby).count, 1)
    }

    func testKeptTapsGoInBeforeTheNextOne() async throws {
        await WatchBridge.shared.take(message("asleep"), logbook: logbook)
        let refused = await WatchBridge.shared.receive(message("awake", minutes: 40), logbook: logbook)
        XCTAssertEqual(refused["ok"] as? Bool, false, "the parent is told, and taps again")

        let baby = try babyArrives()
        let reply = await WatchBridge.shared.receive(message("awake", minutes: 45), logbook: logbook)
        XCTAssertEqual(reply["message"] as? String, "Marked awake")
        let nap = try XCTUnwrap(entries(baby).first)
        XCTAssertEqual(entries(baby).count, 1)
        XCTAssertEqual(nap.startedAt, earlier)
        XCTAssertEqual(try XCTUnwrap(nap.duration()), 45 * 60, accuracy: 0.001)
    }

    func testQueuedPairClosesTheOriginalOpenSleepBehindANewerNap() async throws {
        await WatchBridge.shared.take(message("asleep"), logbook: logbook)
        await WatchBridge.shared.take(message("awake", minutes: 30), logbook: logbook)
        let baby = try babyArrives()
        let original = try logbook.add(EntryDraft(kind: .sleep, startedAt: earlier), to: baby, in: context)
        var later = EntryDraft(kind: .sleep, startedAt: earlier + 3600)
        later.endedAt = earlier + 5400
        try logbook.add(later, to: baby, in: context)
        await WatchBridge.shared.logKept(logbook: logbook)
        let naps = entries(baby)
        XCTAssertEqual(naps.count, 2)
        XCTAssertEqual(naps.last?.id, original.id)
        XCTAssertEqual(naps.last?.endedAt, earlier + 1800)
        XCTAssertEqual(naps.first?.endedAt, later.endedAt)
    }

    func testDaysOldStartWaitsForItsOwnWake() async throws {
        let start = message("asleep", minutes: -2 * 24 * 60)
        await WatchBridge.shared.take(start, logbook: logbook)
        let baby = try babyArrives()
        _ = await WatchBridge.shared.receive(message("awake"), logbook: logbook)
        XCTAssertTrue(entries(baby).isEmpty)
        let kept = Prefs.defaults.array(forKey: "watch.keptTaps") as? [[String: Any]]
        XCTAssertEqual(kept?.first?["id"] as? String, start["id"] as? String)
    }

    func testQueuedWakeAtTheLimitLeavesTheStartForRetry() async throws {
        await WatchBridge.shared.take(message("asleep", minutes: -24 * 60), logbook: logbook)
        await WatchBridge.shared.take(message("awake"), logbook: logbook)
        let baby = try babyArrives()
        await WatchBridge.shared.logKept(logbook: logbook)
        XCTAssertTrue(entries(baby).isEmpty)
        let kept = Prefs.defaults.array(forKey: "watch.keptTaps") as? [[String: Any]]
        XCTAssertEqual(kept?.first?["action"] as? String, "asleep")
    }

    func testWakeThirtySecondsBeforeANapLeavesItOpen() async throws {
        let baby = try babyArrives()
        try logbook.add(EntryDraft(kind: .sleep, startedAt: earlier + 30), to: baby, in: context)
        await WatchBridge.shared.take(message("awake"), logbook: logbook)
        XCTAssertTrue(try XCTUnwrap(entries(baby).first).isOngoingSleep)
    }

    func testLateLegacyToggleAlsoLeavesANewerNapOpen() async throws {
        let baby = try babyArrives()
        try logbook.add(EntryDraft(kind: .sleep, startedAt: earlier + 30), to: baby, in: context)
        await WatchBridge.shared.take(message("sleep"), logbook: logbook)
        XCTAssertTrue(try XCTUnwrap(entries(baby).first).isOngoingSleep)
    }

    func testShortQueuedNapEndsBeforeTheNextNap() async throws {
        let baby = try babyArrives()
        var later = EntryDraft(kind: .sleep, startedAt: earlier + 12 * 60)
        later.endedAt = earlier + 42 * 60
        try logbook.add(later, to: baby, in: context)
        await WatchBridge.shared.take(message("asleep"), logbook: logbook)
        await WatchBridge.shared.take(message("awake", minutes: 8), logbook: logbook)
        XCTAssertEqual(try entries(baby).map { try XCTUnwrap($0.duration()) / 60 }, [30, 8])
        XCTAssertNil(Prefs.defaults.object(forKey: "watch.keptTaps"))
    }

    func testAPairThatWaitedLeavesNoNapOpenBehindANewerOne() async throws {
        await WatchBridge.shared.take(message("asleep"), logbook: logbook)
        await WatchBridge.shared.take(message("awake", minutes: 30), logbook: logbook)
        let baby = try babyArrives()
        var newer = EntryDraft(kind: .sleep, startedAt: earlier.addingTimeInterval(2 * 3600))
        newer.endedAt = earlier.addingTimeInterval(2.5 * 3600)
        try logbook.add(newer, to: baby, in: context)
        await WatchBridge.shared.logKept(logbook: logbook)
        XCTAssertEqual(try entries(baby).map { try XCTUnwrap($0.duration()) / 60 }, [30, 30])
    }

    /// "asleep" is still in the watch's queue when "awake" goes as a live message.
    func testALiveAwakeThatOvertakesAQueuedAsleepLeavesNoNapRunning() async throws {
        let baby = try babyArrives()
        _ = await WatchBridge.shared.receive(message("awake", minutes: 40), logbook: logbook)
        await WatchBridge.shared.take(message("asleep"), logbook: logbook)
        let nap = try XCTUnwrap(entries(baby).first)
        XCTAssertFalse(nap.isOngoingSleep, "she woke up at 40 minutes")
        XCTAssertEqual(try XCTUnwrap(nap.duration()), 40 * 60, accuracy: 0.001)

        await WatchBridge.shared.take(message("asleep", minutes: 90), logbook: logbook)
        XCTAssertEqual(entries(baby).filter(\.isOngoingSleep).count, 1, "an old wake says nothing about the next nap")
    }

    /// A pair waited on the watch while the partner started the next nap, which
    /// is still going.
    func testAWaitingNapIsNotLostToTheOneGoingNow() async throws {
        let baby = try babyArrives()
        try logbook.add(EntryDraft(kind: .sleep, startedAt: earlier.addingTimeInterval(90 * 60)), to: baby, in: context)
        await WatchBridge.shared.take(message("asleep"), logbook: logbook)
        await WatchBridge.shared.take(message("awake", minutes: 40), logbook: logbook)
        let naps = entries(baby)
        XCTAssertEqual(naps.count, 2, "the watch said it was saved")
        XCTAssertTrue(try XCTUnwrap(naps.first).isOngoingSleep, "the one going now goes on")
        XCTAssertEqual(try XCTUnwrap(naps.last?.duration()), 40 * 60, accuracy: 0.001)

        await WatchBridge.shared.take(message("asleep", minutes: 85), logbook: logbook)
        XCTAssertEqual(entries(baby).count, 2, "five minutes apart is one nap on two phones")
        await WatchBridge.shared.take(message("awake", minutes: 110), logbook: logbook)
        let finished = entries(baby)
        XCTAssertEqual(finished.map(\.startedAt), [earlier + 90 * 60, earlier])
        XCTAssertEqual(finished.map(\.endedAt), [earlier + 110 * 60, earlier + 40 * 60])
    }

    /// The watch shows a waiting tap as if it were logged: "awake" at 40 minutes,
    /// while she has been down again since 90. The phone's status is what it was
    /// before the pair came in, and iOS doesn't send the same status twice.
    func testTheWatchIsPutRightByATapThatChangedNothing() async throws {
        let baby = try babyArrives(), now = Date.now
        try logbook.add(EntryDraft(kind: .sleep, startedAt: earlier.addingTimeInterval(90 * 60)), to: baby, in: context)
        func status() -> [String] {
            context.refreshAllObjects()
            return logbook.watchStatus(for: baby, in: context, now: now).map { "\($0): \($1)" }.sorted()
        }
        let before = status()
        await WatchBridge.shared.take(message("asleep"), logbook: logbook)
        await WatchBridge.shared.take(message("awake", minutes: 40), logbook: logbook)
        let after = status()
        XCTAssertTrue(after.contains("sleepingSince: \(earlier.addingTimeInterval(90 * 60).timeIntervalSince1970)"), "\(after)")
        XCTAssertNotEqual(after, before, "the watch would never hear it")
        XCTAssertEqual(after, status(), "nothing more to send")
    }

    /// iOS may suspend Mina as soon as the delegate call returns.
    func testATapIsStoredBeforeTheHandoverReturns() async throws {
        WatchBridge.shared.session(.default, didReceiveUserInfo: message("bottle"))
        XCTAssertEqual(Prefs.defaults.array(forKey: "watch.keptTaps")?.count, 1)
        let baby = try babyArrives()
        await WatchBridge.shared.logKept(logbook: logbook)
        XCTAssertEqual(entries(baby).count, 1)
    }

    func testWeekOldTapIsVisibleAndRetriedWhenTheLogOpens() async throws {
        let old = message("bottle", minutes: -8 * 24 * 60)
        await WatchBridge.shared.take(old, logbook: logbook)
        let baby = try babyArrives()
        let status = logbook.watchStatus(for: baby, in: context, viewOnly: false, kept: [old])
        XCTAssertEqual(status["notSaved"] as? Bool, true)
        await WatchBridge.shared.logKept(logbook: logbook)
        XCTAssertEqual(entries(baby).first?.startedAt, earlier - 8 * 86_400)
        XCTAssertNil(Prefs.defaults.object(forKey: "watch.keptTaps"))
    }

    func testOldTapWarnsOnTheMergedLog() throws {
        let previous = Prefs.defaults.dictionary(forKey: "merge.into")
        defer { Prefs.defaults.set(previous, forKey: "merge.into") }
        let baby = try babyArrives()
        let oldID = UUID()
        Prefs.defaults.set([oldID.uuidString: babyID.uuidString], forKey: "merge.into")
        var old = message("bottle", minutes: -8 * 24 * 60)
        old["babyID"] = oldID.uuidString
        let status = logbook.watchStatus(for: baby, in: context, viewOnly: false, kept: [old])
        XCTAssertEqual(status["notSaved"] as? Bool, true)
    }

    func testOnlyUnhandledTapsWithIDsWait() {
        let first = UUID(), second = UUID(), done = UUID(), old = UUID()
        let messages = [message("awake", minutes: 5, id: second), message("asleep", id: first), message("asleep", id: first), message("pee", id: done),
                        message("bottle", minutes: -8 * 24 * 60, id: old), ["action": "bottle", "babyID": babyID.uuidString]]
        let waiting = WatchTap.waiting(messages, handled: [done.uuidString])
        XCTAssertEqual(waiting.compactMap { $0["id"] as? String }, [old.uuidString, first.uuidString, second.uuidString], "in the order they were made")
    }
}
