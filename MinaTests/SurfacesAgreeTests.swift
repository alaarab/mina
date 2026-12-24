import CoreData
import XCTest
@testable import Mina

/// The same question asked of every surface that works the answer out by itself:
/// is she asleep, is she nursing and on which side, when did she last eat, what
/// is her milk target. `MadeUpLogTests` does this for a day's totals.
final class SurfacesAgreeTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 3, minute: 12))!

    override func setUpWithError() throws {
        Goals.setCustom([:])
        try startOver()
    }

    override func tearDown() {
        (logbook, baby) = (nil, nil)
        Prefs.lastNursingSide = nil
    }

    private func startOver() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-60 * 86_400), in: context)
    }

    private func ask() throws -> String {
        AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: try AskContext.entries(for: baby, in: context, now: now), unit: .milliliters, now: now)
    }

    /// Up to four timers of each kind within three days, some never stopped and
    /// some from the other phone, some starting at the same moment.
    func testEverySurfaceAgreesOnWhatIsRunning() throws {
        var state: UInt64 = 7
        func roll(_ upTo: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(upTo))
        }
        var wasRunning = 0
        for number in 0..<400 {
            try startOver()
            for kind in [EntryKind.sleep, .nursing] {
                for _ in 0..<roll(5) {
                    let start = now.addingTimeInterval(-Double([roll(12), roll(60), roll(144)][roll(3)]) * 1800)
                    var draft = EntryDraft(kind: kind, startedAt: start)
                    if roll(2) == 0 { draft.endedAt = min(now, start.addingTimeInterval(Double(roll(20)) * 1800)) }
                    if kind == .nursing {
                        draft.side = [.left, .right][roll(2)]
                        if draft.endedAt == nil, roll(4) > 0 {
                            draft.label = "\(draft.side!.rawValue):\(Int(start.timeIntervalSince1970))"
                            if roll(2) == 0 { (draft.label, draft.side) = (draft.label + "|right:\(Int(min(now, start.addingTimeInterval(600)).timeIntervalSince1970))", .both) }
                        }
                    }
                    let entry = try logbook.add(draft, to: baby, in: context, save: false)
                    entry.endedAt = draft.endedAt
                    if roll(2) == 0 { entry.deviceID = "the other phone" }
                }
            }
            try context.save()

            let today = try context.fetch(TodayLog.request(for: baby, now: now)), all = logbook.entries(for: baby, from: .distantPast, in: context)
            let control = ControlState.load(logbook: logbook, context: context, now: now)
            let watch = logbook.watchStatus(for: baby, in: context, now: now)
            let text = try ask()
            for kind in [EntryKind.sleep, .nursing] {
                let name = "log \(number), \(kind)", running = TodayLog.running(kind, in: today, now: now)
                if running != nil { wasRunning += 1 }
                XCTAssertEqual(kind == .sleep ? logbook.currentSleep(for: baby, at: now, in: context) : logbook.currentNursing(for: baby, at: now, in: context), running, "widgets, \(name)")
                XCTAssertEqual(kind == .sleep ? control.sleepingSince : control.nursingSince, running?.startedAt, "Control Center, \(name)")
                XCTAssertEqual(all.filter { $0.kind == kind && $0.openTimer(now: now)?.isRunning == true }, running.map { [$0] } ?? [], "History, \(name)")
                XCTAssertEqual(all.filter { $0.kind == kind && $0.isRunning(at: now) }, running.map { [$0] } ?? [], "Spotlight, \(name)")
                XCTAssertEqual(all.filter { $0.kind == kind && EntryDraft.opening($0, now: now).isRunning }, running.map { [$0] } ?? [], "the editor, \(name)")
                if kind == .sleep {
                    XCTAssertEqual(watch["sleepingSince"] as? TimeInterval, running?.startedAt?.timeIntervalSince1970, "the watch, \(name)")
                    XCTAssertEqual(text.contains("\nAsleep now, since "), running != nil, "Ask, \(name)\n\(text)")
                } else if let running {
                    XCTAssertEqual(control.nursingSide, OpenTimers.sideLog(of: running).last?.side, name)
                    XCTAssertEqual(control.nursingSideSince, OpenTimers.sideLog(of: running).last?.since, name)
                    XCTAssertEqual(TimerSnapshot(running)?.detail, control.nursingSide?.title, "the Live Activity, \(name)")
                }
            }
            let fed = logbook.lastFeed(for: baby, in: context)?.startedAt
            XCTAssertEqual(watch["lastFeed"] as? TimeInterval, fed?.timeIntervalSince1970, "log \(number)")
            XCTAssertEqual(FeedAlerts.outlook(logbook: logbook, in: context, for: baby, now: now)?.alarm.feed, fed, "log \(number)")
            if let seen = today.first(where: { $0.kind.isFeed })?.startedAt { XCTAssertEqual(seen, fed, "log \(number)") }
        }
        XCTAssertGreaterThan(wasRunning, 100, "or this says nothing")
    }
    /// A nap both phones left open months ago is drawn as two rows in History,
    /// and neither may read every nap since.
    func testANapLoggedTwiceLongAgoReadsNoMoreThanTheNextOne() throws {
        let persistence = PersistenceController(inMemory: true), logbook = Logbook(persistence: persistence)
        let context = persistence.container.viewContext, now = Date.now
        let baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-90 * 86_400), in: context)
        for days in [60, 60] + Array(1...50) {
            var nap = EntryDraft(kind: .sleep, startedAt: now.addingTimeInterval(-Double(days) * 86_400))
            nap.endedAt = days == 60 ? nil : nap.startedAt.addingTimeInterval(3600)
            try logbook.add(nap, to: baby, in: context, save: false)
        }
        try context.save()
        let own = persistence.newBackgroundContext()
        try own.performAndWait {
            own.retainsRegisteredObjects = true   // before anything is loaded: Core Data refuses it after
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "kindRaw == %@ AND endedAt == nil", EntryKind.sleep.rawValue)
            let twice = try own.fetch(request)
            XCTAssertEqual(twice.count, 2)
            for nap in twice { XCTAssertEqual(nap.openTimer(now: now)?.isRunning, false) }
            XCTAssertLessThanOrEqual(own.registeredObjects.filter { $0 is LogEntry }.count, 3)
        }
    }
}
