import CoreData
import XCTest
@testable import Mina

/// Dad shares the log with Mom and with Sam, who comes to sit. Then Sam leaves
/// for good, and Mom still has the log.
@MainActor
final class OneOfThreeLeftTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current

    override func setUp() async throws {
        Prefs.defaults.set("Dad", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() async throws {
        for key in [Prefs.nameKey] + SharingEnded.keys { Prefs.defaults.removeObject(forKey: key) }
        baby = nil
        logbook = nil
    }

    private func planAllThree() throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode([
            ShiftBlock(name: "Dad", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60),
            ShiftBlock(name: "Mom", deviceID: "moms-phone", startMinute: 2 * 60, endMinute: 7 * 60),
            ShiftBlock(name: "Sam", deviceID: "sams-phone", startMinute: 18 * 60, endMinute: 21 * 60),
        ]), encoding: .utf8)
        try context.save()
    }

    /// With these people on the share, by iCloud's names for them.
    @discardableResult
    private func look(at people: [String]?, accounts: [String: String] = ["moms-phone": "_mom", "sams-phone": "_sam"]) throws -> Bool {
        try SharingEnded.check(baby, in: context, others: { .accepted }, isOnThisAccount: { _ in nil }, people: { people }, account: { accounts[$0] })
    }

    private var names: [String] { Shifts.blocks(for: baby).map(\.name) }

    func testOnlyTheShiftsOfTheOneWhoLeftAreCleared() async throws {
        let evening = calendar.date(bySettingHour: 19, minute: 30, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
        try planAllThree()
        XCTAssertFalse(try look(at: ["_mom", "_sam"]))
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: evening))
        XCTAssertTrue(try look(at: ["_mom"]))
        XCTAssertEqual(names, ["Dad", "Mom"])
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: evening))
        XCTAssertNotNil(SharingEnded.clearedAt(baby))
        XCTAssertEqual(SharingEnded.phones(without: baby), ["sams-phone"])
        XCTAssertFalse(try look(at: ["_mom"]), "once")
        XCTAssertEqual(SharingEnded.phones(without: baby), ["sams-phone"], "Sam's name must not find that phone again")

        try look(at: ["_mom", "_sam"])
        XCTAssertEqual(SharingEnded.phones(without: baby), [], "Sam is back")
    }

    func testImOnOfASitterWhoLeftIsCleared() async throws {
        baby.onDutyDeviceID = "sams-phone"
        baby.onDutyName = "Sam"
        baby.onDutySince = .now
        try look(at: ["_mom", "_sam"])
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby))
        XCTAssertTrue(try look(at: ["_mom"]))
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby), "every feed would have waited half an hour for Sam's phone")
    }

    /// Somebody left, and that phone has logged nothing to know it by.
    func testAPhoneNobodyKnowsLosesItsShiftWhenSomebodyLeft() async throws {
        try planAllThree()
        try look(at: ["_mom", "_sam"], accounts: ["moms-phone": "_mom"])
        XCTAssertTrue(try look(at: ["_mom"], accounts: ["moms-phone": "_mom"]))
        XCTAssertEqual(names, ["Dad", "Mom"])
    }

    /// Apple says that both names are of a person's user record, and nowhere that
    /// they are spelled alike. If they weren't, Sam's shift would have stayed, and
    /// every feed in it have waited half an hour for a phone without the log.
    func testNamesThatMatchNobodyCountAsGone() async throws {
        try planAllThree()
        let accounts = ["moms-phone": "_mom", "sams-phone": "sam@icloud"]
        XCTAssertFalse(try look(at: ["_mom", "_sam"], accounts: accounts), "nobody left")
        XCTAssertTrue(try look(at: ["_mom"], accounts: accounts))
        XCTAssertEqual(names, ["Dad", "Mom"])
    }

    func testOneLessCountsWithoutNamesToo() async throws {
        try planAllThree()
        XCTAssertFalse(try look(at: ["_mom", ""]))
        XCTAssertFalse(try look(at: ["_mom", "_sam"]), "iCloud has a name for Sam now")
        XCTAssertFalse(try look(at: ["_mom", ""]), "and hasn't again")
        XCTAssertTrue(try look(at: ["_mom"]))
        XCTAssertEqual(names, ["Dad", "Mom"])
    }

    /// Mom's phone uses Dad's Apple Account, and is no name of its own on the share.
    func testAPhoneOnThisAccountStaysWhenTheSitterLeaves() async throws {
        try planAllThree()
        let accounts = ["moms-phone": "me", "sams-phone": "_sam"]
        func look(at people: [String]) throws -> Bool {
            try SharingEnded.check(baby, in: context, others: { people.isEmpty ? .nobody : .accepted }, isOnThisAccount: { accounts[$0] == "me" }, people: { people }, account: { accounts[$0] })
        }
        XCTAssertFalse(try look(at: ["_sam", "_grandma"]))
        XCTAssertTrue(try look(at: ["_grandma"]))
        XCTAssertEqual(names, ["Dad", "Mom"])
    }

    func testNobodyLeftWhenICloudCannotNameThem() async throws {
        try planAllThree()
        XCTAssertFalse(try look(at: ["_mom", "_sam"]))
        XCTAssertFalse(try look(at: nil))
        XCTAssertFalse(try look(at: ["_sam", "_mom", "_grandma"]), "one more")
        XCTAssertFalse(try look(at: ["_sam", "_mom"]), "and Grandma never had a shift")
        XCTAssertEqual(names, ["Dad", "Mom", "Sam"])
    }
}
