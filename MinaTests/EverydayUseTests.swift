import CoreData
import XCTest
@testable import Mina

final class EverydayUseTests: XCTestCase {
    private var store: PersistenceController!
    private var log: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!

    /// Writes here must not schedule real notifications in the host app.
    override func setUpWithError() throws {
        let logged = Logbook.anyEntryLogged, feed = Logbook.feedLogged, timer = Logbook.timerChanged
        addTeardownBlock {
            Logbook.anyEntryLogged = logged
            Logbook.feedLogged = feed
            Logbook.timerChanged = timer
        }
        Logbook.anyEntryLogged = nil
        Logbook.feedLogged = nil
        Logbook.timerChanged = nil
        store = PersistenceController(inMemory: true)
        context = store.container.viewContext
        log = Logbook(persistence: store)
        baby = try log.createBaby(name: "One", birthDate: Date(timeIntervalSince1970: 1_770_000_000), in: context)
    }

    func testImportAsksOnlyWhenTheFileIsFromAnotherLog() throws {
        try log.add(EntryDraft(kind: .medicine), to: baby, in: context)
        var file = try Backup.decode(Backup.exportData(baby: baby, in: context))
        XCTAssertEqual(file.babyID, baby.id)
        XCTAssertFalse(file.needsConfirmation(for: baby))
        let twin = try log.createBaby(name: baby.displayName, birthDate: XCTUnwrap(baby.birthDate), in: context)
        XCTAssertTrue(file.needsConfirmation(for: twin))
        // Files from before the id was saved go by name and birthday.
        file.babyID = nil
        XCTAssertFalse(file.needsConfirmation(for: baby))
        twin.name = "Two"
        XCTAssertTrue(file.needsConfirmation(for: twin))
        twin.name = baby.name
        twin.birthDate = baby.birthDate?.addingTimeInterval(-2 * 86400)
        XCTAssertTrue(file.needsConfirmation(for: twin))
    }

    func testQuickLogUsesTheBabyAmountAndSleepShownOnTheButton() throws {
        let previous = Prefs.selectedBabyID
        defer { Prefs.selectedBabyID = previous }
        let id = try XCTUnwrap(baby.id)
        let sibling = try log.createBaby(name: "Two", birthDate: .now, in: context)
        Prefs.selectedBabyID = sibling.id
        let bottle = WidgetLogBottleIntent(babyID: id, amountML: 82)
        try bottle.action.apply(babyID: bottle.babyID, log: log, in: context)
        XCTAssertNil(log.lastFeed(for: sibling, in: context))
        XCTAssertEqual(log.lastFeed(for: baby, in: context)?.amountML, 82)
        // A button drawn before the update names no baby; a removed baby logs nothing.
        try WidgetAction.diaper(.wet).apply(babyID: nil, log: log, in: context)
        XCTAssertEqual(log.entries(for: sibling, from: .distantPast, in: context).count, 1)
        try WidgetAction.diaper(.wet).apply(babyID: UUID().uuidString, log: log, in: context)
        XCTAssertEqual(try context.count(for: LogEntry.request()), 2)

        let start = WidgetAction.sleep(asleep: true, entryID: nil)
        try start.apply(babyID: id.uuidString, log: log, in: context)
        let sleep = try XCTUnwrap(log.ongoingSleep(for: baby, in: context))
        let wake = WidgetAction.sleep(asleep: false, entryID: sleep.id)
        try start.apply(babyID: id.uuidString, log: log, in: context)
        XCTAssertEqual(log.ongoingSleep(for: baby, in: context), sleep)
        try wake.apply(babyID: id.uuidString, log: log, in: context)
        try wake.apply(babyID: id.uuidString, log: log, in: context)
        XCTAssertNil(log.ongoingSleep(for: baby, in: context))
        try start.apply(babyID: id.uuidString, log: log, in: context)
        try wake.apply(babyID: id.uuidString, log: log, in: context)
        XCTAssertNotNil(log.ongoingSleep(for: baby, in: context))
    }

