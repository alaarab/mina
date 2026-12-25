import CoreData
import XCTest
@testable import Mina

final class LikelyDuplicateTests: XCTestCase {
    private let evening = Date(timeIntervalSince1970: 1_780_000_000)

    private func event(_ kind: EntryKind, _ minutes: Double, phone: String?, lasting: Double? = nil, ml: Double = 0,
                       logged: Double? = nil, _ configure: (LogEntry) -> Void = { _ in }) -> LogEntry {
        let start = evening.addingTimeInterval(minutes * 60)
        return looseEntry(kind, at: start, until: lasting.map { start.addingTimeInterval($0 * 60) }) {
            $0.id = UUID()
            $0.deviceID = phone
            $0.amountML = ml
            $0.createdAt = evening.addingTimeInterval((logged ?? minutes) * 60)
            configure($0)
        }
    }

    private func bottle(_ minutes: Double, phone: String?, ml: Double = 0, logged: Double? = nil, _ configure: (LogEntry) -> Void = { _ in }) -> LogEntry {
        event(.bottle, minutes, phone: phone, ml: ml, logged: logged, configure)
    }

    private func offered(_ entries: LogEntry..., file: StaticString = #filePath, line: UInt = #line) -> Int {
        let count = LikelyDuplicate.find(in: entries).count
        XCTAssertEqual(LikelyDuplicate.find(in: entries.reversed()).count, count, "order must not matter", file: file, line: line)
        return count
    }

    // MARK: Offered

    func testTheSameEventFromTwoPhones() {
        XCTAssertEqual(offered(bottle(0, phone: "A", ml: 90), bottle(3, phone: "B", ml: 90)), 1)
        XCTAssertEqual(offered(bottle(0, phone: "A", ml: 90), bottle(3, phone: "B")), 1, "one didn't say how much")
        XCTAssertEqual(offered(bottle(0, phone: "A", ml: 3 * VolumeUnit.millilitersPerOunce), bottle(3, phone: "B", ml: 90)), 1, "ounces and millilitres")
        XCTAssertEqual(offered(event(.bath, 0, phone: "A"), event(.bath, 5, phone: "B")), 1)
        XCTAssertEqual(offered(event(.diaper, 0, phone: "A") { $0.diaper = .wet }, event(.diaper, 2, phone: "B") { $0.diaper = .wet }), 1)
        XCTAssertEqual(offered(event(.sleep, 0, phone: "A", lasting: 90), event(.sleep, 4, phone: "B", lasting: 88)), 1)
        XCTAssertEqual(offered(event(.nursing, 0, phone: "A", lasting: 20) { $0.side = .left }, event(.nursing, 1, phone: "B", lasting: 0)), 1, "one didn't say how long")
    }

    func testBothPhonesNameTheSameOneAsTheSecond() throws {
        let mine = bottle(0, phone: "A", logged: 30), theirs = bottle(2, phone: "B", logged: 10)
        for entries in [[mine, theirs], [theirs, mine]] {
            let pair = try XCTUnwrap(LikelyDuplicate.find(in: entries).first)
            XCTAssertTrue(pair.first === theirs, "logged first, though it started later")
            XCTAssertTrue(pair.second === mine)
        }
        mine.createdAt = theirs.createdAt
        let one = try XCTUnwrap(LikelyDuplicate.find(in: [mine, theirs]).first), other = try XCTUnwrap(LikelyDuplicate.find(in: [theirs, mine]).first)
        XCTAssertTrue(one.second === other.second, "logged in the same second")
    }

    func testPairsComeOldestFirstAndNothingIsChanged() {
        let entries = [event(.bath, 200, phone: "A"), event(.bath, 201, phone: "B"), bottle(0, phone: "A", ml: 90), bottle(1, phone: "B")]
        XCTAssertEqual(LikelyDuplicate.find(in: entries).map(\.first.kind), [.bottle, .bath])
        XCTAssertEqual(entries.map(\.amountML), [0, 0, 90, 0])
    }

    // MARK: Not offered

    func testOnePhoneMeansItWasMeant() {
        XCTAssertEqual(offered(bottle(0, phone: "A", ml: 90), bottle(1, phone: "A", ml: 90)), 0)
        XCTAssertEqual(offered(bottle(0, phone: "A", ml: 90), bottle(1, phone: nil, ml: 90)), 0, "nobody knows which phone")
        XCTAssertEqual(offered(bottle(0, phone: nil), bottle(1, phone: nil)), 0)
    }

