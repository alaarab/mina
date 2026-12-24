import CoreData
import XCTest
@testable import Mina

/// The shift list in Settings showed the other phone's unnamed shift as "Me".
final class ShiftListNameTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }
    override func tearDown() { Prefs.defaults.removeObject(forKey: Prefs.nameKey); baby = nil; logbook = nil }

    private func block(_ name: String, on device: String?) -> ShiftBlock { ShiftBlock(name: name, deviceID: device, startMinute: 0, endMinute: 6 * 60) }

    func testOnlyTheOtherPhonesUnnamedShiftIsYourPartners() {
        for name in ["Me", "", " me "] {
            XCTAssertTrue(Shifts.isYourPartner(block(name, on: "partners-phone")), name)
            XCTAssertFalse(Shifts.isYourPartner(block(name, on: Prefs.deviceID)), name)
        }
        XCTAssertFalse(Shifts.isYourPartner(block("Kiley", on: "partners-phone")))
        XCTAssertFalse(Shifts.isYourPartner(block("Megan", on: "partners-phone")))
    }

    /// The list and "Your partner is on" on Today go by the same rule.
    func testTheListAgreesWithToday() throws {
        for (name, device) in [("Me", "partners-phone"), ("Me", Prefs.deviceID), ("Kiley", "partners-phone")] {
            let one = block(name, on: device)
            baby.shiftsJSON = String(data: try JSONEncoder().encode([one]), encoding: .utf8)
            let atThree = Calendar.current.date(bySettingHour: 3, minute: 0, second: 0, of: .now)!
            XCTAssertEqual(Shifts.onDutyLabel(for: baby, at: atThree) == "Your partner", Shifts.isYourPartner(one), "\(name) on \(device)")
        }
    }
}
