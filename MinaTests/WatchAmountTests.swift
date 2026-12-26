import CoreData
import XCTest
@testable import Mina

/// Another amount than the usual, picked on the watch.
final class WatchAmountTests: XCTestCase {
    private func phone(_ unit: VolumeUnit, usual: Double) -> WatchPhone {
        WatchPhone(status: ["babyID": UUID().uuidString, "unit": unit.rawValue, "lastBottleML": usual, "bottleTitle": unit.format(ml: usual)])
    }

    func testThePickerAndATapWaitingForThePhoneKeepTheirBaby() throws {
        let shown = phone(.milliliters, usual: 90), later = phone(.milliliters, usual: 120)
        let now = Date.now
        let picked = try XCTUnwrap(shown.amounts.first)
        let bottle = try XCTUnwrap(shown.tap("bottle", milliliters: picked.milliliters, at: now, connected: later))
        XCTAssertEqual(bottle["babyID"] as? String, shown.babyID)
        XCTAssertEqual(bottle["ml"] as? Double, picked.milliliters)
        let usual = try XCTUnwrap(shown.tap("bottle", at: now, connected: later))
        XCTAssertEqual(usual["babyID"] as? String, shown.babyID)
        XCTAssertEqual(usual["ml"] as? Double, 90)
        let first = try XCTUnwrap(WatchPhone(status: [:]).tap("pee", at: now, connected: later))
        XCTAssertEqual(first["babyID"] as? String, later.babyID)
        XCTAssertNil(WatchPhone(status: ["babyID": ""]).tap("pee", at: now, connected: later))
    }

    /// The watch app can't compile `VolumeUnit`, so it has these words a second time.
    func testAmountsReadAsOnThePhone() {
        for unit in VolumeUnit.allCases {
            let phone = phone(unit, usual: 100)
            for ml in stride(from: 1.0, through: 600, by: 0.7) { XCTAssertEqual(phone.title(ml: ml), unit.format(ml: ml)) }
        }
    }

    /// 4.25 oz lies between two steps. It has to be there, and be what comes up first.
    func testTheUsualAmountIsAmongThem() throws {
        for (unit, usual) in [(VolumeUnit.ounces, 4.25 * VolumeUnit.millilitersPerOunce), (.ounces, 4 * VolumeUnit.millilitersPerOunce), (.milliliters, 118.294), (.milliliters, 120)] {
            let phone = phone(unit, usual: usual), amounts = phone.amounts
            XCTAssertEqual(phone.usual?.milliliters, usual)
            XCTAssertEqual(amounts.filter { $0 == phone.usual }.count, 1)
            XCTAssertEqual(Set(amounts.map(\.title)).count, amounts.count, "none twice")
            XCTAssertEqual(amounts.map(\.milliliters), amounts.map(\.milliliters).sorted())
        }
        let ounces = phone(.ounces, usual: 4.25 * VolumeUnit.millilitersPerOunce).amounts.map(\.title)
        XCTAssertEqual(ounces.first, "0.5 oz")
        XCTAssertTrue(ounces.joined(separator: " ").contains("4 oz 4.25 oz 4.5 oz 5 oz"))
        XCTAssertEqual(ounces.last, VolumeUnit.ounces.format(ml: VolumeUnit.ounces.milliliters(fromDisplay: VolumeUnit.ounces.maximum)))
        XCTAssertEqual(phone(.milliliters, usual: 120).amounts.last?.title, "600 ml")
    }

    /// 1.1.1 logs its own usual amount, whatever the watch says, and answers "Logged".
    func testNothingToPickWhereItWouldNotBeLogged() throws {
        XCTAssertEqual(WatchPhone(status: ["babyID": UUID().uuidString, "babyName": "Mina", "lastBottleML": 90.0, "unit": "ounces"]).amounts, [])
        XCTAssertEqual(WatchPhone(status: [:]).amounts, [])
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        XCTAssertEqual(WatchPhone(status: logbook.watchStatus(for: nil, in: context)).amounts, [])
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        XCTAssertGreaterThan(WatchPhone(status: logbook.watchStatus(for: baby, in: context)).amounts.count, 30)
    }

    @MainActor func testThePickedAmountIsWhatIsLogged() async throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        let status = logbook.watchStatus(for: baby, in: context), phone = WatchPhone(status: status)
        let other = try XCTUnwrap(phone.amounts.last { $0 != phone.usual })
        let message = try XCTUnwrap(phone.tap("bottle", milliliters: other.milliliters, at: .now, connected: self.phone(.ounces, usual: 120)))
        let tap = try XCTUnwrap(WatchTap(message))
        let answer = try await WatchBridge.shared.perform(tap.action, babyID: tap.babyID, at: tap.at, milliliters: tap.milliliters, id: tap.id, logbook: logbook)
        XCTAssertEqual(answer, "Logged \(other.title)")
        XCTAssertEqual(logbook.lastFeed(for: baby, in: context)?.amountML, other.milliliters)
    }
}
