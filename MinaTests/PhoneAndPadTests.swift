import CoreData
import XCTest
@testable import Mina

/// One parent with an iPhone and an iPad, on the iPad. By its id the iPhone is
/// another phone like the partner's, and only the name says whose it is.
final class PhoneAndPadTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        Prefs.defaults.set("Dad", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: evening, in: context)
    }

    override func tearDown() {
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        baby = nil
        logbook = nil
    }

    private func bottle(by name: String?, on phone: String, minutes: Double = 0) throws -> LogEntry {
        let entry = try logbook.add(EntryDraft(kind: .bottle, startedAt: evening.addingTimeInterval(minutes * 60)), to: baby, in: context)
        (entry.deviceID, entry.loggedBy, entry.createdAt) = (phone, name, entry.startedAt)
        try context.save()
        return entry
    }

    /// "Dad fed Mina", with a sound, next to the crib Dad has just left.
    func testNobodyIsToldWhatTheyLoggedThemselves() throws {
        let entries = [try bottle(by: "dad ", on: "dads-iphone"), try bottle(by: "Mom", on: "moms-phone", minutes: 1), try bottle(by: nil, on: "moms-phone", minutes: 2)]
        XCTAssertEqual(PartnerAlerts.news(in: entries, shown: baby, now: evening.addingTimeInterval(300)), Array(entries.dropFirst()))
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        XCTAssertEqual(PartnerAlerts.news(in: entries, shown: baby, now: evening.addingTimeInterval(300)), entries, "without a name nobody can tell")
    }

    func testTheSameBottleTwiceIsNotAskedOfTwoParents() throws {
        _ = try bottle(by: "Dad", on: "dads-iphone")
        _ = try bottle(by: "Dad", on: Prefs.deviceID, minutes: 2)
        let question = try XCTUnwrap(DuplicateQuestion.open(in: logbook.entries(for: baby, from: .distantPast, in: context), answered: "", isViewOnly: false, now: evening.addingTimeInterval(600)).first)
        XCTAssertEqual(question.title, "Did you log this twice?")
        XCTAssertEqual(question.whoWasFirst, "You, on your other phone")
        question.pair.first.loggedBy = "Mom"
        XCTAssertEqual(question.title, "Did you both log this?")
        XCTAssertEqual(question.whoWasFirst, "Mom")
    }

    /// With the alarm on in the iPhone, "your feed alarm is off" is not true, and
    /// "Turn on" makes both ring.
    func testATurnTiedToTheOtherPhoneSaysSo() throws {
        func notice(at date: Date) throws -> ShiftAlarmGap.Notice {
            let turn = try XCTUnwrap(Shifts.nextTurn(for: baby, from: date))
            return try XCTUnwrap(ShiftAlarmGap.onToday(turn: turn, now: date, hasOtherPhone: Shifts.isOnOtherPhone(for: baby, at: turn), isSupported: true, isOn: false, isBlocked: false,
                                                       remindersOn: false, isRefused: false, isQuiet: { _ in false }, dismissed: false, blockedDismissed: false))
        }
        func plan(for phone: String) throws {
            baby.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Mom", deviceID: "moms-phone", startMinute: 17 * 60, endMinute: 21 * 60),
                                                                     ShiftBlock(name: "Dad", deviceID: phone, startMinute: 21 * 60, endMinute: 2 * 60)]), encoding: .utf8)
        }
        try plan(for: "dads-iphone")
        XCTAssertTrue(try notice(at: evening).title(now: evening).hasSuffix(", and the feed alarm is off here"))
        XCTAssertEqual(try notice(at: evening).detail, "That's fine if your other phone rings. Your partner's alarm won't ring on time during your shift.")
        try plan(for: Prefs.deviceID)
        XCTAssertTrue(try notice(at: evening).title(now: evening).hasSuffix(", and your feed alarm is off"))
        XCTAssertEqual(try notice(at: evening).detail, "Your partner's alarm won't ring on time during your shift.")

        (baby.onDutyDeviceID, baby.onDutyName) = ("dads-iphone", "Dad")
        XCTAssertEqual(try notice(at: evening).title(now: evening), "You're on, and the feed alarm is off here")
        baby.onDutyDeviceID = Prefs.deviceID
        XCTAssertEqual(try notice(at: evening).title(now: evening), "You're on, and your feed alarm is off")
    }
}
