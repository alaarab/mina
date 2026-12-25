import CoreData
import XCTest
@testable import Mina

/// Sam shared the log, both had shifts, and then the sharing stopped. Kim's
/// phone has no log any more, so it can't ring for anything.
@MainActor
final class SharingEndedTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    private var mine: ShiftBlock { ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60) }
    private var kims: ShiftBlock { ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: 2 * 60, endMinute: 7 * 60) }

    override func setUp() async throws {
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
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
        try plan([mine, kims])
        try look(.accepted)
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "Kim's, while it is shared")

        XCTAssertTrue(try look(.nobody))
        XCTAssertEqual(names, ["Sam"])
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)), "this phone waited half an hour for one that couldn't ring")
        XCTAssertNotNil(SharingEnded.clearedAt(baby))
        XCTAssertFalse(try look(.nobody), "once")
    }

    func testTheAlarmInThatShiftRingsOnTime() async throws {
        let before = SimulatedPhone.settings(), midnight = calendar.startOfDay(for: at(0))
        defer { SimulatedPhone.restore(before) }
        let sams = try SimulatedPhone("Sam"), gone = try SimulatedPhone("Kim")
        try SimulatedPhone.startTheNight(sams, gone, kinds: [.alarm, .alarm], scheduled: true, evening: midnight.addingTimeInterval(-3 * 3600))
        _ = try await sams.use { try SharingEnded.check(sams.baby, in: sams.context, others: { .accepted }, isOnThisAccount: { _ in nil }) }
        _ = try await sams.use { try SharingEnded.check(sams.baby, in: sams.context, others: { .nobody }, isOnThisAccount: { _ in nil }) }
        try await sams.bottle(midnight, at: midnight)
        sams.pass(midnight.addingTimeInterval(5 * 3600))
        XCTAssertEqual(sams.rang, [midnight.addingTimeInterval(3 * 3600)])
    }

    func testSoIsImOnTappedOnThatPhone() async throws {
        baby.onDutyDeviceID = "kims-phone"
        baby.onDutyName = "Kim"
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
        try plan([mine, kims])
        XCTAssertFalse(try look(.nobody), "nobody ever was on it")
        XCTAssertFalse(try look(.nobody, sameAccount: ["kims-phone": true]))
        XCTAssertEqual(names, ["Sam", "Kim"])

        // Shared with a grandparent for a while as well.
        try plan([mine, kims, ShiftBlock(name: "Grandma", deviceID: "grandmas-phone", startMinute: 7 * 60, endMinute: 9 * 60)])
        try look(.accepted)
        XCTAssertTrue(try look(.nobody, sameAccount: ["kims-phone": true, "grandmas-phone": false]))
        XCTAssertEqual(names, ["Sam", "Kim"])
    }

    /// It ended before Mina knew to look, or on the parent's iPad.
    func testAPhoneOfAnotherAccountIsKnownByWhatItLogged() async throws {
        try plan([mine, kims])
        XCTAssertTrue(try look(.nobody, sameAccount: ["kims-phone": false]))
        XCTAssertEqual(names, ["Sam"])
    }

    func testTwoNamesAreTwoAccountsOnlyNextToThisOnesStandIn() {
        func isOne(_ ours: String?, _ theirs: String?) -> Bool? { SharingEnded.isOneAccount(ours, theirs, thisAccount: "own") }
        XCTAssertEqual(isOne("own", "_kim"), false)
        for (ours, theirs) in [("own", "own"), (nil, "own"), ("_sam", "own"), ("_sam", "_sam")] as [(String?, String)] {
            XCTAssertEqual(isOne(ours, theirs), true, "\(ours ?? "nothing") and \(theirs)")
        }
        for (ours, theirs) in [("own", nil), (nil, nil), (nil, "_kim"), ("_sam", "_kim")] as [(String?, String?)] {
            XCTAssertNil(isOne(ours, theirs), "\(ours ?? "nothing") and \(theirs ?? "nothing")")
        }
    }

    func testNothingIsClearedOnAGuess() async throws {
        try plan([mine, kims])
        XCTAssertFalse(try look(nil, sameAccount: ["kims-phone": false]), "the share couldn't be read")
        XCTAssertFalse(try look(.invited, sameAccount: ["kims-phone": false]), "Kim may have joined, and iCloud not said so yet")
        try look(.accepted)
        XCTAssertFalse(try look(nil))
        XCTAssertEqual(names, ["Sam", "Kim"])
        XCTAssertTrue(try look(.invited), "Kim was on it, and is out; somebody else is invited")
        XCTAssertEqual(names, ["Sam"])
    }

    /// Typed again, Kim's name would have found the phone that logged under it.
    func testANewShiftUnderThatNameRingsHereUntilItIsSharedAgain() async throws {
        var draft = EntryDraft(kind: .diaper)
        draft.loggedBy = "Kim"
        try logbook.add(draft, to: baby, in: context).deviceID = "kims-phone"
        try plan([mine, kims])
        try look(.accepted)
        XCTAssertTrue(Shifts.hasPartner(for: baby, in: context))
        try look(.nobody)
        XCTAssertFalse(Shifts.hasPartner(for: baby, in: context), "Kim's diapers are still in the log")

        var typed = kims
        typed.deviceID = Prefs.deviceID
        try Shifts.save([mine, typed], to: baby, in: context)
        XCTAssertNil(SharingEnded.clearedAt(baby), "there is a new plan")
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3)))
        XCTAssertFalse(try look(.nobody))

        // Kim is back, on the same phone.
        baby.onDutyDeviceID = "kims-phone"
        try look(.accepted)
        baby.onDutyDeviceID = nil
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3)))
    }
}
