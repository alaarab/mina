import CoreData
import XCTest
@testable import Mina

/// "Turn on" next to "Feed alarm is off for Bea on this phone" has to be about her.
final class TurnOnFromTodayTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var bea: Baby!
    private var mina: Baby!
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        bea = try logbook.createBaby(name: "Bea", birthDate: now.addingTimeInterval(-790 * 86_400), in: context)
        mina = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-20 * 86_400), in: context)
        for baby in [bea!, mina!] { for hours in [1.0, 4, 7, 10] { try logbook.add(EntryDraft(kind: .bottle, startedAt: now.addingTimeInterval(-hours * 3600)), to: baby, in: context) } }
    }

    override func tearDown() {
        clear()
        (bea, mina, logbook) = (nil, nil, nil)
    }

    private func clear() {
        for key in Prefs.defaults.dictionaryRepresentation().keys where key.hasPrefix("feedAlarm") || key == Reminders.feedKey { Prefs.defaults.removeObject(forKey: key) }
    }

    private func says(_ baby: Baby, isSupported: Bool = true) throws -> NextAlarm {
        let hers = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now)?.first { $0.babyID == baby.id?.uuidString })
        return try XCTUnwrap(NextAlarm.find(for: hers, held: [], pending: [], isSupported: isSupported, now: now))
    }

    private func tap(_ baby: Baby, isSupported: Bool = true) throws {
        let line = try says(baby, isSupported: isSupported)
        XCTAssertEqual(line.fix, .turnOn, line.text)
        line.turnOn(for: baby, in: context, logbook: logbook, now: now)
        XCTAssertFalse(try says(baby, isSupported: isSupported).isOff, "one tap is enough")
    }

    func testOffForHerAlone() throws {
        FeedAlarm.isOn = true
        try tap(bea)
        XCTAssertEqual(Prefs.feedAlertChoices, [bea.id!.uuidString: true])
        XCTAssertFalse(Reminders.feedRemindersOn)
    }

    /// The parent has the reminder and wants nothing to ring at night.
    func testNoAlarmForAnybodyWhenOnlyTheReminderIsOn() throws {
        Reminders.feedRemindersOn = true
        XCTAssertEqual(try says(bea).text, "Feed reminder is off for Bea on this phone")
        try tap(bea)
        XCTAssertFalse(FeedAlarm.isOn)
        XCTAssertFalse(try says(mina).isOff)
    }

    /// Off for everybody, and she would still have been left out.
    func testOffForEverybody() throws {
        try tap(bea)
        XCTAssertTrue(FeedAlarm.isOn)
        clear()
        try tap(bea, isSupported: false)
        XCTAssertTrue(Reminders.feedRemindersOn)
        XCTAssertFalse(FeedAlarm.isOn)
    }

    /// The notice about her shift has the same button.
    func testItIsSaidOnce() throws {
        FeedAlarm.isOn = true
        let line = try says(bea)
        XCTAssertTrue(line.isSaid(byNotice: true, quietUntil: nil))
        XCTAssertFalse(line.isSaid(byNotice: false, quietUntil: nil))
        for symbol in [(NextAlarm.alarm(now), "alarm"), (.reminder(now), "bell"), (.backup(now, isAlarm: false, partner: nil), "bell"), (line, "bell.slash")] { XCTAssertEqual(symbol.0.symbol, symbol.1) }
    }
}