    /// One dose logged twice, or a dose from each parent: the question fits both.
    /// It was never asked about medicine; `SameMedicineTests` has when it is.
    func testADoseIsAskedAboutAndWhatIsDoneTwiceOnPurposeIsNot() {
        func dose(_ minutes: Double, _ phone: String) -> LogEntry { event(.medicine, minutes, phone: phone) { $0.label = "Acetaminophen · 2.5 ml" } }
        XCTAssertEqual(offered(dose(0, "A"), dose(1, "B")), 1)
        XCTAssertEqual(offered(dose(0, "A"), dose(1, "A")), 0)
        for kind in EntryKind.allCases where !LikelyDuplicate.kinds.contains(kind) {
            XCTAssertEqual(offered(event(kind, 0, phone: "A", lasting: 5), event(kind, 1, phone: "B", lasting: 5)), 0, kind.rawValue)
        }
    }

    func testTwinsWithTheirOwnLogs() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let entries = try ["Mina", "Olivia"].enumerated().map { index, name in
            let baby = try logbook.createBaby(name: name, birthDate: evening, in: context)
            let entry = try logbook.add(EntryDraft(kind: .bottle, startedAt: evening), to: baby, in: context)
            entry.deviceID = "\(index)"
            return entry
        }
        XCTAssertEqual(LikelyDuplicate.find(in: entries).count, 0)
        entries[1].baby = entries[0].baby
        XCTAssertEqual(LikelyDuplicate.find(in: entries).count, 1, "the baby is what kept them apart")
    }

    func testASplitBottleAndAClusterOfFeeds() {
        XCTAssertEqual(offered(bottle(0, phone: "A", ml: 60), bottle(10, phone: "B", ml: 60)), 0, "the other half, ten minutes on")
        XCTAssertEqual(offered(bottle(0, phone: "A", ml: 60), bottle(4, phone: "B", ml: 30)), 0, "a top-up")
        XCTAssertEqual(offered(bottle(0, phone: "A", ml: 30), bottle(3, phone: "B", ml: 30), bottle(6, phone: "A", ml: 30)), 0, "in three parts")
        XCTAssertEqual(offered(bottle(0, phone: "A"), bottle(40, phone: "A"), bottle(43, phone: "B")), 0, "a feed 40 minutes before")
        XCTAssertEqual(offered(bottle(0, phone: "A"), bottle(3, phone: "B"), bottle(45, phone: "A")), 0, "and one after")
        XCTAssertEqual(offered(bottle(0, phone: "A"), bottle(120, phone: "A"), bottle(123, phone: "B"), bottle(240, phone: "A")), 1, "but not hours away")
        XCTAssertEqual(offered(event(.nursing, 0, phone: "A", lasting: 15), event(.bottle, 1, phone: "B", ml: 60)), 0, "nursing and a bottle after")
    }

    func testWhatTheySayDiffers() {
        XCTAssertEqual(offered(event(.diaper, 0, phone: "A") { $0.diaper = .wet }, event(.diaper, 2, phone: "B") { $0.diaper = .dirty }), 0)
        XCTAssertEqual(offered(event(.nursing, 0, phone: "A", lasting: 10) { $0.side = .left }, event(.nursing, 2, phone: "B", lasting: 10) { $0.side = .right }), 0)
        XCTAssertEqual(offered(bottle(0, phone: "A") { $0.note = "spit up" }, bottle(2, phone: "B") { $0.note = "slept after" }), 0)
        XCTAssertEqual(offered(event(.sleep, 0, phone: "A", lasting: 30), event(.sleep, 2, phone: "B", lasting: 90)), 0)
    }

    func testARunningTimerAndACameraAreLeftAlone() {
        XCTAssertEqual(offered(event(.sleep, 0, phone: "A"), event(.sleep, 1, phone: "B")), 0)
        XCTAssertEqual(offered(event(.sleep, 0, phone: "A", lasting: 60), event(.sleep, 1, phone: "B")), 0)
        XCTAssertEqual(offered(event(.sleep, 0, phone: "A", lasting: 60) { $0.label = "nanit:12" }, event(.sleep, 1, phone: "B", lasting: 60)), 0)
    }
}
