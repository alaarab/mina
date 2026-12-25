import CloudKit
import CoreData
import XCTest
@testable import Mina

final class ReviewTests: XCTestCase {
    func testReportUsesLatestEditsAllergensAndOnlyTheReportingWeek() throws {
        let now = Date.now
        let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: now))!
        let outside = start.addingTimeInterval(-60)
        for kind in [EntryKind.growth, .note, .solid, .medicine, .milestone] {
            try book.add(EntryDraft(kind: kind, startedAt: outside), to: baby, in: context)
        }
        var sleep = EntryDraft(kind: .sleep, startedAt: outside)
        sleep.endedAt = start.addingTimeInterval(120)
        try book.add(sleep, to: baby, in: context)
        var food = EntryDraft(kind: .solid, startedAt: start)
        food.label = SolidMetadata.encode(food: "Toast", allergens: ["Wheat"])
        let entry = try book.add(food, to: baby, in: context)
        var bottle = EntryDraft(kind: .bottle, startedAt: now)
        bottle.amountML = 75
        let feed = try book.add(bottle, to: baby, in: context)
        let before = try Report.snapshot(for: baby, in: context, now: now)
        XCTAssertEqual(before.entries.count, 2)
        XCTAssertEqual(before.stats.first?.summary.sleepSeconds, 120)
        XCTAssertEqual(before.stats.last?.summary.bottleML, 75)
        feed.amountML = 90
        entry.label = SolidMetadata.encode(food: "Toast", allergens: ["Wheat", "Egg"])
        try context.save()
        let after = try Report.snapshot(for: baby, in: context, now: now)
        XCTAssertEqual(after.entries.count, 2)
        XCTAssertEqual(after.stats.last?.summary.bottleML, 90)
        let edited = try XCTUnwrap(after.entries.first { $0.kind == .solid })
        XCTAssertEqual(Report.foodTitle(edited, unit: .ounces), "Toast · Allergens: Egg, Wheat")
    }

    func testOverlappingBackupsDeduplicateWithinAndAcrossFilesAndAreNotUndoable() throws {
        let source = try book.createBaby(name: "Source", birthDate: .now, in: context)
        var note = EntryDraft(kind: .note)
        note.loggedBy = "Caregiver"
        try book.add(note, to: source, in: context)
        var file = try Backup.makeFile(baby: source, in: context)
        file.entries.append(file.entries[0])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        XCTAssertEqual(try Backup.importData(encoder.encode(file), into: baby, in: context), 1)
        try book.add(EntryDraft(kind: .diaper), to: source, in: context)
        let overlap = try Backup.exportData(baby: source, in: context)
        XCTAssertEqual(try Backup.importData(overlap, into: baby, in: context), 1)
        XCTAssertNil(try book.undoLastEntry(for: baby, in: context))
        let entries = book.entries(for: baby, from: .distantPast, in: context)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.first { $0.kind == .note }?.loggedBy, "Caregiver")
        XCTAssertTrue(entries.allSatisfy { $0.deviceID == nil && $0.createdAt == nil })
    }

    func testRetryAfterPartialMergePreservesProvenanceAndRefusesDivergentCopies() throws {
        let target = try book.createBaby(name: "Test", birthDate: .now, in: context)
        let draft = EntryDraft(kind: .note)
        let original = try book.add(draft, to: baby, in: context)
        let duplicate = try book.add(draft, to: target, in: context)
        duplicate.id = original.id
        duplicate.note = "Different"
        let remaining = try book.add(EntryDraft(kind: .diaper), to: baby, in: context)
        remaining.deviceID = "other"
        let created = remaining.createdAt
        try context.save()
        XCTAssertThrowsError(try book.merge(baby, into: target, in: context))
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(try context.fetch(LogEntry.request()).count, 3)
        duplicate.note = nil
        try context.save()
        XCTAssertEqual(try book.merge(baby, into: target, in: context), 1)
        let entries = book.entries(for: target, from: .distantPast, in: context)
        XCTAssertEqual(entries.count, 2)
        let moved = try XCTUnwrap(entries.first { $0.kind == .diaper })
        XCTAssertEqual(moved.deviceID, "other")
        XCTAssertEqual(moved.createdAt, created)
    }

    func testLongestSleepStaysInTheWeekWhenItStarted() throws {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        let boundary = calendar.date(byAdding: .day, value: 7, to: start)!
        for (date, hours) in [(start, 4.0), (boundary, 6.0)] {
            var sleep = EntryDraft(kind: .sleep, startedAt: date)
            sleep.endedAt = date.addingTimeInterval(hours * 3600)
            try book.add(sleep, to: baby, in: context)
        }
        let entries = try context.fetch(LogEntry.request())
        XCTAssertEqual(WeeklyDigest.summary(entries: entries, from: start, days: 7).longestSleep, 14400)
        XCTAssertEqual(WeeklyDigest.summary(entries: entries, from: boundary, days: 7).longestSleep, 21600)
    }

    func testNursingSwitchesAlternateAfterBothSidesWereUsed() throws {
        let previous = Prefs.lastNursingSide
        defer { Prefs.lastNursingSide = previous }
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        let entry = try book.startNursing(side: .right, for: baby, at: start, in: context)
        try book.switchNursingSide(entry, at: start.addingTimeInterval(60), in: context)
        try book.switchNursingSide(entry, at: start.addingTimeInterval(180), in: context)
        XCTAssertEqual(ControlState.currentSide(of: entry), .right)
        try book.endNursing(entry, at: start.addingTimeInterval(360), in: context)
        XCTAssertEqual(entry.label, "left 2m · right 4m")
        XCTAssertEqual(Prefs.lastNursingSide, .right)
    }

    @MainActor
    func testStaleWatchEndCannotStartOrEndAnotherSleep() async throws {
        let child = try XCTUnwrap(baby.id)
        let sleep = try book.add(EntryDraft(kind: .sleep), to: baby, in: context)
        let id = try XCTUnwrap(sleep.id)
        let previous = Logbook.anyEntryLogged
        var refreshed = false
        defer { Logbook.anyEntryLogged = previous }
        Logbook.anyEntryLogged = { _, _ in refreshed = true }
        try book.endSleep(for: baby, in: context)
        XCTAssertTrue(refreshed)
        _ = try await WatchBridge.shared.perform("sleep", babyID: child, sleeping: false, sleepID: id, logbook: book)
        XCTAssertNil(book.ongoingSleep(for: baby, in: context))
        let next = try book.add(EntryDraft(kind: .sleep), to: baby, in: context)
        _ = try await WatchBridge.shared.perform("sleep", babyID: child, sleeping: false, sleepID: id, logbook: book)
        _ = try await WatchBridge.shared.perform("sleep", babyID: child, sleeping: true, logbook: book)
        context.refreshAllObjects()
        XCTAssertEqual(book.ongoingSleep(for: baby, in: context), next)
        XCTAssertEqual(try context.fetch(LogEntry.request()).count, 2)
    }

    func testSpokenNursingWithoutMinutesDoesNotStartATimer() throws {
        let previous = Prefs.lastNursingSide
        defer { Prefs.lastNursingSide = previous }
        for _ in 0..<2 {
            let draft = LogNursingIntent.finishedSession(side: .left, minutes: nil)
            let entry = try book.add(draft, to: baby, in: context)
            XCTAssertEqual(entry.endedAt, entry.startedAt)
        }
        XCTAssertNil(book.ongoingNursing(for: baby, in: context))
        let timed = LogNursingIntent.finishedSession(side: .right, minutes: 12)
        XCTAssertEqual(timed.endedAt?.timeIntervalSince(timed.startedAt), 720)
    }

    func testVersionOneBackupWithoutPhotoCountersRestores() throws {
        let url = try XCTUnwrap(Bundle(for: ReviewTests.self).url(forResource: "backup-v1", withExtension: "json"))
        let data = try Data(contentsOf: url)
        XCTAssertEqual(try Backup.importData(data, into: baby, in: context), 1)
        let bottle = try XCTUnwrap(book.lastFeed(for: baby, in: context))
        XCTAssertEqual(bottle.amountML, 120)
        XCTAssertNil(bottle.photo)
        XCTAssertEqual(try Backup.importData(data, into: baby, in: context), 0)
    }

    func testWakeClosesCompetingSleepsAndCountsTheirUnionOnce() throws {
        let start = Calendar.current.startOfDay(for: .now)
        let first = try book.add(EntryDraft(kind: .sleep, startedAt: start.addingTimeInterval(-600)), to: baby, in: context)
        let second = try book.add(EntryDraft(kind: .sleep, startedAt: start.addingTimeInterval(600)), to: baby, in: context)
        let wake = start.addingTimeInterval(3600)
        XCTAssertEqual(try book.endSleep(for: baby, at: wake, in: context), second)
        XCTAssertNil(book.ongoingSleep(for: baby, in: context))
        XCTAssertEqual(first.endedAt, wake)
        XCTAssertEqual(second.endedAt, wake)
        var extra = EntryDraft(kind: .sleep, startedAt: start.addingTimeInterval(3000))
        extra.endedAt = start.addingTimeInterval(4200)
        let third = try book.add(extra, to: baby, in: context)
        let day = DaySummary(entries: [third, second, first], day: start)
        XCTAssertEqual(day.sleeps, 1)
        XCTAssertEqual(day.sleepSeconds, 4200)
    }

    func testFirstWeekGoalsMatchTheIndividualDaysInTheGuide() {
        let previous = Goals.custom()
        defer { Goals.setCustom(previous) }
        Goals.setCustom([:])
        for (age, target) in [1, 2, 3, 4, 6, 6, 6].enumerated() {
            let stage = Guidance.stage(forAgeDays: age)
            XCTAssertEqual(stage.expectation.wetDiapersPerDay, target)
            XCTAssertEqual(Goals.targets(for: stage, ageDays: age)[.wet], Double(target))
        }
        var day = DaySummary()
        day.wet = 4
        let night = Calendar.current.date(bySettingHour: 22, minute: 0, second: 0, of: .now)!
        let goals = Goals.evaluate(summary: day, lastFeed: night, stage: Guidance.stage(forAgeDays: 6), ageDays: 6, now: night)
        XCTAssertEqual(goals.first { $0.kind == .wet }?.status, .short)
        XCTAssertNotNil(Goals.concern(goals, ageDays: 6))
    }

    func testFeedAlarmsAndDismissalsAreIndependentAndIgnoreStaleStops() {
        let first = FeedAlarm.State(babyID: UUID()), second = FeedAlarm.State(babyID: UUID())
        defer {
            for state in [first, second] { state.pendingDismissal = nil; state.id = nil; state.armedFor = nil }
        }
        let a = UUID(), b = UUID(), now = Date.now
        first.id = a
        first.armedFor = now
        second.id = b
        second.armedFor = now.addingTimeInterval(900)
        XCTAssertFalse(second.dismiss(a, at: now))
        XCTAssertTrue(second.dismiss(b, at: now))
        XCTAssertEqual(first.id, a)
        XCTAssertEqual(first.armedFor, now)
        XCTAssertNil(first.pendingDismissal)
        XCTAssertNil(second.id)
        XCTAssertEqual(second.pendingDismissal, now)
        XCTAssertNotEqual(Reminders.identifier(for: first.babyID!), Reminders.identifier(for: second.babyID!))
    }

    func testPauseImmediatelyKeepsOnlyAlertsOutsideTheWindow() {
        let gap = FeedAlarm.gapMinutes, hours = Quiet.hoursOn, previous = Quiet.until
        defer { FeedAlarm.gapMinutes = gap; Quiet.hoursOn = hours; Quiet.until = previous }
        Quiet.hoursOn = false
        FeedAlarm.gapMinutes = 120
        let now = Date.now
        let prediction = FeedPrediction(expectedAt: now.addingTimeInterval(1800), interval: 1800, basis: "test")
        var alerts: FeedAlerts?
        Quiet.pause(.hour, now: now) {
            alerts = FeedAlerts(for: baby, lastFeed: now, prediction: prediction)
        }
        XCTAssertNil(alerts?.reminder)
        XCTAssertEqual(alerts?.alarmDate, now.addingTimeInterval(7200))
        Quiet.pause(.indefinite, now: now) {
            alerts = FeedAlerts(for: baby, lastFeed: now, prediction: prediction)
        }
        XCTAssertNil(alerts?.alarmDate)
    }

    func testDutyIsEvaluatedAtEachFeedAlertTime() throws {
        let gap = FeedAlarm.gapMinutes, hours = Quiet.hoursOn, pause = Quiet.until
        defer { FeedAlarm.gapMinutes = gap; Quiet.hoursOn = hours; Quiet.until = pause }
        Quiet.hoursOn = false
        Quiet.until = nil
        FeedAlarm.gapMinutes = 180
        let start = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: 1))!
        let prediction = FeedPrediction(expectedAt: start.addingTimeInterval(1800), interval: 1800, basis: "test")
        let partner = ShiftBlock(name: "Partner", deviceID: "other", startMinute: 120, endMinute: 420)
        try Shifts.save([partner], to: baby, in: context)
        let alerts = FeedAlerts(for: baby, lastFeed: start, prediction: prediction)
        XCTAssertEqual(alerts.reminder, prediction)
        XCTAssertNil(alerts.alarmDate)
        try Shifts.save([ShiftBlock(name: "Partner", deviceID: "other", startMinute: 0, endMinute: 120)], to: baby, in: context)
        let next = FeedAlerts(for: baby, lastFeed: start, prediction: prediction)
        XCTAssertNil(next.reminder)
        XCTAssertEqual(next.alarmDate, start.addingTimeInterval(10800))
    }

    func testDuplicateShareDeliveryOnlyStartsOnceAndAllowsRetry() {
        var invitations = ShareManager.Invitations()
        let share = CKRecord.ID(recordName: "shared")
        XCTAssertTrue(invitations.begin(share))
        XCTAssertFalse(invitations.begin(share))
        XCTAssertTrue(invitations.begin(CKRecord.ID(recordName: "another")))
        invitations.finish(share)
        XCTAssertTrue(invitations.begin(share))
    }

    func testOversizedBackupIsRejectedBeforeAnyInsertAndOldValuesStillDisplay() throws {
        let source = try book.createBaby(name: "Source", birthDate: .now, in: context)
        var bottle = EntryDraft(kind: .bottle, startedAt: Date(timeIntervalSince1970: 1234567890))
        bottle.amountML = 1e30
        try book.add(bottle, to: source, in: context)
        try book.add(EntryDraft(kind: .note), to: source, in: context)
        let data = try Backup.exportData(baby: source, in: context)
        XCTAssertThrowsError(try Backup.importData(data, into: baby, in: context))
        XCTAssertFalse(context.hasChanges)
        XCTAssertTrue(book.entries(for: baby, from: .distantPast, in: context).isEmpty)
        XCTAssertEqual(VolumeUnit.milliliters.format(ml: 1e30), "— ml")
        XCTAssertEqual(VolumeUnit.ounces.format(ml: 1e30), "— oz")
        XCTAssertNil(Measure.weight(grams: 1e30, unit: .imperial))
    }

    func testEditingANotePreservesRemoteWakeAndRejectsConflictingNotes() throws {
        let sleep = try book.add(EntryDraft(kind: .sleep), to: baby, in: context)
        let original = EntryDraft(entry: sleep)
        var edit = original
        edit.note = "Quiet"
        let wake = original.startedAt.addingTimeInterval(600)
        try book.endSleep(for: baby, at: wake, in: context)
        try book.applyEdits(edit, original: original, to: sleep)
        XCTAssertEqual(sleep.endedAt, wake)
        XCTAssertEqual(sleep.note, "Quiet")
        sleep.note = "Changed"
        edit.startedAt = original.startedAt.addingTimeInterval(60)
        XCTAssertThrowsError(try book.applyEdits(edit, original: original, to: sleep))
        XCTAssertEqual(sleep.note, "Changed")
        XCTAssertEqual(sleep.startedAt, original.startedAt)
    }

    func testMergeIncludesUndatedEntriesAndAbortsWithoutDeletingOnFailure() throws {
        let target = try book.createBaby(name: "Test", birthDate: .now, in: context)
        let entry = try book.add(EntryDraft(kind: .note), to: baby, in: context)
        entry.startedAt = nil
        try context.save()
        let sourceID = baby.objectID
        let id = entry.id
        XCTAssertThrowsError(try Logbook.isolatedWrite(in: context) { writer in
            writer.delete(try writer.existingObject(with: sourceID))
            throw CocoaError(.fileReadUnknown)
        } as Void)
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(try context.fetch(Baby.request()).count, 2)
        XCTAssertEqual(try book.merge(baby, into: target, in: context), 1)
        let moved = try XCTUnwrap(context.fetch(LogEntry.request()).first)
        XCTAssertEqual(moved.baby, target)
        XCTAssertEqual(moved.id, id)
        XCTAssertNil(moved.startedAt)
    }

    private var book: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!

    override func setUpWithError() throws {
        // Fixture writes must not schedule real notifications in the host app.
        let logged = Logbook.anyEntryLogged
        let feed = Logbook.feedLogged
        let timer = Logbook.timerChanged
        addTeardownBlock {
            Logbook.anyEntryLogged = logged
            Logbook.feedLogged = feed
            Logbook.timerChanged = timer
        }
        Logbook.anyEntryLogged = nil
        Logbook.feedLogged = nil
        Logbook.timerChanged = nil
        book = Logbook(persistence: PersistenceController(inMemory: true))
        context = book.persistence.container.viewContext
        baby = try book.createBaby(name: "Test", birthDate: .now, in: context)
    }

    func testConfirmationKeepsTheOriginalShareAndRejectsMissingOrRenamedLogs() throws {
        let target = try book.createBaby(name: "Test", birthDate: .now, in: context)
        let prompt = MergeCandidate(local: baby, shared: target)
        let earlier = try book.createBaby(name: "A", birthDate: .now, in: context)
        let shared = { (child: Baby) in child == target || child == earlier }
        let all = try context.fetch(Baby.request())
        XCTAssertEqual(prompt.resolve(in: all, isShared: shared)?.shared, target)
        XCTAssertNil(prompt.resolve(in: [earlier, baby], isShared: shared))
        XCTAssertNil(prompt.resolve(in: all, isShared: { _ in false }))
        target.name = "Other"
        XCTAssertNil(prompt.resolve(in: all, isShared: shared))
    }
}
