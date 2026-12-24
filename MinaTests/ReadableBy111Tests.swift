import CoreData
import XCTest
@testable import Mina

/// A partner can stay on 1.1.1 for weeks, on the same log. What is written here
/// has to be something that version reads: it can't be changed any more, and an
/// entry it misreads is wrong on the phone of a parent who did nothing.
///
/// The lists and decoders are copies of 1.1.1's (4fbace4). When one of these
/// fails, the change needs an answer for that partner first, not a new list.
final class ReadableBy111Tests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: start.addingTimeInterval(-90 * 86_400), in: context)
    }

    override func tearDown() { Prefs.lastNursingSide = nil }

    private var log: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }
    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// 1.1.1 shows a kind it doesn't know as a note, any other diaper as wet,
    /// and saves it that way for both phones when the entry is edited.
    func testNoNewWords() {
        XCTAssertEqual(Set(EntryKind.allCases.map(\.rawValue)), ["bottle", "nursing", "diaper", "sleep", "note", "pumping", "solid", "tummyTime", "growth",
                                                                 "medicine", "bath", "temperature", "milestone", "stash", "vaccine", "checkup"])
        XCTAssertEqual(Set(NursingSide.allCases.map(\.rawValue)), ["left", "right", "both"])
        XCTAssertEqual(Set(DiaperKind.allCases.map(\.rawValue)), ["wet", "dirty", "both"])
    }

    // MARK: Timers

    /// 1.1.1 counts everything open as going on now: a nap left open is hours
    /// of sleep in its totals, and "She's asleep" on its lock screen.
    func testOnlyWhatIsGoingOnIsLeftOpen() throws {
        _ = try LogNursingIntent.record(side: .left, minutes: nil, for: baby, in: context, now: at(0))
        try logbook.add(EntryDraft(kind: .nursing, startedAt: at(5)), to: baby, in: context)
        try logbook.add(EntryDraft(kind: .sleep, startedAt: at(10)), to: baby, in: context)
        try logbook.startSleep(for: baby, at: at(10 + 25 * 60), in: context)
        let file = #"""
        {"babyName":"Mina","exportedAt":"2026-05-29T01:00:00Z","entries":[
        {"id":"0F6E0C0A-2B1B-4C43-9A5B-1D8D6D0C8E11","kind":"sleep","startedAt":"2026-05-29T00:00:00Z","amountML":0,"weightGrams":0,"lengthCM":0,"headCM":0,"temperatureC":0},
        {"id":"0F6E0C0A-2B1B-4C43-9A5B-1D8D6D0C8E12","kind":"nursing","side":"left","startedAt":"2026-05-29T00:30:00Z","amountML":0,"weightGrams":0,"lengthCM":0,"headCM":0,"temperatureC":0}]}
        """#
        XCTAssertEqual(try Backup.importData(Data(file.utf8), into: baby, in: context), 2)
        try logbook.startNursing(side: .right, for: baby, at: at(26 * 60), in: context)
        let open = log.filter { $0.kind.isTimed && $0.endedAt == nil }
        XCTAssertEqual(open.map(\.kind), [.nursing, .sleep])
        XCTAssertTrue(open.allSatisfy { $0.isRunning(at: at(26 * 60 + 5)) })
    }

    /// 1.1.1 ends a timer from this log: each part a side and whole seconds.
    func testItCanStopANursingTimerStartedHere() throws {
        let timer = try logbook.startNursing(side: .left, for: baby, at: at(0.123), in: context)
        try logbook.switchNursingSide(timer, at: at(8.456), in: context)
        try logbook.switchNursingSide(timer, at: at(12), in: context)
        let opened = EntryDraft(entry: timer)
        var moved = opened
        moved.startedAt = at(-2.5)
        try logbook.update(timer, from: opened, to: moved, in: context)

        let parts = try XCTUnwrap(timer.label).components(separatedBy: "|").map { $0.components(separatedBy: ":") }
        XCTAssertEqual(parts.map(\.first), ["left", "right", "left"])
        XCTAssertEqual(parts.map { Int($0.last ?? "") }, [-150, 507, 720].map { Int(start.timeIntervalSince1970) + $0 })
        XCTAssertEqual(timer.sideRaw, "both")
    }

    // MARK: Files and shifts

    /// Its decoder fails the whole file over one field that isn't there.
    private struct File111: Decodable {
        struct Entry: Decodable {
            var id: UUID
            var kind: String
            var startedAt: Date
            var endedAt: Date?
            var amountML: Double
            var side: String?
            var diaper: String?
            var note: String?
            var loggedBy: String?
            var weightGrams: Double
            var lengthCM: Double
            var headCM: Double
            var temperatureC: Double
            var label: String?
            var photo: Data?
            var photoThumb: Data?
        }
        var version: Int
        var app: String
        var exportedAt: Date
        var babyName: String
        var birthDate: Date?
        var photoCount: Int
        var photoBytes: Int
        var entries: [Entry]
    }

    func testItCanImportABackupMadeHere() throws {
        for (index, kind) in EntryKind.allCases.enumerated() {
            var draft = EntryDraft(kind: kind, startedAt: at(Double(index) * 60))
            draft.endedAt = kind.isTimed ? draft.startedAt.addingTimeInterval(600) : nil
            draft.amountML = 90.5
            draft.label = kind == .solid ? SolidMetadata.encode(food: "Oats", allergens: ["Milk", "Wheat"]) : "Label"
            if kind == .note { draft.photo = EntryPhoto(full: Data([1, 2, 3]), thumb: Data([1])) }
            try logbook.add(draft, to: baby, in: context)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(File111.self, from: Backup.exportData(baby: baby, in: context))
        XCTAssertEqual(file.version, 2)
        XCTAssertEqual([file.photoCount, file.photoBytes], [1, 3])
        XCTAssertEqual(Set(file.entries.map(\.kind)), Set(EntryKind.allCases.map(\.rawValue)))
        XCTAssertEqual(Set(file.entries.map(\.id)), Set(log.compactMap(\.id)))
        XCTAssertEqual(file.entries.first { $0.kind == "solid" }?.label, "Oats\u{1F}Milk,Wheat")
        XCTAssertEqual(file.entries.first { $0.kind == "note" }?.photo, Data([1, 2, 3]))
    }

    private struct Block111: Decodable {
        var id: UUID
        var name: String
        var deviceID: String?
        var startMinute: Int
        var endMinute: Int
    }

    /// Unreadable shifts are no shifts to 1.1.1, and then every phone rings.
    func testItCanReadShiftsSavedHere() throws {
        try Shifts.save([ShiftBlock(name: "Ala", deviceID: nil, startMinute: 1260, endMinute: 120), ShiftBlock(name: "Kiley", deviceID: "KILEY", startMinute: 120, endMinute: 420)], to: baby, in: context)
        let blocks = try JSONDecoder().decode([Block111].self, from: Data(XCTUnwrap(baby.shiftsJSON).utf8))
        XCTAssertEqual(blocks.map(\.name), ["Ala", "Kiley"])
        XCTAssertEqual(blocks.map(\.deviceID), [nil, "KILEY"])
        XCTAssertEqual(blocks.map { [$0.startMinute, $0.endMinute] }, [[1260, 120], [120, 420]])
        try Shifts.takeOver(baby, in: context)
        XCTAssertEqual(baby.onDutyDeviceID, Prefs.deviceID, "1.1.1 goes by the phone, never by the name")
        XCTAssertNotNil(baby.onDutyName)
    }
}
