import CoreData
import XCTest
@testable import Mina

/// A new medicine entry starts with the last medicine's name, and no dose.
final class MedicineNameTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    private func baby(_ name: String) throws -> Baby { try logbook.createBaby(name: name, birthDate: .now, in: context) }

    private func log(_ label: String, kind: EntryKind = .medicine, hoursAgo: Double, to baby: Baby) throws {
        var draft = EntryDraft(kind: kind, startedAt: Date.now.addingTimeInterval(-hoursAgo * 3600))
        draft.label = label
        try logbook.add(draft, to: baby, in: context)
    }

    func testStartsWithVitaminDUntilAMedicineIsLogged() throws {
        let mina = try baby("Mina")
        XCTAssertEqual(MedicineName.suggested(for: nil, in: context), "Vitamin D")
        XCTAssertEqual(MedicineName.suggested(for: mina, in: context), "Vitamin D")
        try log("Smiled", kind: .milestone, hoursAgo: 1, to: mina)
        XCTAssertEqual(MedicineName.suggested(for: mina, in: context), "Vitamin D")
    }

    func testStartsWithTheLastMedicineOfThisBaby() throws {
        let mina = try baby("Mina"), leo = try baby("Leo")
        try log("Tylenol · 2.5 ml", hoursAgo: 2, to: mina)
        try log("Vitamin D · 400 IU", hoursAgo: 26, to: mina)   // written down later, given earlier
        try log("Gas drops · 0.3 ml", hoursAgo: 1, to: leo)
        XCTAssertEqual(MedicineName.suggested(for: mina, in: context), "Tylenol")
        XCTAssertEqual(MedicineName.suggested(for: leo, in: context), "Gas drops")
    }

    /// The editor has one field for name and dose.
    func testADoseNeverComesAlongWithTheName() {
        for label in ["Tylenol", "Tylenol · 2.5 ml", "Tylenol 2.5 ml", "Tylenol, 2.5 ml", "Tylenol - 2.5ml", "Tylenol (160 mg / 5 ml)",
                      "Tylenol .5 ml", "Tylenol ½ syringe", "Tylenol\u{a0}2.5 ml", " Tylenol  2.5 ml · at 3 AM", "Tylenol ·"] {
            XCTAssertEqual(MedicineName.name(in: label), "Tylenol", label)
        }
        XCTAssertEqual(MedicineName.name(in: "2.5 ml Tylenol"), "", "nothing rather than a dose")
        XCTAssertEqual(MedicineName.name(in: ""), "")
    }

    func testANumberInsideTheNameStays() {
        XCTAssertEqual(MedicineName.name(in: "Vitamin D3 · 400 IU"), "Vitamin D3")
        XCTAssertEqual(MedicineName.name(in: "Infants' Tylenol (cherry)"), "Infants' Tylenol (cherry)")
    }
}