    func testPartnerCatchUpGroupsTwinsAndAppliesEachShift() throws {
        let sibling = try log.createBaby(name: "Two", birthDate: XCTUnwrap(baby.birthDate), in: context)
        let one = try log.add(EntryDraft(kind: .bottle), to: baby, in: context)
        let two = try log.add(EntryDraft(kind: .sleep), to: sibling, in: context)
        let three = try log.add(EntryDraft(kind: .diaper), to: baby, in: context)
        one.loggedBy = "A"
        three.loggedBy = "B"
        let entries = [one, two, three]
        let messages = PartnerAlerts.messages(for: entries, unit: .ounces, now: .now)
        XCTAssertEqual(messages.count, 2)
        XCTAssertTrue(messages.contains { $0.title == "Caregivers logged 2 things for One" })
        XCTAssertTrue(messages.contains { $0.title == "Two is asleep" })
        baby.onDutyDeviceID = "other"
        XCTAssertEqual(PartnerAlerts.messages(for: entries, unit: .ounces, now: .now).map(\.title), ["Two is asleep"])
    }

    func testEditingNursingKeepsRunningAndExactCompletedTimes() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let entry = try log.startNursing(side: .left, for: baby, at: start, in: context)
        let original = EntryDraft(entry: entry)
        var edit = original
        edit.note = "Good latch"
        edit.applyMinutes(1)
        try log.applyEdits(edit, original: original, to: entry)
        try context.save()
        XCTAssertTrue(entry.isOngoingNursing)
        try log.endNursing(entry, at: start.addingTimeInterval(637), in: context)
        let finished = EntryDraft(entry: entry)
        edit = finished
        edit.note = "Changed note"
        edit.applyMinutes(finished.displayMinutes)
        try log.applyEdits(edit, original: finished, to: entry)
        try context.save()
        XCTAssertEqual(entry.duration(), 637)
        edit.applyMinutes(12)
        XCTAssertEqual(edit.endedAt, start.addingTimeInterval(720))
    }

    func testAskLoadsTwoWeeksWithOvernightSleepAndOlderWeeklyStretch() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let first = try XCTUnwrap(calendar.date(byAdding: .day, value: -13, to: today))
        let fourDaysAgo = try XCTUnwrap(calendar.date(byAdding: .day, value: -4, to: today))
        var overnight = EntryDraft(kind: .sleep, startedAt: first.addingTimeInterval(-3600))
        overnight.endedAt = first.addingTimeInterval(1800)
        try log.add(overnight, to: baby, in: context)
        var stretch = EntryDraft(kind: .sleep, startedAt: fourDaysAgo)
        stretch.endedAt = fourDaysAgo.addingTimeInterval(14400)
        try log.add(stretch, to: baby, in: context)
        try log.add(EntryDraft(kind: .medicine, startedAt: first.addingTimeInterval(-5)), to: baby, in: context)
        let data = try AskContext.load(for: baby, in: context, unit: .ounces, now: today)
        XCTAssertEqual(data.stats.count, 14)
        XCTAssertEqual(data.stats.first?.summary.sleepSeconds, 1800)
        XCTAssertEqual(data.stats.suffix(7).map(\.longestSleep).max(), 14400)
        XCTAssertEqual(data.recent.count, 2)
    }

    func testCSVUsesThumbnailsAcrossBatchesWithoutReadingFullPhotos() throws {
        let start = Date.now
        for index in 0...Backup.csvBatchSize {
            var draft = EntryDraft(kind: .note, startedAt: start)
            draft.note = "row-\(index)"
            let entry = try log.add(draft, to: baby, in: context, save: false)
            entry.photoThumb = Data([42])
        }
        try context.save()
        let request = Backup.csvRequest(for: baby)
        XCTAssertFalse(try XCTUnwrap(request.propertiesToFetch as? [String]).contains("photo"))
        let csv = try XCTUnwrap(String(data: Backup.csvData(baby: baby, in: context), encoding: .utf8))
        let rows = csv.components(separatedBy: "\r\n").dropFirst().filter { !$0.isEmpty }
        XCTAssertEqual(Set(rows).count, Backup.csvBatchSize + 1)
        XCTAssertTrue(rows.allSatisfy { $0.hasSuffix(",true") })
    }

    func testVoiceOverCountsDaysWithOnlyOtherEntries() throws {
        let now = Date.now
        for kind in [EntryKind.medicine, .growth, .solid, .checkup, .note] {
            let entry = try log.add(EntryDraft(kind: kind, startedAt: now), to: baby, in: context)
            let summary = DaySummary(entries: [entry], day: now, now: now)
            let label = Spoken.day(now, summary: summary, isToday: false, entryCount: 1)
            XCTAssertTrue(label.hasSuffix("1 entry"))
        }
        XCTAssertTrue(Spoken.day(now, summary: nil, isToday: false, entryCount: 0).hasSuffix("nothing logged"))
    }
}
