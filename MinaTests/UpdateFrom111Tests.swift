import CoreData
import XCTest
@testable import Mina

/// The day a family on 1.1.1 gets the update, perhaps on one phone first.
///
/// The fixtures are 1.1.1's own output: its sources (4fbace4) logged one of
/// everything and saved every setting, and this is what they stored. Only line
/// breaks and the export time were changed. Don't bring them up to date.
final class UpdateFrom111Tests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var settings: [String: Any] = [:]
    private var replaced: [String: Any?] = [:]
    /// Half past five, with a nap and a nursing timer going.
    private let now = Date(timeIntervalSince1970: 1_780_075_800)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        baby.birthDate = Date(timeIntervalSince1970: 1_776_556_800)   // midnight, as 1.1.1 saved it
        Prefs.defaults.removeObject(forKey: Goals.customKey)   // 1.1.1 had none
        settings = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(Self.settings111.utf8), format: nil) as? [String: Any])
        for (key, value) in settings {
            replaced[key] = .some(Prefs.defaults.object(forKey: key))
            Prefs.defaults.set(value, forKey: key)
        }
    }

    override func tearDown() {
        for (key, value) in replaced { Prefs.defaults.set(value, forKey: key) }
    }

    // MARK: The log

    /// Every column of an entry, under the names 1.1.1 gave them.
    private struct Row: Decodable {
        let id: UUID
        let kindRaw: String
        let startedAt: Date
        let endedAt, createdAt: Date?
        let amountML, weightGrams, lengthCM, headCM, temperatureC: Double
        let sideRaw, diaperRaw, label, note, loggedBy, deviceID: String?
        let photo, photoThumb: Data?
    }

    private func rows() throws -> [Row] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try Self.rows111.split(separator: "\n").map { try decoder.decode(Row.self, from: Data($0.utf8)) }
    }

    /// The store as 1.1.1 left it, or as its entries arrive from iCloud.
    @discardableResult
    private func openLog() throws -> [LogEntry] {
        for row in try rows() {
            let entry = LogEntry(context: context)
            entry.baby = baby
            (entry.id, entry.kindRaw, entry.sideRaw, entry.diaperRaw) = (row.id, row.kindRaw, row.sideRaw, row.diaperRaw)
            (entry.startedAt, entry.endedAt, entry.createdAt) = (row.startedAt, row.endedAt, row.createdAt)
            (entry.amountML, entry.weightGrams, entry.temperatureC) = (row.amountML, row.weightGrams, row.temperatureC)
            (entry.lengthCM, entry.headCM) = (row.lengthCM, row.headCM)
            (entry.label, entry.note, entry.loggedBy, entry.deviceID) = (row.label, row.note, row.loggedBy, row.deviceID)
            (entry.photo, entry.photoThumb) = (row.photo, row.photoThumb)
        }
        try context.save()
        return log
    }

    private var log: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context).reversed() }

    /// 1.1.1 said the same of each, but for two: nursing told to Siri counted up
    /// from then on ("Nursing · left · 13h 30m"), and 37.4 °C was "99.32 °F".
    func testEveryEntryReadsAsItDid() throws {
        Prefs.defaults.set(BodyUnit.imperial.rawValue, forKey: Prefs.bodyUnitKey)
        XCTAssertEqual(try openLog().map { "\($0.kindRaw ?? "")|\($0.title(unit: .ounces, now: now))" }, [
            "bottle|Bottle · 4 oz",
            "nursing|Nursed · both · 15m",
            "nursing|Nursed · right · 12m",
            "nursing|Nursed · left",
            "nursing|Nursed · both · 15m",
            "diaper|Wet diaper",
            "diaper|Dirty diaper",
            "diaper|Wet & dirty diaper",
            "sleep|Sleep · 1h 30m",
            "sleep|Sleep · 30m",
            "note|First smile",
            "pumping|Pumped · 4 oz · both",
            "stash|Used from stash · 2 oz",
            "tummyTime|Tummy time · 6m",
            "solid|Oats",
            "solid|Pear",
            "growth|9 lb 8 oz · 21.5 in · head 14.75 in",
            "medicine|Vitamin D · 400 IU",
            "bath|Bath",
            "temperature|Temperature · 99.3 °F",
            "milestone|★ First smile",
            "vaccine|2-month vaccines",
            "checkup|1-month checkup",
            "nursing|Nursing · both · 1h 30m",
            "sleep|Sleeping · 30m",
        ])
        XCTAssertEqual(log.filter(\.hasPhoto).count, 1)
        XCTAssertEqual(log.first { $0.hasPhoto }?.photo, Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]))
        XCTAssertEqual(SolidMetadata.decode(log.first { $0.kind == .solid }?.label).allergens, ["Milk", "Wheat"])
    }

    func testTheDayAddsUpAsItDid() throws {
        try openLog()
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let day = DaySummary(entries: log, day: now, now: now, calendar: utc)
        XCTAssertEqual([day.feeds, day.nursingCount, day.foods, day.diapers, day.wet, day.dirty, day.sleeps, day.notes], [6, 5, 2, 3, 2, 2, 3, 1])
        XCTAssertEqual([day.bottleML, day.pumpedML, day.sleepSeconds], [118.294, 120, 9000])
        XCTAssertEqual(day.nursingSeconds, 56_520 - 48_600, "without the hours since Siri was told")
        XCTAssertEqual(logbook.stashBalance(for: baby, in: context), 60)
    }

    func testTimersGoingDuringTheUpdateGoOn() throws {
        try openLog()
        let policy = CareTimerPolicy(defaults: Prefs.defaults, deviceID: Prefs.deviceID)
        XCTAssertEqual(policy.running(for: baby, in: context, now: now).count, 2, "both stay on the Lock Screen")
        let nursing = try XCTUnwrap(logbook.currentNursing(for: baby, at: now, in: context))
        XCTAssertEqual(ControlState.currentSide(of: nursing), .left)
        try logbook.endNursing(nursing, at: now, in: context)
        XCTAssertEqual(nursing.label, "right 6m · left 1h 24m")
        XCTAssertEqual(try logbook.endSleep(for: baby, at: now, in: context)?.duration(), 1800)
        XCTAssertEqual(log.filter { $0.kind == .sleep && $0.endedAt == nil }.count, 0)
    }

    /// Kept only as text: another title in the Guide would untick it.
    func testWhatWasTickedOffStaysTickedOff() throws {
        try openLog()
        let done = CareSchedule.items.filter { item in logbook.labelled(item.title, kind: item.kind, for: baby, in: context) != nil }
        XCTAssertEqual(Set(done.map(\.title)), ["2-month vaccines", "1-month checkup"])
        XCTAssertNotNil(logbook.milestone(labelled: "First smile", for: baby, in: context))
    }

    func testItsBackupComesBackWhole() throws {
        let file = Data(Self.backup111.utf8)
        XCTAssertEqual(try Backup.importData(file, into: baby, in: context), 25)
        var open = 0
        for row in try rows() {
            let entry = try XCTUnwrap(log.first { $0.id == row.id }, row.kindRaw)
            XCTAssertEqual([entry.kindRaw, entry.sideRaw, entry.diaperRaw, entry.note, entry.loggedBy], [row.kindRaw, row.sideRaw, row.diaperRaw, row.note, row.loggedBy])
            XCTAssertEqual([entry.amountML, entry.weightGrams, entry.lengthCM, entry.headCM, entry.temperatureC], [row.amountML, row.weightGrams, row.lengthCM, row.headCM, row.temperatureC])
            XCTAssertEqual(entry.startedAt, row.startedAt)
            XCTAssertEqual(entry.photo, row.photo)
            if entry.kind.isTimed, row.endedAt == nil { open += 1; continue }
            XCTAssertEqual(entry.endedAt, row.endedAt)
            XCTAssertEqual(entry.label, row.label)
        }
        XCTAssertEqual(open, 3)
        XCTAssertFalse(log.contains { $0.kind.isTimed && $0.endedAt == nil }, "none of them starts again")
        XCTAssertEqual(try Backup.importData(file, into: baby, in: context), 0)
    }

    func testItsBackupAddsNothingToTheLogItIsFrom() throws {
        try openLog()
        XCTAssertEqual(try Backup.importData(Data(Self.backup111.utf8), into: baby, in: context), 0)
        XCTAssertEqual(log.count, 25)
    }

    func testItsShiftsRingTheSamePhones() throws {
        baby.shiftsJSON = Self.shifts111
        try Shifts.repairOwners(for: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.name), ["Ala", "Kiley"])
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.deviceID), ["ALA-PHONE", "KILEY-PHONE"])
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.startMinute), [1260, 120])
        XCTAssertEqual(baby.shiftsJSON, Self.shifts111, "nothing to write back")
    }

    // MARK: The settings

    func testEverySettingIsKept() throws {
        XCTAssertEqual(Prefs.unit, .milliliters)
        XCTAssertEqual(Prefs.bodyUnit, .metric)
        XCTAssertEqual(Prefs.yourName, "Kiley")
        XCTAssertFalse(YourName.shouldAsk())
        XCTAssertEqual(Prefs.deviceID, "KILEY-PHONE")
        XCTAssertEqual(Prefs.lastBottleML, 120)
        XCTAssertEqual(Prefs.suggestedNursingSide, .left)
        XCTAssertEqual(Prefs.selectedBabyID?.uuidString, "11111111-2222-4333-8444-555555555555")
        XCTAssertFalse(Prefs.partnerAlerts)
        XCTAssertFalse(WeeklyDigest.isOn)
        XCTAssertTrue(Reminders.feedRemindersOn)
        XCTAssertTrue(CareSchedule.remindersOn)
        XCTAssertEqual(logbook.goals(setFor: baby, in: context), [.feeds: 9, .sleep: 15.5])
        XCTAssertEqual(Quiet.until, Date(timeIntervalSince1970: 1_780_084_800))
        XCTAssertTrue(Quiet.hoursOn)
        XCTAssertEqual([Quiet.hoursStart, Quiet.hoursEnd], [1290, 390])
        XCTAssertTrue(FeedAlarm.isOn)
        XCTAssertEqual(FeedAlarm.gapMinutes, 150)
        XCTAssertEqual(Prefs.defaults.object(forKey: NightMode.key) as? Bool, false)
        XCTAssertEqual(PartnerAlerts.alertsPostedRecently(now: now), 1)
        XCTAssertEqual(Prefs.defaults.string(forKey: Changelog.seenKey), "1.1.1")
        let camera = try JSONDecoder().decode(NanitBaby.self, from: XCTUnwrap(Prefs.defaults.data(forKey: "nanit.baby")))
        XCTAssertEqual([camera.uid, camera.name, camera.cameraUID], ["abc123", "Mina", "cam9"])
    }

    @MainActor
    func testTheCameraStaysLinked() {
        let camera = NanitSync()
        XCTAssertEqual(camera.baby?.uid, "abc123")
        XCTAssertEqual(camera.lastSync, Date(timeIntervalSince1970: 1_780_074_000))
        XCTAssertEqual(camera.seenTypes, ["SLEEP"])
    }

    @MainActor
    func testAnswersAreStillReadAloud() {
        XCTAssertEqual(Prefs.defaults.object(forKey: Speaker.key) as? Bool, true)
    }
}

