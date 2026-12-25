import CloudKit
import CoreData
import XCTest
@testable import Mina

/// A second "Mina" by mistake, or a child made up to try things out with. Up to
/// now she stayed for good, with an alarm of her own.
@MainActor
final class RemoveBabyTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var backups: AutoBackup!
    private var mina: Baby!
    private var olivia: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
        mina = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        olivia = try logbook.createBaby(name: "Olivia", birthDate: start, in: context)
        Prefs.selectedBabyID = olivia.id
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: backups.root)
        clear()
        await WatchBridge.shared.logKept(logbook: logbook)   // nothing left in memory for the next test
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (logbook, backups, mina, olivia) = (nil, nil, nil, nil)
    }

    private func clear() {
        OwnLog.latest = nil
        for key in [Prefs.selectedBabyKey, Prefs.shownBabyKey, Prefs.feedAlertChoicesKey, Prefs.ownLogArrivingKey, Goals.customKey, RemovedLogs.key, "merge.into",
                    "watch.keptTaps", "watch.handledTaps", "watch.awakeWithoutNap"] + SharingEnded.keys { Prefs.defaults.removeObject(forKey: key) }
    }

    @discardableResult
    private func log(_ count: Int, for baby: Baby, from hour: Double = 0) throws -> [UUID] {
        try (0..<count).map { index in
            var draft = EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(hour * 3600 + Double(index) * 1200))
            draft.amountML = 90
            return try XCTUnwrap(logbook.add(draft, to: baby, in: context).id)
        }
    }

    private func remove(_ baby: Baby, offer: () -> RemoveBaby.Offer = { .yes }) async throws {
        try await RemoveBaby.remove(baby, in: context, logbook: logbook, backups: backups, patience: 0, offer: offer)
    }

    private func babies() throws -> [String] { try context.fetch(Baby.request()).map(\.displayName) }
    private func ids(_ baby: Baby) throws -> Set<UUID> { try logbook.entryIDs(for: baby, in: context) }
    private func gone() throws -> [LostLog] { backups.lostLogs(notOf: Set(try context.fetch(Baby.request()).compactMap(\.id))) }

    private func assertStays(_ words: String, line: UInt = #line, _ work: () async throws -> Void) async throws {
        let before = try ids(olivia)
        do {
            try await work()
            XCTFail("removed", line: line)
        } catch {
            XCTAssertTrue(error.localizedDescription.hasPrefix("Olivia is still here, and nothing was deleted. "), error.localizedDescription, line: line)
            XCTAssertTrue(error.localizedDescription.contains(words), error.localizedDescription, line: line)
        }
        XCTAssertTrue(try ids(olivia).isSuperset(of: before), line: line)
        XCTAssertEqual(Prefs.selectedBabyID, olivia.id, line: line)
        XCTAssertFalse(RemovedLogs.contains(try XCTUnwrap(olivia.id)), line: line)
    }

    // MARK: For whom

    func testOnlyForALogNobodyElseHas() async throws {
        XCTAssertEqual(RemoveBaby.offer(others: .nobody, isInStep: true), .yes)
        XCTAssertEqual(RemoveBaby.offer(others: .nobody, isInStep: false), .notSure, "it can have been shared on the iPad")
        for isInStep in [true, false] {
            XCTAssertEqual(RemoveBaby.offer(others: .accepted, isInStep: isInStep), .shared)
            XCTAssertEqual(RemoveBaby.offer(others: .invited, isInStep: isInStep), .shared)
        }
        XCTAssertNil(RemoveBaby.whyNot(.yes, "Olivia"))
        XCTAssertNil(RemoveBaby.whyNot(.no, "Olivia"))
        for offer in [RemoveBaby.Offer.shared, .notSure] { XCTAssertNotNil(RemoveBaby.whyNot(offer, "Olivia")) }

        XCTAssertEqual(RemoveBaby.offer(for: olivia, in: context, persistence: logbook.persistence, isInStep: true), .yes)
        context.delete(mina)
        try context.save()
        XCTAssertEqual(RemoveBaby.offer(for: olivia, in: context, persistence: logbook.persistence, isInStep: true), .no, "the only one")
    }

    func testOnlyOnceICloudHasAnswered() async throws {
        func isInStep(_ account: CKAccountStatus = .available, isOffline: Bool = false, after seconds: Double = 60) -> Bool {
            RemoveBaby.isInStep(account, isOffline: isOffline, now: start + seconds)
        }
        XCTAssertFalse(isInStep(), "nothing heard since Mina was opened")
        XCTAssertTrue(isInStep(.noAccount), "signed out, it is only here")
        OwnLog.latest = (end: nil, failed: false)
        XCTAssertFalse(isInStep(), "still loading")
        OwnLog.latest = (end: start, failed: true)
        XCTAssertFalse(isInStep())
        OwnLog.latest = (end: start, failed: false)
        XCTAssertFalse(isInStep(after: 5), "more may follow")
        XCTAssertTrue(isInStep())
        XCTAssertFalse(isInStep(isOffline: true))
        XCTAssertFalse(isInStep(after: 90_000), "a day without a word")
        for account in [CKAccountStatus.couldNotDetermine, .restricted, .temporarilyUnavailable] { XCTAssertFalse(isInStep(account)) }
        Prefs.defaults.set(true, forKey: Prefs.ownLogArrivingKey)
        OwnLog.latest = nil
        XCTAssertFalse(isInStep(), "a new phone")
    }

    func testOfflineIsForgottenWithTheNextStepThatWorks() async throws {
        var troubles = SyncTroubles()
        XCTAssertFalse(troubles.isOffline)
        troubles.failed("Your log Export", NSError(domain: "CKErrorDomain", code: SyncTrouble.networkUnavailable))
        XCTAssertTrue(troubles.isOffline)
        troubles.worked("Shared log Import")
        XCTAssertFalse(troubles.isOffline)
    }

    // MARK: The question

    func testItSaysWhatGoesAndWhereTheBackupIs() async throws {
        XCTAssertTrue(RemoveBaby.question(olivia, in: context, now: start).hasPrefix("Olivia has no entries. She goes from this phone and from every other device"))
        XCTAssertFalse(RemoveBaby.question(olivia, in: context, now: start).contains("backup"))
        try log(3, for: olivia)
        let question = RemoveBaby.question(olivia, in: context, now: start)
        XCTAssertTrue(question.hasPrefix("Olivia and 3 entries go from this phone"), question)
        XCTAssertTrue(question.contains("Settings → Automatic backups"), question)
        XCTAssertFalse(question.contains("Another phone"), question)

        // Two parents with one Apple Account share nothing, and both have her.
        let kims = try XCTUnwrap(context.fetch(LogEntry.request()).first)
        (kims.deviceID, kims.loggedBy) = ("kims-phone", "Kim")
        XCTAssertTrue(RemoveBaby.question(olivia, in: context, now: start).contains("Another phone logs for her as well"))
    }

    /// The one by mistake is called like the real one.
    func testOfTwoWithOneNameTheOtherIsCounted() async throws {
        olivia.name = "mina"
        try log(1, for: olivia)
        try log(4, for: mina)
        XCTAssertTrue(RemoveBaby.question(olivia, in: context, now: start).contains("The other log for Mina, with 4 entries, stays."))
        XCTAssertTrue(RemoveBaby.question(mina, in: context, now: start).contains("The other log for mina, with 1 entry, stays."))
    }

    // MARK: Removing

    func testSheGoesWithAllThatIsHersAndTheOtherStays() async throws {
        let hers = try log(5, for: olivia), others = try log(4, for: mina)
        let id = try XCTUnwrap(olivia.id), minasID = try XCTUnwrap(mina.id)
        Prefs.feedAlertChoices = [id.uuidString: true, minasID.uuidString: false]
        Goals.setCustom([.feeds: 9], for: id)
        Goals.setCustom([.feeds: 7], for: minasID)
        for baby in [olivia, mina] { ShiftsFromBackup.keep([ShiftBlock(name: "Kim", startMinute: 0, endMinute: 60)], for: try XCTUnwrap(baby)) }
        defer { ShiftsFromBackup.forget(minasID) }

        try await remove(olivia)
        XCTAssertEqual(Prefs.defaults.dictionary(forKey: "shifts.fromBackup").map { Array($0.keys) }, [minasID.uuidString])
        XCTAssertEqual(try babies(), ["Mina"])
        XCTAssertEqual(try ids(mina), Set(others))
        XCTAssertEqual(try context.count(for: LogEntry.request()), 4, "none of hers is left without a baby")
        XCTAssertEqual(Prefs.selectedBabyID, minasID)
        XCTAssertEqual(Prefs.feedAlertChoices, [minasID.uuidString: false])
        XCTAssertEqual(Goals.custom(for: id), [:])
        XCTAssertEqual(Goals.custom(for: minasID), [.feeds: 7])

        let copy = try XCTUnwrap(gone().first)
        XCTAssertEqual([copy.id], [id])
        XCTAssertEqual(copy.name, "Olivia")
        XCTAssertEqual(Set(try Backup.decode(Data(contentsOf: copy.copy.url)).entries.map(\.id)), Set(hers))
        XCTAssertEqual(LostLog.offered(backups.lostLogs()), [], "the first screen doesn't bring her back")
    }

    func testAnEmptyLogGoesWithoutABackup() async throws {
        try await remove(olivia)
        XCTAssertEqual(try babies(), ["Mina"])
        XCTAssertEqual(try gone(), [])
    }

    func testNothingGoesWithoutABackup() async throws {
        try log(3, for: olivia)
        backups.freeSpace = { _ in 0 }
        try await assertStays("too full") { try await remove(olivia) }
        try? FileManager.default.removeItem(at: backups.root)
        backups.freeSpace = { _ in 10_000_000_000 }
        try Data("in the way".utf8).write(to: backups.root)
        try await assertStays("that didn't work") { try await remove(olivia) }
    }

    /// The nanny's watch, or a widget, while a year of pictures is copied.
    func testWhatIsLoggedDuringTheBackupIsBackedUpToo() async throws {
        try log(3, for: olivia)
        var late: [UUID] = []
        try await remove(olivia) {
            if late.isEmpty { late = (try? self.log(1, for: self.olivia, from: 5)) ?? [] }
            return .yes
        }
        XCTAssertEqual(try babies(), ["Mina"])
        let copy = try XCTUnwrap(gone().first).copy
        XCTAssertEqual(copy.entries, 4)
        XCTAssertTrue(try Backup.decode(Data(contentsOf: copy.url)).entries.contains { $0.id == late.first })
    }

    func testSheStaysWhileHerLogIsWrittenToOrOnceItIsShared() async throws {
        try log(3, for: olivia)
        var hour = 5.0
        try await assertStays("still being written to") {
            try await remove(olivia) { hour += 1; _ = try? self.log(1, for: self.olivia, from: hour); return .yes }
        }
        try await assertStays("shared with somebody now") { try await remove(olivia) { .shared } }
        try await assertStays("iCloud was bringing something in") { try await remove(olivia) { .notSure } }
        context.delete(mina)
        try context.save()
        try await assertStays("the only one left") { try await remove(olivia) }
    }

    // MARK: Back again

    func testSheComesBackAsHerselfAndOnlyOnce() async throws {
        let hers = try log(3, for: olivia), others = try log(2, for: mina), old = try XCTUnwrap(olivia.id)
        var milestone = EntryDraft(kind: .milestone, startedAt: start.addingTimeInterval(7200))
        milestone.photo = EntryPhoto(full: Data(repeating: 7, count: 3000), thumb: Data([7, 1]))
        try logbook.add(milestone, to: olivia, in: context)
        let birthday = olivia.birthDate
        try await remove(olivia)

        let lost = try XCTUnwrap(gone().first)
        XCTAssertNil(try backups.home(of: lost.copy, in: context))
        XCTAssertNil(try backups.putBack([lost], besideOthers: true, logbook: logbook, in: context))
        XCTAssertEqual(try babies(), ["Mina", "Olivia"])
        let back = try XCTUnwrap(context.fetch(Baby.request()).first { $0.displayName == "Olivia" })
        XCTAssertEqual(back.birthDate, birthday)
        XCTAssertEqual(try ids(back).count, 4)
        XCTAssertTrue(try ids(back).isSuperset(of: hers))
        XCTAssertEqual(try ids(mina), Set(others))
        XCTAssertEqual(logbook.entries(for: back, from: .distantPast, in: context).compactMap(\.photo), [Data(repeating: 7, count: 3000)])
        XCTAssertEqual(Prefs.selectedBabyID, back.id)
        XCTAssertEqual(logbook.baby(old, among: [mina, back]), back, "a shortcut or widget of hers")
        XCTAssertEqual(try gone(), [], "it is among her backups again")

        // Her daily copies on this parent's iPad still count as those of a lost log there.
        let copy = try XCTUnwrap(backups.copies(of: XCTUnwrap(back.id)).first), ipads = LostLog(id: old, name: "Olivia", birthDate: birthday, copy: copy)
        XCTAssertEqual(try backups.home(of: copy, in: context), back)
        XCTAssertThrowsError(try backups.putBack([ipads], besideOthers: true, logbook: logbook, in: context)) {
            XCTAssertTrue($0.localizedDescription.contains("are in Olivia's log"), $0.localizedDescription)
        }
        XCTAssertEqual(try context.count(for: LogEntry.request()), 6)
    }

    /// The wrong one of the two went.
    func testTheRealOneComesBackNextToTheOneByMistake() async throws {
        olivia.name = "Mina"
        let real = try log(4, for: olivia), typo = try log(1, for: mina)
        try await remove(olivia)
        XCTAssertNil(try backups.putBack(gone(), besideOthers: true, logbook: logbook, in: context))
        XCTAssertEqual(try babies(), ["Mina", "Mina"])
        XCTAssertEqual(try ids(mina), Set(typo))
        XCTAssertEqual(try ids(XCTUnwrap(context.fetch(Baby.request()).first { $0 != mina })), Set(real))
    }

    // MARK: What still arrives for her

    /// Made on the watch by the crib, with the phone in the kitchen.
    func testATapFromTheWatchWaitsForHerAndGoesToNobodyElse() async throws {
        try log(1, for: olivia)
        try await remove(olivia)
        let lost = try XCTUnwrap(gone().first), tapped = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded() - 3600)
        func tap(for id: UUID?) -> [String: Any] {
            ["action": "bottle", "babyID": id?.uuidString ?? "", "id": UUID().uuidString, "at": tapped.timeIntervalSince1970, "ml": 90.0]
        }
        await WatchBridge.shared.take(tap(for: lost.id), logbook: logbook)
        await WatchBridge.shared.take(tap(for: mina.id), logbook: logbook)
        XCTAssertEqual(try ids(mina).count, 1, "hers alone, and not held up by the other")
        XCTAssertEqual(Prefs.defaults.array(forKey: "watch.keptTaps")?.count, 1)
        let reply = await WatchBridge.shared.receive(tap(for: lost.id), logbook: logbook)
        XCTAssertEqual(reply["message"] as? String, LogbookError.logGone.localizedDescription)

        XCTAssertNil(try backups.putBack([lost], besideOthers: true, logbook: logbook, in: context))
        await WatchBridge.shared.logKept(logbook: logbook)
        context.refreshAllObjects()
        let back = try XCTUnwrap(context.fetch(Baby.request()).first { $0 != mina })
        XCTAssertEqual(logbook.entries(for: back, from: .distantPast, in: context).first?.startedAt, tapped, "the one that waited")
        XCTAssertEqual(try ids(back).count, 2)
        XCTAssertEqual(try ids(mina).count, 1)
    }

    func testAWidgetOrShortcutOfHersLogsForNobodyElse() async throws {
        let id = try XCTUnwrap(olivia.id)
        try await remove(olivia)
        XCTAssertThrowsError(try logbook.babyForTap(on: id.uuidString, in: context))
        XCTAssertEqual(try logbook.babyForTap(on: nil, in: context), mina)
        XCTAssertEqual(BabyQuery.entities(for: [id], among: [mina], logbook: logbook).map(\.name), ["A baby no longer in Mina"])
        do {
            _ = try await logbook.perform(babyID: BabyChoice.pick(id, from: [XCTUnwrap(mina.id)], selected: mina.id, logOpened: true)) { _, baby in baby.displayName }
            XCTFail("logged for somebody")
        } catch { XCTAssertEqual(error as? LogbookError, .logGone) }
        XCTAssertNil(MergeOffer.find(in: [mina], isShared: { _ in false }, skipping: { _ in false }))
    }

    func testAllThatRemindsOfHerIsNamed() async throws {
        let names = Reminders.every(for: try XCTUnwrap(olivia.id).uuidString)
        XCTAssertTrue(Set(names).isSuperset(of: VisitReminders.identifiers(for: olivia)))
        XCTAssertTrue(names.contains("next-feed.\(try XCTUnwrap(olivia.id).uuidString)"))
        XCTAssertTrue(Set(names).isDisjoint(with: Reminders.every(for: try XCTUnwrap(mina.id).uuidString)))
    }
}

