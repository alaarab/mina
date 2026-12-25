import CoreData
import XCTest
@testable import Mina

/// Merging two logs while other things go on: a widget, a queued watch tap, the
/// partner's phone or a backup being put back all write without asking first.
final class MergeRaceTests: XCTestCase {
    /// Runs something right after one of the saves, as another process would.
    private final class BusyContext: NSManagedObjectContext, @unchecked Sendable {
        var afterNextSave: (() throws -> Void)?
        override func save() throws {
            try super.save()
            guard let work = afterNextSave else { return }
            afterNextSave = nil
            try work()
            try super.save()
        }
    }

    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: BusyContext!
    private var local: Baby!
    private var shared: Baby!
    private let start = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded() - 3 * 3600)

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = BusyContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = persistence.container.persistentStoreCoordinator
        local = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        shared = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        Prefs.selectedBabyID = nil
    }

    override func tearDown() {
        Prefs.selectedBabyID = nil
        for key in ["watch.keptTaps", "watch.handledTaps", "merge.into"] { Prefs.defaults.removeObject(forKey: key) }
    }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
    private func entries(of baby: Baby) -> [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: baby.managedObjectContext ?? context) }

    // MARK: What arrives meanwhile

    /// Deleting the old log takes everything in it along, copied or not.
    func testWhatIsLoggedWhileMergingMovesToo() throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0)), to: local, in: context)
        context.afterNextSave = { [unowned self] in
            // The first save is before the copying, this one's own comes after it.
            context.afterNextSave = { [unowned self] in
                try logbook.add(EntryDraft(kind: .diaper, startedAt: at(1)), to: local, in: context, save: false)
            }
        }
        XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 2)
        XCTAssertEqual(entries(of: shared).map(\.kind), [.diaper, .bottle])
        XCTAssertEqual(try context.fetch(Baby.request()), [shared])
    }

    /// The partner merged first, on 1.1.1, while the question was open here.
    func testNothingMovesIntoALogThatIsGone() throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0)), to: local, in: context)
        context.delete(shared)
        try context.save()
        XCTAssertThrowsError(try logbook.merge(local, into: shared, in: context))
        XCTAssertEqual(try context.fetch(Baby.request()), [local])
        XCTAssertEqual(entries(of: local).count, 1)
    }

    func testALogThatGoesWhileCopyingIntoItTakesNothingAlong() throws {
        for isCopied in [false, true] {
            shared = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
            let bottle = try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0)), to: local, in: context)
            context.afterNextSave = { [unowned self] in
                if isCopied { context.afterNextSave = { [unowned self] in context.delete(shared) } } else { context.delete(shared) }
            }
            XCTAssertThrowsError(try logbook.merge(local, into: shared, in: context), "copied: \(isCopied)")
            XCTAssertEqual(entries(of: local), [bottle], "copied: \(isCopied)")
            try logbook.delete(bottle, in: context)
        }
    }

    /// A backup being put back adds in parts, and the log can be merged away between two.
    func testNothingIsPutBackIntoALogThatIsGone() throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0)), to: local, in: context)
        let file = try Backup.exportData(baby: local, in: context)
        context.delete(local)
        context.delete(shared)
        try context.save()
        XCTAssertThrowsError(try Backup.importData(file, into: local, in: context))
        let all = LogEntry.request()
        XCTAssertEqual(try context.fetch(all).count, 0, "in no log, so on no screen")
    }

    // MARK: What was sent to the old log

    /// The watch keeps a tap until the phone is in reach, with the baby it was for.
    @MainActor
    func testAWatchTapMadeBeforeTheMergeGoesIntoTheSharedLog() async throws {
        let context = persistence.container.viewContext
        let old = try logbook.createBaby(name: "Mina", birthDate: start, in: context), next = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        let third = try logbook.createBaby(name: "Mina", birthDate: start, in: context), tapped = try XCTUnwrap(old.id)
        let tap: [String: Any] = ["action": "bottle", "babyID": tapped.uuidString, "id": UUID().uuidString, "at": at(0).timeIntervalSince1970, "ml": 90.0]
        try logbook.merge(old, into: next, in: context)
        try logbook.merge(next, into: third, in: context)
        await WatchBridge.shared.take(tap, logbook: logbook)
        context.refreshAllObjects()
        XCTAssertEqual(entries(of: third).map(\.amountML), [90])
        do {
            _ = try await logbook.perform(babyID: UUID()) { _, baby in baby.id }
            XCTFail("any other baby that isn't here is still nobody's")
        } catch {}
    }

    // MARK: Shifts

    /// Gone with the old log, both phones rang all night again.
    func testShiftsComeAlongUnlessTheSharedLogHasSome() throws {
        let night = [ShiftBlock(name: "Sam", deviceID: "SAM", startMinute: 1260, endMinute: 120), ShiftBlock(name: "Kim", deviceID: "KIM", startMinute: 120, endMinute: 420)]
        let theirs = [ShiftBlock(name: "Kim", deviceID: "KIM", startMinute: 0, endMinute: 360)]
        for (inShared, expected) in [([], night), (theirs, theirs)] {
            local = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
            try Shifts.save(night, to: local, in: context)
            try Shifts.save(inShared, to: shared, in: context)
            try logbook.merge(local, into: shared, in: context)
            XCTAssertEqual(Shifts.blocks(for: shared), expected)
        }
        // A newer version's, which this one can't read, are still somebody's.
        local = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        try Shifts.save(night, to: local, in: context)
        shared.shiftsJSON = #"{"version":2}"#
        try logbook.merge(local, into: shared, in: context)
        XCTAssertEqual(shared.shiftsJSON, #"{"version":2}"#)
    }

    // MARK: Timers

    /// 1.1.1 takes any open nap for one going on now, and its "Woke up" would
    /// make nine hours of this one.
    func testOnlyATimerThatIsRunningStaysOpen() throws {
        try logbook.add(EntryDraft(kind: .sleep, startedAt: at(0)), to: local, in: context)
        var nap = EntryDraft(kind: .sleep, startedAt: at(40))
        nap.endedAt = at(60)
        try logbook.add(nap, to: shared, in: context)
        try logbook.startNursing(side: .left, for: shared, at: at(100), in: context)
        try logbook.startNursing(side: .right, for: local, at: at(110), in: context)
        try logbook.merge(local, into: shared, in: context)

        let naps = entries(of: shared).filter { $0.kind == .sleep }
        XCTAssertEqual(naps.map(\.endedAt), [at(60), at(40)])
        let nursing = entries(of: shared).filter { $0.kind == .nursing }
        XCTAssertEqual(nursing.map(\.endedAt), [nil, at(110)])
        XCTAssertEqual(nursing.last?.label, "left 10m")
        XCTAssertEqual(logbook.ongoingNursing(for: shared, in: context)?.startedAt, at(110))
    }
}
