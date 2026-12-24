import CoreData
import XCTest
@testable import Mina

/// Ala shared the log, both had shifts, and then the sharing stopped. Kiley's
/// phone has no log any more, so it can't ring for anything.
@MainActor
final class SharingEndedTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    private var mine: ShiftBlock { ShiftBlock(name: "Ala", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60) }
    private var kileys: ShiftBlock { ShiftBlock(name: "Kiley", deviceID: "kileys-phone", startMinute: 2 * 60, endMinute: 7 * 60) }

    override func setUp() async throws {
        Prefs.defaults.set("Ala", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() async throws {
        for key in [Prefs.nameKey] + SharingEnded.keys { Prefs.defaults.removeObject(forKey: key) }
        baby = nil
        logbook = nil
    }

    private func at(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 30, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))! }

    private func plan(_ blocks: [ShiftBlock]) throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode(blocks), encoding: .utf8)
        try context.save()
    }

    @discardableResult
    private func look(_ others: SharingEnded.Others?, sameAccount: [String: Bool] = [:]) throws -> Bool {
        try SharingEnded.check(baby, in: context, others: { others }, isOnThisAccount: { sameAccount[$0] })
    }

    private var names: [String] { Shifts.blocks(for: baby).map(\.name) }

    func testTheShiftOfAPhoneWithoutTheLogIsNobodys() async throws {
        try plan([mine, kileys])
        try look(.accepted)
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "Kiley's, while it is shared")

        XCTAssertTrue(try look(.nobody))
        XCTAssertEqual(names, ["Ala"])
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "this phone waited half an hour for one that couldn't ring")
        XCTAssertNotNil(SharingEnded.clearedAt(baby))
        XCTAssertFalse(try look(.nobody), "once")
    }

    func testTheAlarmInThatShiftRingsOnTime() async throws {
        let before = SimulatedPhone.settings(), midnight = calendar.startOfDay(for: at(0))
        defer { SimulatedPhone.restore(before) }
        let alas = try SimulatedPhone("Ala"), gone = try SimulatedPhone("Kiley")
        try SimulatedPhone.startTheNight(alas, gone, kinds: [.alarm, .alarm], scheduled: true, evening: midnight.addingTimeInterval(-3 * 3600))
        try await alas.use { try SharingEnded.check(alas.baby, in: alas.context, others: { .accepted }, isOnThisAccount: { _ in nil }) }
        try await alas.use { try SharingEnded.check(alas.baby, in: alas.context, others: { .nobody }, isOnThisAccount: { _ in nil }) }
        try await alas.bottle(midnight, at: midnight)
        alas.pass(midnight.addingTimeInterval(5 * 3600))
        XCTAssertEqual(alas.rang, [midnight.addingTimeInterval(3 * 3600)])
    }

    func testSoIsImOnTappedOnThatPhone() async throws {
        baby.onDutyDeviceID = "kileys-phone"
        baby.onDutyName = "Kiley"
        baby.onDutySince = .now
        try look(.accepted)
        XCTAssertTrue(try look(.nobody))
        XCTAssertNil(baby.onDutyDeviceID)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby))

        try Shifts.takeOver(baby, in: context)
        XCTAssertFalse(try look(.nobody))
        XCTAssertTrue(Shifts.tookOver(baby), "this parent's own stays")
    }

    /// Both parents' phones can be signed in to one Apple Account. The log isn't
    /// shared then, and both have it.
    func testTwoPhonesOnOneAppleAccountKeepTheirShifts() async throws {
        try plan([mine, kileys])
        XCTAssertFalse(try look(.nobody), "nobody ever was on it")
        XCTAssertFalse(try look(.nobody, sameAccount: ["kileys-phone": true]))
        XCTAssertEqual(names, ["Ala", "Kiley"])

        // Shared with a grandparent for a while as well.
        try plan([mine, kileys, ShiftBlock(name: "Grandma", deviceID: "grandmas-phone", startMinute: 7 * 60, endMinute: 9 * 60)])
        try look(.accepted)
        XCTAssertTrue(try look(.nobody, sameAccount: ["kileys-phone": true, "grandmas-phone": false]))
        XCTAssertEqual(names, ["Ala", "Kiley"])
    }

    /// It ended before Mina knew to look, or on the parent's iPad.
    func testAPhoneOfAnotherAccountIsKnownByWhatItLogged() async throws {
        try plan([mine, kileys])
        XCTAssertTrue(try look(.nobody, sameAccount: ["kileys-phone": false]))
        XCTAssertEqual(names, ["Ala"])
    }

    func testTwoNamesAreTwoAccountsOnlyNextToThisOnesStandIn() {
        func isOne(_ ours: String?, _ theirs: String?) -> Bool? { SharingEnded.isOneAccount(ours, theirs, thisAccount: "own") }
        XCTAssertEqual(isOne("own", "_kiley"), false)
        for (ours, theirs) in [("own", "own"), (nil, "own"), ("_ala", "own"), ("_ala", "_ala")] as [(String?, String)] {
            XCTAssertEqual(isOne(ours, theirs), true, "\(ours ?? "nothing") and \(theirs)")
        }
        for (ours, theirs) in [("own", nil), (nil, nil), (nil, "_kiley"), ("_ala", "_kiley")] as [(String?, String?)] {
            XCTAssertNil(isOne(ours, theirs), "\(ours ?? "nothing") and \(theirs ?? "nothing")")
        }
    }

    func testNothingIsClearedOnAGuess() async throws {
        try plan([mine, kileys])
        XCTAssertFalse(try look(nil, sameAccount: ["kileys-phone": false]), "the share couldn't be read")
        XCTAssertFalse(try look(.invited, sameAccount: ["kileys-phone": false]), "Kiley may have joined, and iCloud not said so yet")
        try look(.accepted)
        XCTAssertFalse(try look(nil))
        XCTAssertEqual(names, ["Ala", "Kiley"])
        XCTAssertTrue(try look(.invited), "Kiley was on it, and is out; somebody else is invited")
        XCTAssertEqual(names, ["Ala"])
    }

    /// Typed again, Kiley's name would have found the phone that logged under it.
    func testANewShiftUnderThatNameRingsHereUntilItIsSharedAgain() async throws {
        var draft = EntryDraft(kind: .diaper)
        draft.loggedBy = "Kiley"
        try logbook.add(draft, to: baby, in: context).deviceID = "kileys-phone"
        try plan([mine, kileys])
        try look(.accepted)
        XCTAssertTrue(Shifts.hasPartner(for: baby, in: context))
        try look(.nobody)
        XCTAssertFalse(Shifts.hasPartner(for: baby, in: context), "Kiley's diapers are still in the log")

        var typed = kileys
        typed.deviceID = Prefs.deviceID
        try Shifts.save([mine, typed], to: baby, in: context)
        XCTAssertNil(SharingEnded.clearedAt(baby), "there is a new plan")
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)))
        XCTAssertFalse(try look(.nobody))

        // Kiley is back, on the same phone.
        baby.onDutyDeviceID = "kileys-phone"
        try look(.accepted)
        baby.onDutyDeviceID = nil
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3)))
    }
}