/// One parent's phone and iPad. The iPad learns only through iCloud that a child
/// was removed, perhaps while her alarm is snoozed there.
@MainActor
final class RemoveBabyOnTwoDevicesTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private var settings: [String: Any] = [:]
    private var phone: SimulatedPhone!
    private var pad: SimulatedPhone!
    private var backups: AutoBackup!
    private let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    private let olivia = UUID()

    override func setUp() async throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        settings = SimulatedPhone.settings()
        Prefs.defaults.removeObject(forKey: Prefs.shownBabyKey)
        backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
        phone = try SimulatedPhone("Sam")
        pad = try SimulatedPhone("Sam", onTheAccountOf: phone)
        pad.deviceID = "sams-pad"
        // Mina was fed at 18:00, and Olivia, tried out an hour before, at 17:00.
        let feeds = [-6.0, -3, 0].map { (id: UUID(), at: evening.addingTimeInterval($0 * 3600)) }
        for device in [phone!, pad!] {
            let second = try device.logbook.createBaby(name: "Olivia", birthDate: XCTUnwrap(device.baby.birthDate), in: device.context)
            second.id = olivia
            for (baby, ago) in [(device.baby, 0.0), (second, 3600)] {
                for feed in feeds {
                    let entry = try device.logbook.add(EntryDraft(kind: .bottle, startedAt: feed.at.addingTimeInterval(-ago)), to: baby, in: device.context)
                    (entry.id, entry.createdAt, entry.deviceID) = (ago == 0 ? feed.id : UUID(), entry.startedAt, phone.deviceID)
                }
            }
            try device.context.save()
            device.picked = olivia
            try await device.refresh(evening)
        }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: backups.root)
        SimulatedPhone.restore(settings)
        for key in [RemovedLogs.key, Goals.customKey] { Prefs.defaults.removeObject(forKey: key) }
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (phone, pad, backups) = (nil, nil, nil)
    }

    private func hours(_ later: Double) -> Date { evening.addingTimeInterval(later * 3600) }

    private func removeOnThePhone(_ now: Date) async throws {
        let device = try XCTUnwrap(phone), second = try XCTUnwrap(device.context.fetch(Baby.request()).first { $0.id == olivia })
        try await device.use { try await RemoveBaby.remove(second, in: device.context, logbook: device.logbook, backups: backups, patience: 0) { .yes } }
        try await device.refresh(now)
    }

    /// What iCloud does on the iPad. A long log can go in pieces.
    private func padHears(_ now: Date, inPieces: Bool = false) async throws {
        let second = try XCTUnwrap(pad.context.fetch(Baby.request()).first { $0.id == olivia })
        if inPieces {
            for entry in pad.logbook.entries(for: second, from: .distantPast, in: pad.context) {
                pad.context.delete(entry)
                try pad.context.save()
                try await pad.refresh(now)
            }
        }
        pad.context.delete(second)
        try pad.context.save()
        try await pad.refresh(now)
    }

    func testHerAlarmGoesOnBothAndTheOtherChildsStays() async throws {
        XCTAssertEqual(Set(phone.alarms.values), [hours(2), hours(3)])
        XCTAssertEqual(Set(pad.alarms.values), [hours(2), hours(3)])
        try await removeOnThePhone(hours(1))
        XCTAssertEqual(Array(phone.alarms.values), [hours(3)])
        XCTAssertEqual(phone.picked, phone.baby.id)
        XCTAssertEqual(Set(pad.alarms.values), [hours(2), hours(3)], "it hasn't heard yet")

        try await padHears(hours(1.1))
        XCTAssertEqual(Array(pad.alarms.values), [hours(3)])
        // She is still the one picked there, and nobody else is logged for in her name.
        let device = try XCTUnwrap(pad)
        try await device.use {
            XCTAssertEqual(Prefs.selectedBabyID, olivia)
            XCTAssertEqual(device.logbook.currentBaby(in: device.context), device.baby)
            XCTAssertNil(FeedAlarmSlot(babyID: olivia.uuidString).dismissedAt)
            XCTAssertThrowsError(try device.logbook.babyForTap(on: olivia.uuidString, in: device.context))
            let siris = try BabyChoice.pick(nil, from: [XCTUnwrap(device.baby.id)], selected: Prefs.selectedBabyID, logOpened: true)
            let name = try await device.logbook.perform(babyID: siris) { _, baby in baby.displayName }
            XCTAssertEqual(name, "Mina")
        }
        for device in [phone!, pad!] {
            device.pass(hours(5))
            XCTAssertEqual(device.rang, [hours(3)])
        }
    }

    func testASnoozedAlarmGoesToo() async throws {
        pad.pass(hours(2))
        pad.snooze(hours(2))
        XCTAssertEqual(pad.snoozed.count, 1)
        try await removeOnThePhone(hours(2.05))
        try await padHears(hours(2.1))
        XCTAssertEqual(pad.snoozed.count, 0)
        pad.pass(hours(2.9))
        XCTAssertEqual(pad.rangAfterSnooze, [])
    }

    /// Without her last feed, the one before is the last for a moment.
    func testNothingRingsWhileHerLogGoesInPieces() async throws {
        try await removeOnThePhone(hours(1.5))
        try await padHears(hours(1.5), inPieces: true)
        XCTAssertEqual(Array(pad.alarms.values), [hours(3)])
        pad.pass(hours(2.9))
        XCTAssertEqual(pad.rang, [])
    }

    /// A bottle logged on the iPad, offline then, for a child who is gone.
    func testWhatThePadStillSendsForHerIsNobodyElses() async throws {
        try await removeOnThePhone(hours(1))
        let late = NSEntityDescription.insertNewObject(forEntityName: "LogEntry", into: phone.context) as! LogEntry
        (late.id, late.kind, late.startedAt, late.createdAt, late.deviceID, late.loggedBy) = (UUID(), .bottle, hours(1.2), hours(1.2), "sams-pad", "Sam")
        try phone.context.save()
        try await phone.refresh(hours(1.3))
        XCTAssertEqual(try phone.context.fetch(Baby.request()).count, 1)
        XCTAssertEqual(phone.logbook.lastFeed(for: phone.baby, in: phone.context)?.startedAt, evening)
        XCTAssertEqual(Array(phone.alarms.values), [hours(3)])
    }
}
