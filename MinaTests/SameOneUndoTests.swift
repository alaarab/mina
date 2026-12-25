import CoreData
import XCTest
@testable import Mina

/// "Same one" and its Undo, with two parents at it.
final class SameOneUndoTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
    }

    private var all: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    @discardableResult
    private func log(_ minutes: Double, by phone: String, logged: Double? = nil, ml: Double = 0) throws -> LogEntry {
        var draft = EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(minutes * 60))
        draft.amountML = ml
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = phone
        entry.createdAt = start.addingTimeInterval((logged ?? minutes) * 60)
        try context.save()
        return entry
    }

    /// The amount had come from the entry that Undo brings back: with it in
    /// both, she drank twice as much.
    func testUndoTakesBackWhatWasFilledInThoughThePartnerAddedANote() throws {
        let theirs = try log(0, by: "Dad")
        try log(3, by: Prefs.deviceID, ml: 90)
        let kept = try logbook.keepFirst(of: try XCTUnwrap(LikelyDuplicate.find(in: all).first), in: context)
        XCTAssertEqual(theirs.amountML, 90)
        theirs.note = "Slow"
        try context.save()
        try logbook.separate(kept, for: baby, in: context)
        XCTAssertEqual(all.map(\.amountML).sorted(), [0, 90])
        XCTAssertEqual(theirs.note, "Slow")
    }

    /// Up to four entries of up to three phones. Each phone has its own and any
    /// of the others', and answers "Same one" to all it is asked.
    func testHoweverLittleThePhonesHaveHeardOneEntryIsLeft() throws {
        let phones = ["A", "B", "C"]
        var answers = 0
        for owners in [["A", "B"], ["A", "B", "C"], ["A", "B", "A"], ["C", "B", "A", "B"]] {
            for order in 0..<owners.count {
                for entry in all { context.delete(entry) }
                try context.save()
                let entries = try owners.enumerated().map { try log(Double($0.offset), by: $0.element, logged: Double(($0.offset + order) % owners.count)) }
                let views = phones.map { phone in
                    (0..<(1 << entries.count)).map { mask in entries.indices.filter { mask >> $0 & 1 == 1 || owners[$0] == phone }.map { entries[$0] } }
                }
                for a in views[0] { for b in views[1] { for c in views[2] {
                    var deleted = Set<ObjectIdentifier>()
                    for (phone, seen) in zip(phones, [a, b, c]) {
                        for pair in LikelyDuplicate.find(in: seen) where pair.second.deviceID == phone { deleted.insert(ObjectIdentifier(pair.second)) }
                    }
                    answers += deleted.count
                    if deleted.count == entries.count { return XCTFail("\(owners) \(order): all of them were deleted") }
                } } }
            }
        }
        XCTAssertGreaterThan(answers, 0)
    }
}