// MARK: - What 1.1.1 stored

extension UpdateFrom111Tests {
    static let shifts111 = #"[{"id":"00B2CAE2-5F83-4A6E-9BD8-19CBC5899BA7","endMinute":120,"deviceID":"ALA-PHONE","name":"Ala","startMinute":1260},{"id":"86E8C92A-0659-48DA-A84A-C622B826F273","endMinute":420,"deviceID":"KILEY-PHONE","name":"Kiley","startMinute":120}]"#

    /// One entry to a line, every column. Kiley's phone logged them all.
    static let rows111 = #"""
    {"amountML":118.294,"createdAt":1780016430,"deviceID":"KILEY-PHONE","headCM":0,"id":"E8F0D9B2-735E-41B4-89F1-CC4324B7EF93","kindRaw":"bottle","lengthCM":0,"loggedBy":"Kiley","note":"a bit fussy","startedAt":1780016400,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780020030,"deviceID":"KILEY-PHONE","endedAt":1780020900,"headCM":0,"id":"2005A45D-A1C6-44E8-807D-5568AAB38492","kindRaw":"nursing","label":"left 9m · right 6m","lengthCM":0,"loggedBy":"Kiley","sideRaw":"both","startedAt":1780020000,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780023630,"deviceID":"KILEY-PHONE","endedAt":1780024320,"headCM":0,"id":"3EED7BC6-9595-4693-80E0-CF50DB436F78","kindRaw":"nursing","label":"right 12m","lengthCM":0,"loggedBy":"Kiley","sideRaw":"right","startedAt":1780023600,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780027230,"deviceID":"KILEY-PHONE","headCM":0,"id":"A7D08968-AD37-4E70-BEA2-43938A3E3DC6","kindRaw":"nursing","lengthCM":0,"loggedBy":"Kiley","sideRaw":"left","startedAt":1780027200,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780030830,"deviceID":"KILEY-PHONE","endedAt":1780031700,"headCM":0,"id":"501E1E4E-7185-42A0-B151-65D84F71F926","kindRaw":"nursing","lengthCM":0,"loggedBy":"Kiley","sideRaw":"both","startedAt":1780030800,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780032630,"deviceID":"KILEY-PHONE","diaperRaw":"wet","headCM":0,"id":"21CE6C18-B789-4D72-8C69-23E6212140E4","kindRaw":"diaper","lengthCM":0,"loggedBy":"Kiley","startedAt":1780032600,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780034430,"deviceID":"KILEY-PHONE","diaperRaw":"dirty","headCM":0,"id":"EA26F070-7EB0-4842-ACBC-290057156119","kindRaw":"diaper","lengthCM":0,"loggedBy":"Kiley","startedAt":1780034400,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780036230,"deviceID":"KILEY-PHONE","diaperRaw":"both","headCM":0,"id":"E8306F2E-3933-4B05-AE26-3BD36597B396","kindRaw":"diaper","lengthCM":0,"loggedBy":"Kiley","startedAt":1780036200,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780038030,"deviceID":"KILEY-PHONE","endedAt":1780043400,"headCM":0,"id":"E851A764-4109-43B5-BCD9-AD3058E6BAA1","kindRaw":"sleep","lengthCM":0,"loggedBy":"Kiley","startedAt":1780038000,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780045230,"deviceID":"KILEY-PHONE","endedAt":1780047000,"headCM":0,"id":"829AA433-9427-4B42-8AAB-F4F9373D9B4D","kindRaw":"sleep","label":"nanit:88213","lengthCM":0,"loggedBy":"Nanit","startedAt":1780045200,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780048830,"deviceID":"KILEY-PHONE","headCM":0,"id":"7DAAAEC0-1B47-413F-85F9-32EB00F59719","kindRaw":"note","lengthCM":0,"loggedBy":"Kiley","note":"First smile","photo":"/9j/4AECAw==","photoThumb":"/9gJ","startedAt":1780048800,"temperatureC":0,"weightGrams":0}
    {"amountML":120,"createdAt":1780050630,"deviceID":"KILEY-PHONE","headCM":0,"id":"81C9C776-BE8A-4A47-A4BC-F732ABA450B8","kindRaw":"pumping","lengthCM":0,"loggedBy":"Kiley","sideRaw":"both","startedAt":1780050600,"temperatureC":0,"weightGrams":0}
    {"amountML":-60,"createdAt":1780052430,"deviceID":"KILEY-PHONE","headCM":0,"id":"FBE6AEC3-3AAA-42C1-9E83-7CEB27C3F128","kindRaw":"stash","lengthCM":0,"loggedBy":"Kiley","startedAt":1780052400,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780054230,"deviceID":"KILEY-PHONE","endedAt":1780054560,"headCM":0,"id":"150D002F-CB5F-45D7-BB8C-FD5D986FF08D","kindRaw":"tummyTime","lengthCM":0,"loggedBy":"Kiley","startedAt":1780054200,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780056030,"deviceID":"KILEY-PHONE","headCM":0,"id":"1DDD813E-F21C-4384-86E4-FB17637EBE32","kindRaw":"solid","label":"Oats\u001fMilk,Wheat","lengthCM":0,"loggedBy":"Kiley","startedAt":1780056000,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780057830,"deviceID":"KILEY-PHONE","headCM":0,"id":"E1767459-B943-44ED-946E-15AFB78FA8E0","kindRaw":"solid","label":"Pear\u001f","lengthCM":0,"loggedBy":"Kiley","startedAt":1780057800,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780059630,"deviceID":"KILEY-PHONE","headCM":37.5,"id":"873CC45C-ACAE-4F9F-9822-669A59A3B82D","kindRaw":"growth","lengthCM":54.61,"loggedBy":"Kiley","startedAt":1780059600,"temperatureC":0,"weightGrams":4309.12}
    {"amountML":0,"createdAt":1780061430,"deviceID":"KILEY-PHONE","headCM":0,"id":"632218DB-C629-411C-8D54-521CA9EAFCFA","kindRaw":"medicine","label":"Vitamin D · 400 IU","lengthCM":0,"loggedBy":"Kiley","startedAt":1780061400,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780063230,"deviceID":"KILEY-PHONE","headCM":0,"id":"7BEB2D3D-8FD9-4637-BF63-6BBC1C85B8AC","kindRaw":"bath","lengthCM":0,"loggedBy":"Kiley","startedAt":1780063200,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780065030,"deviceID":"KILEY-PHONE","headCM":0,"id":"A2C7D0E2-017D-42A3-B647-1518FC4CCA03","kindRaw":"temperature","lengthCM":0,"loggedBy":"Kiley","startedAt":1780065000,"temperatureC":37.4,"weightGrams":0}
    {"amountML":0,"createdAt":1780065930,"deviceID":"KILEY-PHONE","headCM":0,"id":"397E1AA8-E772-4295-B35F-760289FCD45F","kindRaw":"milestone","label":"First smile","lengthCM":0,"loggedBy":"Kiley","startedAt":1780065900,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780066830,"deviceID":"KILEY-PHONE","headCM":0,"id":"8AF4CC8D-3EB3-4DCD-8DA2-7C74D3680AC9","kindRaw":"vaccine","label":"2-month vaccines","lengthCM":0,"loggedBy":"Kiley","startedAt":1780066800,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780068630,"deviceID":"KILEY-PHONE","headCM":0,"id":"87DEC10C-EAEF-49E3-BAAF-E9507CF23199","kindRaw":"checkup","label":"1-month checkup","lengthCM":0,"loggedBy":"Kiley","startedAt":1780068600,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780070430,"deviceID":"KILEY-PHONE","headCM":0,"id":"FEB4EE4E-92DC-4F86-93CA-F9712746FB0B","kindRaw":"nursing","label":"right:1780070400|left:1780070760","lengthCM":0,"loggedBy":"Kiley","sideRaw":"both","startedAt":1780070400,"temperatureC":0,"weightGrams":0}
    {"amountML":0,"createdAt":1780074030,"deviceID":"KILEY-PHONE","headCM":0,"id":"AAD807CE-76D8-43D0-9B32-5D9AABCCF3DB","kindRaw":"sleep","lengthCM":0,"loggedBy":"Kiley","startedAt":1780074000,"temperatureC":0,"weightGrams":0}
    """#

    static let backup111 = #"""
    {"app": "Mina", "babyName": "Mina", "birthDate": "2026-04-19T00:00:00Z", "exportedAt": "2026-05-29T17:30:00Z", "photoBytes": 7, "photoCount": 1, "version": 2,
    "entries": [
    {"amountML": 0, "headCM": 0, "id": "AAD807CE-76D8-43D0-9B32-5D9AABCCF3DB", "kind": "sleep", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T17:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "FEB4EE4E-92DC-4F86-93CA-F9712746FB0B", "kind": "nursing", "label": "right:1780070400|left:1780070760", "lengthCM": 0, "loggedBy": "Kiley", "side": "both", "startedAt": "2026-05-29T16:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "87DEC10C-EAEF-49E3-BAAF-E9507CF23199", "kind": "checkup", "label": "1-month checkup", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T15:30:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "8AF4CC8D-3EB3-4DCD-8DA2-7C74D3680AC9", "kind": "vaccine", "label": "2-month vaccines", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T15:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "397E1AA8-E772-4295-B35F-760289FCD45F", "kind": "milestone", "label": "First smile", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T14:45:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "A2C7D0E2-017D-42A3-B647-1518FC4CCA03", "kind": "temperature", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T14:30:00Z", "temperatureC": 37.4, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "7BEB2D3D-8FD9-4637-BF63-6BBC1C85B8AC", "kind": "bath", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T14:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "632218DB-C629-411C-8D54-521CA9EAFCFA", "kind": "medicine", "label": "Vitamin D · 400 IU", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T13:30:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 37.5, "id": "873CC45C-ACAE-4F9F-9822-669A59A3B82D", "kind": "growth", "lengthCM": 54.61, "loggedBy": "Kiley", "startedAt": "2026-05-29T13:00:00Z", "temperatureC": 0, "weightGrams": 4309.12},
    {"amountML": 0, "headCM": 0, "id": "E1767459-B943-44ED-946E-15AFB78FA8E0", "kind": "solid", "label": "Pear\u001f", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T12:30:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "1DDD813E-F21C-4384-86E4-FB17637EBE32", "kind": "solid", "label": "Oats\u001fMilk,Wheat", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T12:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "endedAt": "2026-05-29T11:36:00Z", "headCM": 0, "id": "150D002F-CB5F-45D7-BB8C-FD5D986FF08D", "kind": "tummyTime", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T11:30:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": -60, "headCM": 0, "id": "FBE6AEC3-3AAA-42C1-9E83-7CEB27C3F128", "kind": "stash", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T11:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 120, "headCM": 0, "id": "81C9C776-BE8A-4A47-A4BC-F732ABA450B8", "kind": "pumping", "lengthCM": 0, "loggedBy": "Kiley", "side": "both", "startedAt": "2026-05-29T10:30:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "7DAAAEC0-1B47-413F-85F9-32EB00F59719", "kind": "note", "lengthCM": 0, "loggedBy": "Kiley", "note": "First smile", "photo": "\/9j\/4AECAw==", "photoThumb": "\/9gJ", "startedAt": "2026-05-29T10:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "endedAt": "2026-05-29T09:30:00Z", "headCM": 0, "id": "829AA433-9427-4B42-8AAB-F4F9373D9B4D", "kind": "sleep", "label": "nanit:88213", "lengthCM": 0, "loggedBy": "Nanit", "startedAt": "2026-05-29T09:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "endedAt": "2026-05-29T08:30:00Z", "headCM": 0, "id": "E851A764-4109-43B5-BCD9-AD3058E6BAA1", "kind": "sleep", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T07:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "diaper": "both", "headCM": 0, "id": "E8306F2E-3933-4B05-AE26-3BD36597B396", "kind": "diaper", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T06:30:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "diaper": "dirty", "headCM": 0, "id": "EA26F070-7EB0-4842-ACBC-290057156119", "kind": "diaper", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T06:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "diaper": "wet", "headCM": 0, "id": "21CE6C18-B789-4D72-8C69-23E6212140E4", "kind": "diaper", "lengthCM": 0, "loggedBy": "Kiley", "startedAt": "2026-05-29T05:30:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "endedAt": "2026-05-29T05:15:00Z", "headCM": 0, "id": "501E1E4E-7185-42A0-B151-65D84F71F926", "kind": "nursing", "lengthCM": 0, "loggedBy": "Kiley", "side": "both", "startedAt": "2026-05-29T05:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "headCM": 0, "id": "A7D08968-AD37-4E70-BEA2-43938A3E3DC6", "kind": "nursing", "lengthCM": 0, "loggedBy": "Kiley", "side": "left", "startedAt": "2026-05-29T04:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "endedAt": "2026-05-29T03:12:00Z", "headCM": 0, "id": "3EED7BC6-9595-4693-80E0-CF50DB436F78", "kind": "nursing", "label": "right 12m", "lengthCM": 0, "loggedBy": "Kiley", "side": "right", "startedAt": "2026-05-29T03:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 0, "endedAt": "2026-05-29T02:15:00Z", "headCM": 0, "id": "2005A45D-A1C6-44E8-807D-5568AAB38492", "kind": "nursing", "label": "left 9m · right 6m", "lengthCM": 0, "loggedBy": "Kiley", "side": "both", "startedAt": "2026-05-29T02:00:00Z", "temperatureC": 0, "weightGrams": 0},
    {"amountML": 118.294, "headCM": 0, "id": "E8F0D9B2-735E-41B4-89F1-CC4324B7EF93", "kind": "bottle", "lengthCM": 0, "loggedBy": "Kiley", "note": "a bit fussy", "startedAt": "2026-05-29T01:00:00Z", "temperatureC": 0, "weightGrams": 0}
    ]}
    """#

    static let settings111 = """
    <plist version="1.0"><dict>
    <key>askSpeaks</key><true/>
    <key>bodyUnit</key><string>metric</string>
    <key>careScheduleReminders</key><true/>
    <key>deviceID</key><string>KILEY-PHONE</string>
    <key>feedAlarmArmedForFeed</key><date>2026-05-29T16:00:00Z</date>
    <key>feedAlarmDismissedAt</key><date>2026-05-29T16:30:00Z</date>
    <key>feedAlarmGapMinutes</key><integer>150</integer>
    <key>feedAlarmID</key><string>99999999-2222-4333-8444-555555555555</string>
    <key>feedAlarmOn</key><true/>
    <key>feedReminders</key><true/>
    <key>goals.custom</key><data>eyJzbGVlcCI6MTUuNSwiZmVlZHMiOjl9</data>
    <key>lastBottleML</key><real>120</real>
    <key>lastNursingSide</key><string>right</string>
    <key>liveActivity.nursing.enabled</key><true/>
    <key>liveActivity.nursing.enabled.since</key><date>2026-05-29T00:00:00Z</date>
    <key>liveActivity.sleep.enabled</key><true/>
    <key>liveActivity.sleep.enabled.since</key><date>2026-05-29T00:00:00Z</date>
    <key>merge.declined.11111111-2222-4333-8444-555555555555</key><true/>
    <key>nanit.baby</key><data>eyJ1aWQiOiJhYmMxMjMiLCJjYW1lcmFfdWlkIjoiY2FtOSIsIm5hbWUiOiJNaW5hIn0=</data>
    <key>nanit.lastSync</key><date>2026-05-29T17:00:00Z</date>
    <key>nanit.linkedAt</key><date>2026-05-28T04:00:00Z</date>
    <key>nanit.processed</key><array><integer>88213</integer><integer>88219</integer></array>
    <key>nanit.seenTypes</key><array><string>SLEEP</string></array>
    <key>partner.cloudSubscription.v1</key><true/>
    <key>partnerAlerts</key><false/>
    <key>partnerAlerts.posted</key><array><date>2026-05-29T17:00:00Z</date></array>
    <key>quiet.hours.end</key><integer>390</integer>
    <key>quiet.hours.on</key><true/>
    <key>quiet.hours.start</key><integer>1290</integer>
    <key>quiet.until</key><date>2026-05-29T20:00:00Z</date>
    <key>selectedBaby</key><string>11111111-2222-4333-8444-555555555555</string>
    <key>threeAMDimMode</key><false/>
    <key>volumeUnit</key><string>milliliters</string>
    <key>weeklyDigestOn</key><false/>
    <key>whatsNew.seenVersion</key><string>1.1.1</string>
    <key>yourName</key><string>Kiley</string>
    </dict></plist>
    """
}
