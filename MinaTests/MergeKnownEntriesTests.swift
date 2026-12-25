import CoreData
import XCTest
@testable import Mina

/// The shared log can have an entry of this one already: the partner imported
/// the file it was exported to, or a merge stopped with the phone full. What the
/// parent has added to theirs since goes with their log, unless it moves too.
final class MergeKnownEntriesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var local: Baby!
    private var shared: Baby!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        local = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        shared = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        Prefs.selectedBabyID = nil
    }

    private var merged: [LogEntry] { logbook.entries(for: shared, from: .distantPast, in: context) }

    func testAPhotoAndANoteAddedSinceTheFileWasMadeComeAlong() throws {
        let smile = try logbook.add(EntryDraft(kind: .milestone, startedAt: start), to: local, in: context)
        let bottle = try logbook.add(EntryDraft(kind: .bottle, startedAt: start + 60), to: local, in: context)
        try Backup.importData(Backup.exportData(baby: local, in: context), into: shared, in: context)
        merged.first { $0.id == bottle.id }?.note = "Took it all"
        (smile.photo, smile.photoThumb, smile.note) = (Data(repeating: 7, count: 3000), Data([7, 1]), "At the cat")
        bottle.note = "She was tired"
        try context.save()

        XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 0, "none is new")
        XCTAssertEqual(merged.map(\.kind), [.bottle, .milestone])
        XCTAssertEqual(merged.last?.photo, Data(repeating: 7, count: 3000))
        XCTAssertEqual(merged.last?.photoThumb, Data([7, 1]))
        XCTAssertEqual(merged.last?.note, "At the cat")
        XCTAssertEqual(merged.first?.note, "Took it all", "what the shared log says stays")
    }

    /// "Woke up" on the widget while the backup is being written: her nap went
    /// on in the shared log.
    func testANapEndedDuringTheMergeIsOver() throws {
        let now = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded())
        let nap = try logbook.add(EntryDraft(kind: .sleep, startedAt: now - 1800), to: local, in: context)
        let feed = try logbook.startNursing(side: .left, for: local, at: now - 600, in: context)
        var backups = 0
        try logbook.merge(local, into: shared, in: context, beforeRemoval: { _ in
            backups += 1
            guard backups == 1 else { return }
            nap.endedAt = now - 60
            try self.logbook.endNursing(feed, at: now, in: self.context)
        })
        XCTAssertEqual(merged.first { $0.kind == .sleep }?.endedAt, now - 60)
        XCTAssertEqual(merged.first { $0.kind == .nursing }?.endedAt, now)
        XCTAssertEqual(merged.first { $0.kind == .nursing }?.label, "left 10m")
        XCTAssertEqual(backups, 2, "one with that in it as well")
    }
}
