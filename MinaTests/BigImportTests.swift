import CoreData
import XCTest
@testable import Mina

/// A file with two years of pictures is bigger than what iOS lets Mina hold, and
/// on a new phone it is all a family has. So it is read and saved in parts, and
/// has to come out as `Backup.decode` reads it whole.
final class BigImportTests: XCTestCase {
    private struct Broken: Error {}
    private final class CountingContext: NSManagedObjectContext, @unchecked Sendable {
        var saves = 0
        var failingSave: Int?
        var picturesPerSave: [Int] = []
        override func save() throws {
            saves += 1
            if saves == failingSave { throw Broken() }
            picturesPerSave.append(((try? fetch(LogEntry.request())) ?? []).filter { $0.photo != nil }.count)
            try super.save()
        }
    }

    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var context: CountingContext!
    private var baby: Baby!

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = CountingContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = logbook.persistence.container.persistentStoreCoordinator
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        context.saves = 0
        context.picturesPerSave = []
    }

    override func tearDown() { (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks }

    private var log: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    /// Eight notes with a picture each, two naps nobody ended and a nursing timer.
    private func file(name: String = "Mina", pictureSize: Int = 2_000) -> Backup.File {
        func entry(_ kind: EntryKind, _ hour: Double, _ edit: (inout Backup.Entry) -> Void = { _ in }) -> Backup.Entry {
            var entry = Backup.Entry(id: UUID(), kind: kind.rawValue, startedAt: start.addingTimeInterval(hour * 3600), amountML: 0, weightGrams: 0, lengthCM: 0, headCM: 0, temperatureC: 0)
            edit(&entry)
            return entry
        }
        var entries = (1...8).map { index in
            entry(.note, Double(index)) {
                $0.note = "\\\"},{\"entries\" : [ \(index) ]}\n\\"
                $0.photo = Data((0..<pictureSize).map { UInt8(truncatingIfNeeded: $0 * index) })
                $0.photoThumb = Data([UInt8(index), 1])
            }
        }
        entries.insert(entry(.sleep, 2.5), at: 0)
        entries.insert(entry(.sleep, 6.5), at: 5)
        entries.append(entry(.nursing, 7.5) { $0.label = "left:\(Int(start.timeIntervalSince1970 + 7.5 * 3600))"; $0.side = "left"; $0.loggedBy = "Zoë 👶🏽" })
        return Backup.File(exportedAt: start.addingTimeInterval(9 * 3600), babyName: name, birthDate: start, photoCount: 8, photoBytes: 8 * pictureSize, entries: entries)
    }

    private func reading(_ data: Data) throws -> Backup.File { try Backup.read(size: data.count) { data.subdata(in: $0) } }

    /// Everything in it, with the pictures it reads later.
    private func text(_ file: Backup.File) throws -> String {
        var file = file
        if let whole = file.whole { file.entries = try file.entries.indices.map(whole) }
        return String(decoding: try Backup.encode(file, as: .sortedKeys), as: UTF8.self)
    }

    // MARK: The same file

    func testItReadsWhatIsReadInOneGo() throws {
        let odd = file(name: "\"entries\" : [ {} ], \\")
        let entry = #"{"amountML":1.5,"headCM":0,"id":"0F6E0C0A-2B1B-4C43-9A5B-1D8D6D0C8E11","kind":"bottle","lengthCM":0,"startedAt":"2026-05-28T20:26:40Z","temperatureC":0,"weightGrams":0,"new":{"entries":[{"a":"]"}]}}"#
        let empty = Backup.File(babyName: "Mina", birthDate: nil, entries: [])
        var files: [(String, Data)] = [
            ("1.1.1", Data(UpdateFrom111Tests.backup111.utf8)),
            ("compact", try Backup.encode(odd, as: [])),
            ("pretty", try Backup.encode(odd, as: [.prettyPrinted, .sortedKeys])),
            ("empty", try Backup.encode(empty, as: .sortedKeys)),
            ("empty, pretty", try Backup.encode(empty, as: .prettyPrinted)),
            ("entries first, 1.0.0", Data(#"{"entries":[\#(entry)],"babyName":"entries","version":1}"#.utf8)),
            ("unknown keys", Data(#" {"a":[{"entries":[1]},[]],"b":{"entries":[{}]}, "entries" :\#r\#n[\#t\#(entry) , \#(entry)\#n] ,"babyName":"Mina","entry":[{}],"z":null}\#n "#.utf8)),
        ]
        // As the automatic backups have it: no pictures, only that there are some.
        var bare = odd
        for index in bare.entries.indices where bare.entries[index].photo != nil { (bare.entries[index].photo, bare.entries[index].photoThumb) = (Data(), nil) }
        files.append(("automatic", try Backup.encode(bare, as: .sortedKeys)))
        for (name, data) in files {
            var whole = try Backup.decode(data), parts = try reading(data)
            if name.hasPrefix("e") || name.hasPrefix("unknown") { (whole.exportedAt, parts.exportedAt) = (start, start) }   // read as now
            XCTAssertEqual(try text(parts), try text(whole), name)
            XCTAssertEqual(parts.entries.map(\.id), whole.entries.map(\.id), name)
            XCTAssertEqual(parts.entries.map { $0.photo != nil }, whole.entries.map { $0.photo != nil }, name)
        }
    }

    /// Cut off anywhere, or with one character gone or wrong: both refuse it, or
    /// both read the same.
    func testItRefusesWhatIsRefusedInOneGo() throws {
        var small = file(pictureSize: 4)
        small.entries = Array(small.entries[..<3])
        let data = try Backup.encode(small, as: .sortedKeys)
        var damaged = (0..<data.count).map { Data(data.prefix($0)) }
        for index in data.indices {
            var copy = data
            copy.remove(at: index)
            damaged.append(copy)
            for byte in "{}[],\"\\0 ".utf8 where byte != data[index] {
                copy = data
                copy[index] = byte
                damaged.append(copy)
            }
        }
        for (index, data) in damaged.enumerated() {
            let whole = try? Backup.decode(data), parts = try? reading(data)
            guard (whole == nil) == (parts == nil) else { return XCTFail("\(index): \(whole == nil ? "read" : "refused") \(String(decoding: data, as: UTF8.self))") }
            guard var whole, var parts else { continue }
            (whole.exportedAt, parts.exportedAt) = (start, start)
            guard try text(whole) == text(parts) else { return XCTFail("\(index): \(String(decoding: data, as: UTF8.self))") }
        }
    }

    func testAFileCutOffChangesNothing() throws {
        let data = try Backup.encode(file(), as: .prettyPrinted), url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        for size in [data.count - 1, data.count * 2 / 3, 10, 0] {
            try data.prefix(size).write(to: url)
            XCTAssertThrowsError(try Backup.add(Backup.read(url), to: baby, in: context)) { XCTAssertTrue($0 is Backup.ImportError, "\($0)") }
        }
        XCTAssertEqual(context.saves, 0)
        try data.write(to: url)
        XCTAssertEqual(try Backup.add(Backup.read(url), to: baby, in: context), 11)
        XCTAssertEqual(log.filter { $0.photo?.count == 2_000 }.count, 8)
    }

    // MARK: In parts

    func testOnePictureIsReadAtATimeAndAFewAreSaved() throws {
        let data = try Backup.encode(file(pictureSize: 300_000), as: .sortedKeys)
        final class Reads: @unchecked Sendable { var sizes: [Int] = [] }
        let reads = Reads()
        let file = try Backup.read(size: data.count) { reads.sizes.append($0.count); return data.subdata(in: $0) }
        XCTAssertLessThan(try XCTUnwrap(reads.sizes.max()), 1_100_000)
        XCTAssertLessThan(file.entries.reduce(0) { $0 + ($1.photo?.count ?? 0) + ($1.photoThumb?.count ?? 0) }, 1)
        XCTAssertEqual(try Backup.add(file, to: baby, in: context, step: 700_000), 11)
        XCTAssertEqual(context.picturesPerSave, [3, 6, 8], "three of 300 KB pass the 700 KB that are kept at once")
    }

    func testImportIgnoresImpossibleSideSwitches() throws {
        var backup = file()
        let index = try XCTUnwrap(backup.entries.firstIndex { $0.kind == "nursing" })
        backup.entries[index].label = "left:1780027000|right:1780027300|left:NaN|left:inf|left:-1e30|right:1e30"
        backup.exportedAt = start.addingTimeInterval(2 * 86_400)
        try Backup.add(backup, to: baby, in: context)
        let feed = try XCTUnwrap(log.first { $0.kind == .nursing })
        XCTAssertEqual(feed.endedAt, Date(timeIntervalSince1970: 1_780_027_300))
        XCTAssertEqual(feed.label, "left 5m · right <1m")
        for seconds in [Double.nan, .infinity, -.infinity, 1e30, -1e30] {
            XCTAssertEqual(Format.duration(seconds), "<1m")
        }
    }

    /// Saved in parts or at once, the timers left open end at the same time.
    func testThePartsAddUpToTheSameLog() throws {
        let file = file(), other = PersistenceController(inMemory: true)
        let twin = try Logbook(persistence: other).createBaby(name: "Mina", birthDate: start, in: other.container.viewContext)
        try Backup.add(file, to: baby, in: context, step: 1)
        try Backup.add(file, to: twin, in: other.container.viewContext, step: .max)
        func rows(_ baby: Baby, _ context: NSManagedObjectContext) throws -> Set<String> { Set(try Backup.makeFile(baby: baby, in: context).entries.map { "\($0)" }) }
        XCTAssertEqual(try rows(baby, context), try rows(twin, other.container.viewContext))
        XCTAssertEqual(log.filter { $0.kind == .sleep }.map { $0.duration() ?? 0 }, [9_000, 14_400])
        XCTAssertTrue(log.allSatisfy { ![.sleep, .nursing].contains($0.kind) || $0.endedAt != nil })
    }

    /// Storage full, or the file gone: what is in is whole, and the same file
    /// adds the rest, each entry once.
    func testStoppedAtAnySaveOrReadTheSameFileAddsTheRest() throws {
        let whole = try Backup.encode(file(), as: .sortedKeys)
        final class Reads: @unchecked Sendable { var left = Int.max }
        for stop in 1...8 {
            for bySave in [true, false] {
                for entry in log { context.delete(entry) }
                try context.save()
                let reads = Reads()
                let file = try Backup.read(size: whole.count) { range in
                    reads.left -= 1
                    if reads.left < 0 { throw Broken() }
                    return whole.subdata(in: range)
                }
                (context.saves, context.failingSave) = (0, bySave ? stop : nil)
                if !bySave { reads.left = stop - 1 }
                XCTAssertThrowsError(try Backup.add(file, to: baby, in: context, step: 1)) { error in
                    let stopped = error as? Backup.Stopped
                    XCTAssertEqual(stopped?.added ?? 0, log.count)
                    XCTAssertEqual(stopped == nil, log.isEmpty)
                    if stopped != nil { XCTAssertTrue(error.localizedDescription.contains("Import the same file again"), error.localizedDescription) }
                }
                XCTAssertFalse(context.hasChanges, "nothing half added is left to be saved with the next feed")
                let before = log.count
                context.failingSave = nil
                reads.left = .max
                XCTAssertNil(try ImportQuestion(file, into: baby, in: context))
                XCTAssertEqual(try Backup.add(file, to: baby, in: context, step: 1), 11 - before)
                XCTAssertEqual(log.count, 11)
                XCTAssertEqual(Set(log.compactMap(\.id)).count, 11)
                XCTAssertEqual(log.filter { $0.photo?.count == 2_000 }.count, 8)
                XCTAssertEqual(try Backup.add(file, to: baby, in: context), 0)
            }
        }
    }

    /// A gigabyte goes in a bit at a time now, and would take the last of the
    /// room with it. Then the next feed can't be saved.
    func testItLeavesRoomForTheNextFeed() throws {
        var free = AutoBackup.roomForTheLog + 7_000
        let file = file()
        XCTAssertThrowsError(try Backup.add(file, to: baby, in: context, step: 2_000, freeSpace: { free -= 2_000; return free })) { error in
            XCTAssertEqual((error as? Backup.Stopped)?.added, log.count)
            XCTAssertEqual(((error as? Backup.Stopped)?.cause as? CocoaError)?.code, .fileWriteOutOfSpace)
        }
        XCTAssertEqual(log.filter { $0.photo != nil }.count, 3)
        // Without that much to add, it is tried as before.
        let before = log.count
        XCTAssertEqual(try Backup.add(file, to: baby, in: context, freeSpace: { 0 }), 11 - before)
        XCTAssertEqual(log.count, 11)
    }

    /// The alarm and the widgets hear of it once, also when it stopped.
    func testTheRestOfMinaHearsOnce() throws {
        var heard = 0
        Logbook.anyEntryLogged = { _, _ in heard += 1 }
        context.failingSave = 4
        XCTAssertThrowsError(try Backup.add(file(), to: baby, in: context, step: 1))
        XCTAssertEqual(heard, 1)
        try Backup.add(file(), to: baby, in: context, step: 1)
        XCTAssertEqual(heard, 2)
    }
}
