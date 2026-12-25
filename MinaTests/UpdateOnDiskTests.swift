import CoreData
import XCTest
@testable import Mina

/// The update from 1.1.1 against real files: written with its model, opened by this
/// version, and read with its model again, as the partner does who hasn't updated.
/// In memory both logs are one store and nothing is anybody's shared one, so there
/// these pass whatever happens to the second file.
@MainActor
final class UpdateOnDiskTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private var folder: URL!
    private var before: [String: Any] = [:]
    /// Settings of nobody's.
    private var defaults: UserDefaults!
    private var files: [URL] { ["Mina.sqlite", "Mina-shared.sqlite"].map { folder.appendingPathComponent($0) } }
    /// Half past two yesterday, in nobody's shift.
    private let now = Calendar.current.date(bySettingHour: 14, minute: 30, second: 0, of: .now.addingTimeInterval(-86_400))!

    override func setUp() async throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: folder.lastPathComponent)
        before = Prefs.defaults.dictionaryRepresentation()
    }

    override func tearDown() async throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        let after = Prefs.defaults.dictionaryRepresentation()
        for key in Set(before.keys).union(after.keys) where (after[key] as? NSObject)?.isEqual(before[key]) != true { Prefs.defaults.set(before[key], forKey: key) }
        defaults.removePersistentDomain(forName: folder.lastPathComponent)
        try FileManager.default.removeItem(at: folder)
    }

    /// Mina, this version, on the two files.
    private func launch() -> Logbook {
        let persistence = PersistenceController(cloud: false, folder: folder)
        XCTAssertNil(persistence.loadError)
        return Logbook(persistence: persistence)
    }

    private func quit(_ logbook: Logbook) throws {
        logbook.persistence.container.viewContext.reset()
        let coordinator = logbook.persistence.container.persistentStoreCoordinator
        for store in coordinator.persistentStores { try coordinator.remove(store) }
    }

    /// Every column of every entry, whose it is, and the file it is in.
    private func rows(_ context: NSManagedObjectContext) throws -> [UUID: [String: NSObject]] {
        var rows: [UUID: [String: NSObject]] = [:]
        for entry in try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "LogEntry")) {
            var row = entry.dictionaryWithValues(forKeys: Array(entry.entity.attributesByName.keys)).compactMapValues { $0 as? NSObject }
            row["baby"] = entry.value(forKeyPath: "baby.id") as? NSObject
            row["file"] = entry.objectID.persistentStore?.url.map { NSString(string: $0.lastPathComponent) }
            XCTAssertNil(rows.updateValue(row, forKey: try XCTUnwrap(entry.value(forKey: "id") as? UUID)), "there twice")
        }
        return rows
    }

    private func rowsReadBy111() throws -> [UUID: [String: NSObject]] {
        var rows: [UUID: [String: NSObject]] = [:]
        try UpdateFrom111.open(files) { context, _ in rows = try self.rows(context) }
        return rows
    }

    // MARK: Her own log

    /// Any other hash, and the first launch after the update would have to rewrite the
    /// log, or couldn't open it; and iCloud would have to learn of the difference.
    func testTheModelIsStillTheOneOf111() async throws {
        XCTAssertEqual(MinaModel.model.entityVersionHashesByName, Phone111.model.entityVersionHashesByName)
        XCTAssertEqual(MinaModel.model.entitiesByName.keys.sorted(), ["Baby", "LogEntry"])
    }

    func testAllOfItIsThereAndLeftAsItWas() async throws {
        // Large enough that Core Data keeps it in a file of its own.
        let phone = Phone111(now: now), full = Data((0..<600_000).map { UInt8(truncatingIfNeeded: ($0 &* 31) ^ ($0 >> 8)) })
        try UpdateFrom111.put(phone, in: folder, defaults: defaults, photo: (full, Data([1, 2, 3])))
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(ofType: NSSQLiteStoreType, at: files[0])
        XCTAssertTrue(MinaModel.model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata), "opened as it is, not rewritten")
        let written = try rowsReadBy111()
        XCTAssertEqual(written.count, phone.entries().count)

        let logbook = launch(), context = logbook.persistence.container.viewContext
        XCTAssertEqual(try rows(context), written)
        let ada = try XCTUnwrap(logbook.currentBaby(in: context))
        XCTAssertEqual(ada.id, phone.baby)
        XCTAssertEqual(ada.name, "Ada")
        XCTAssertEqual(Shifts.blocks(for: ada).map(\.name), ["Sam", "Kim"])
        XCTAssertFalse(logbook.persistence.isShared(ada))
        let note = try XCTUnwrap(logbook.entries(for: ada, from: .distantPast, in: context).first { $0.kind == .note })
        XCTAssertEqual(note.photo, full)
        XCTAssertEqual(logbook.ongoingSleep(for: ada, in: context)?.startedAt, now.addingTimeInterval(-35 * 60), "the nap goes on")
        try quit(logbook)
        XCTAssertEqual(try rowsReadBy111(), written, "looking at it changes nothing")
    }

    /// Never over a log that is there, nor over the settings of a phone in use.
    func testAPhoneIsOnlyPutInPlaceWhereThereIsNone() async throws {
        let phone = Phone111(now: now)
        try UpdateFrom111.put(phone, in: folder, defaults: defaults)
        let written = try rowsReadBy111(), settings = defaults.persistentDomain(forName: folder.lastPathComponent)
        XCTAssertThrowsError(try UpdateFrom111.put(Phone111(), in: folder, defaults: XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)))) { XCTAssertTrue($0 is UpdateFrom111.Taken) }
        let empty = folder.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        XCTAssertThrowsError(try UpdateFrom111.put(Phone111(), in: empty, defaults: defaults)) { XCTAssertTrue($0 is UpdateFrom111.Taken) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: empty.path), [])
        XCTAssertEqual(try rowsReadBy111(), written)
        XCTAssertEqual(defaults.persistentDomain(forName: folder.lastPathComponent) as NSDictionary?, settings as NSDictionary?)
    }

    // MARK: The parent who was invited

    /// Puts the invited parent's phone in place, with its settings as this one's.
    private func invitedPhone(now: Date) throws -> Phone111 {
        let phone = Phone111(isInvited: true, now: now)
        try UpdateFrom111.put(phone, in: folder, defaults: defaults)
        for key in Prefs.defaults.dictionaryRepresentation().keys where key.hasPrefix("feedAlarm") || key.hasPrefix("goals.") { Prefs.defaults.removeObject(forKey: key) }
        (Prefs.selectedBabyID, Prefs.shownBabyID) = (nil, nil)
        for (key, value) in defaults.persistentDomain(forName: folder.lastPathComponent) ?? [:] { Prefs.defaults.set(value, forKey: key) }
        return phone
    }

    /// Every question to the log is for the entries of one baby, and each file numbers
    /// its babies from one: here she is the first in both. The simulator has shown it (iOS 26.5).
    func testNeitherLogAnswersForTheOther() async throws {
        let phone = try invitedPhone(now: .now), logbook = launch(), context = logbook.persistence.container.viewContext
        for baby in try context.fetch(Baby.request()) {
            let isTheirs = baby.id == phone.baby
            var draft = EntryDraft(kind: .stash, startedAt: phone.now)
            draft.amountML = isTheirs ? 60 : 90
            try logbook.add(draft, to: baby, in: context)
            let log = logbook.entries(for: baby, from: .distantPast, in: context)
            XCTAssertEqual(log.count, isTheirs ? phone.entries().count + 1 : 2)
            XCTAssertTrue(log.allSatisfy { $0.baby == baby })
            XCTAssertEqual(try context.count(for: LogEntry.request(for: baby, from: .distantPast)), log.count)
            XCTAssertEqual(logbook.lastFeed(for: baby, in: context)?.startedAt, phone.now.addingTimeInterval(isTheirs ? -3600 : -9 * 86_400))
            XCTAssertEqual(logbook.stashBalance(for: baby, in: context), isTheirs ? 60 : 90)
        }
        try quit(logbook)
    }

    /// Two logs of an Ada, and nothing picked: 1.1.1 went by which file it is.
    func testGoalsAlarmAndAnswerAreForTheSharedLog() async throws {
        let phone = try invitedPhone(now: now), logbook = launch(), persistence = logbook.persistence, context = persistence.container.viewContext
        let babies = try context.fetch(Baby.request()), shown = try XCTUnwrap(persistence.preferredBaby(from: babies))
        XCTAssertEqual(babies.count, 2)
        XCTAssertEqual(shown.id, phone.baby)
        XCTAssertTrue(persistence.isShared(shown))

        logbook.givePhonesGoals(in: context)
        XCTAssertEqual(Goals.custom(for: phone.baby).count, 6)
        XCTAssertEqual(Goals.custom(for: phone.own), [:])

        func offer(_ skipping: (Baby) -> Bool) -> MergeOffer? { MergeOffer.find(in: babies, isShared: persistence.isShared, skipping: skipping) }
        XCTAssertNotNil(offer { _ in false })
        XCTAssertNil(offer { Prefs.defaults.bool(forKey: MergeOffer.declinedKey($0)) }, "\"Keep both\" was said on 1.1.1")

        let old = try XCTUnwrap(Prefs.defaults.string(forKey: "feedAlarmID").flatMap(UUID.init))
        var held: Set<UUID> = [old]
        let system = AlarmSystem(held: { Array(held) }, cancel: { held.remove($0) }, schedule: { id, _, _ in held.insert(id).inserted })
        let children = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now))
        XCTAssertEqual(children.map(\.babyID), [phone.baby.uuidString])
        await FeedAlarmSlot.sync(children, forgetting: [], with: system, settingsChanged: false, now: now)
        XCTAssertEqual(held, [old], "neither cancelled nor set twice")
        XCTAssertEqual(FeedAlarmSlot(babyID: phone.baby.uuidString).alarmID, old)
        try quit(logbook)
    }

    /// The other parent sees only what is in the shared file, and may read it with 1.1.1.
    func testWhatIsLoggedAfterTheUpdateIsReadBy111() async throws {
        let phone = try invitedPhone(now: now), written = try rowsReadBy111()
        let logbook = launch(), context = logbook.persistence.container.viewContext
        let ada = try XCTUnwrap(logbook.currentBaby(in: context))
        try logbook.endSleep(for: ada, at: now, in: context)
        for (index, kind) in EntryKind.allCases.enumerated() {
            var draft = EntryDraft(kind: kind, startedAt: now.addingTimeInterval(Double(index) * 60))
            draft.endedAt = kind.isTimed ? draft.startedAt.addingTimeInterval(30) : nil
            try logbook.add(draft, to: ada, in: context)
        }
        let nursing = try logbook.startNursing(side: .left, for: ada, at: now.addingTimeInterval(1800), in: context)
        try logbook.switchNursingSide(nursing, at: now.addingTimeInterval(2100), in: context)
        let running = try XCTUnwrap(nursing.id)
        try quit(logbook)

        let read = try rowsReadBy111(), new = read.filter { written[$0.key] == nil }
        XCTAssertEqual(new.count, EntryKind.allCases.count + 1)
        for row in new.values {
            XCTAssertEqual(row["file"] as? String, "Mina-shared.sqlite")
            XCTAssertEqual(row["baby"] as? UUID, phone.baby)
            XCTAssertEqual(row["deviceID"] as? String, phone.phone)
            XCTAssertTrue(row["startedAt"] is Date && row["createdAt"] is Date)
        }
        XCTAssertEqual(Set(new.values.compactMap { $0["kindRaw"] as? String }), Set(EntryKind.allCases.map(\.rawValue)))
        // It counts everything open as going on now.
        let open = read.filter { !($0.value["endedAt"] is Date) && ["sleep", "nursing"].contains($0.value["kindRaw"] as? String) }
        XCTAssertEqual(Array(open.keys), [running])
        let parts = (open[running]?["label"] as? String ?? "").components(separatedBy: "|").map { $0.components(separatedBy: ":").first }
        XCTAssertEqual(parts, ["left", "right"], "or it can't end it")
        let changed = written.filter { read[$0.key] != $0.value }
        XCTAssertEqual(changed.values.map { $0["kindRaw"] as? String }, ["sleep"], "only the nap that ended")
    }

    /// "Keep both" can be taken back. What moves is written into one file and deleted
    /// from the other, and a nap left open on either side is hours of sleep to 1.1.1.
    func testAMergeLeavesNothingOpenOrBehind() async throws {
        let phone = try invitedPhone(now: .now), logbook = launch(), context = logbook.persistence.container.viewContext
        let babies = try context.fetch(Baby.request())
        let theirs = try XCTUnwrap(babies.first { $0.id == phone.baby }), own = try XCTUnwrap(babies.first { $0.id == phone.own })
        func ago(_ minutes: Double) -> Date { phone.now.addingTimeInterval(-minutes * 60) }
        try logbook.endSleep(for: theirs, at: ago(25), in: context)
        try logbook.add(EntryDraft(kind: .sleep, startedAt: ago(20)), to: own, in: context)
        try logbook.add(EntryDraft(kind: .sleep, startedAt: ago(10)), to: theirs, in: context)
        var picture = EntryDraft(kind: .note, startedAt: ago(150))
        picture.photo = EntryPhoto(full: Data(repeating: 7, count: 600_000), thumb: Data([1, 2, 3]))
        let note = try XCTUnwrap(logbook.add(picture, to: own, in: context).id)
        let count = try rows(context).count
        XCTAssertEqual(try logbook.merge(own, into: theirs, in: context), 3)
        try quit(logbook)

        let read = try rowsReadBy111()
        XCTAssertEqual(read.count, count)
        XCTAssertEqual(Set(read.values.map { $0["file"] as? String }), ["Mina-shared.sqlite"])
        XCTAssertEqual(Set(read.values.map { $0["baby"] as? UUID }), [phone.baby])
        XCTAssertEqual(read[note]?["photo"] as? Data, Data(repeating: 7, count: 600_000))
        let open = read.values.filter { $0["kindRaw"] as? String == "sleep" && !($0["endedAt"] is Date) }
        XCTAssertEqual(open.count, 1, "she sleeps once")
        try UpdateFrom111.open(files) { context, _ in
            XCTAssertEqual(try context.count(for: NSFetchRequest<NSManagedObject>(entityName: "Baby")), 1)
        }
    }
}
