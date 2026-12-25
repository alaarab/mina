import CoreData
import XCTest
@testable import Mina

/// `-update-from-1.1.1` stands in for a phone nobody can start here any more, so what
/// it puts on it has to be what 1.1.1 wrote, and its day the one the UI test reads.
@MainActor
final class Phone111Tests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)
    private var now: Date!

    override func setUp() async throws {
        calendar.timeZone = Calendar.current.timeZone
        now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 14, minute: 30)))
    }

    private func written(_ rows: String) throws -> [[String: Any]] {
        try rows.split(separator: "\n").map { try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]) }
    }

    /// Part by part. `UpdateOnDiskTests` compares what Core Data goes by, on a simulator.
    func testItsModelIsStillTheOneOfThisVersion() async throws {
        func parts(_ model: NSManagedObjectModel) -> [String] {
            model.entities.flatMap { entity in
                entity.properties.map { property in
                    var part = "\(entity.name ?? "").\(property.name), optional: \(property.isOptional)"
                    if let column = property as? NSAttributeDescription { part += ", type \(column.attributeType.rawValue), external: \(column.allowsExternalBinaryDataStorage)" }
                    if let link = property as? NSRelationshipDescription { part += ", to \(link.destinationEntity?.name ?? "").\(link.inverseRelationship?.name ?? ""), \(link.minCount) to \(link.maxCount), \(link.deleteRule.rawValue)" }
                    return part
                }
            }.sorted()
        }
        XCTAssertEqual(parts(MinaModel.model), parts(Phone111.model))
        XCTAssertEqual(parts(Phone111.model).count, 27)
    }

    func testItsEntriesHaveTheColumns111Filled() async throws {
        let theirs = try written(UpdateFrom111Tests.rows111)
        for row in Phone111(now: now).entries(photo: (Data([1]), Data([2]))) {
            let kind = try XCTUnwrap(row["kindRaw"] as? String)
            let columns = theirs.filter { $0["kindRaw"] as? String == kind }.map { Set($0.filter { ($0.value as? Double) != 0 }.keys) }
            XCTAssertTrue(columns.contains { $0.isSuperset(of: row.keys) }, "\(kind) never had \(row.keys.sorted())")
            // Two times and two numbers of its own, and a label only in its words.
            let start = try XCTUnwrap(row["startedAt"] as? Date)
            XCTAssertEqual((row["createdAt"] as? Date)?.timeIntervalSince(start), 30)
            if let label = row["label"] as? String { XCTAssertTrue(theirs.contains { $0["label"] as? String == label }, label) }
        }
    }

    /// The keys, and what kind of thing is under each.
    func testItsSettingsAreUnder111sKeys() async throws {
        func tags(_ settings: [String: Any]) throws -> [String: String] {
            try settings.reduce(into: [:]) { tags, setting in
                let file = String(decoding: try PropertyListSerialization.data(fromPropertyList: ["a": setting.value], format: .xml, options: 0), as: UTF8.self)
                let tag = try XCTUnwrap(file.components(separatedBy: "</key>").last?.split(separator: "<").first { !$0.allSatisfy(\.isWhitespace) }?.split(separator: ">").first)
                tags[setting.key.hasPrefix("merge.declined.") ? "merge.declined" : setting.key] = ["true/", "false/"].contains(tag) ? "switch" : String(tag)
            }
        }
        let theirs = try tags(XCTUnwrap(PropertyListSerialization.propertyList(from: Data(UpdateFrom111Tests.settings111.utf8), format: nil) as? [String: Any]))
        for (key, tag) in try tags(Phone111(now: now).settings()) { XCTAssertEqual(tag, theirs[key], key) }
        XCTAssertEqual(Set(Phone111.goals.keys), Set(Goal.Kind.allCases.map(\.rawValue)), "all six")

        XCTAssertEqual(Phone111().settings(current: "1.2.0")[Changelog.seenKey] as? String, "1.1.1")
        XCTAssertNotEqual(Phone111().settings(current: "1.1.1")[Changelog.seenKey] as? String, "1.1.1", "until the project has a new number, or nothing would be an update")
        for (block, theirs) in zip(try written("\(Phone111().shifts)".replacingOccurrences(of: "},{", with: "}\n{").trimmingCharacters(in: ["[", "]"])),
                                   try written(UpdateFrom111Tests.shifts111.replacingOccurrences(of: "},{", with: "}\n{").trimmingCharacters(in: ["[", "]"]))) {
            XCTAssertEqual(block.keys.sorted(), theirs.keys.sorted())
        }
    }

    /// `UpdateFrom111UITests` reads these off the screen.
    func testItsDayIsTheOneTheUITestReads() async throws {
        for (hour, minute) in [(14, 0), (14, 59)] {
            let now = try XCTUnwrap(calendar.date(bySettingHour: hour, minute: minute, second: 20, of: self.now)), phone = Phone111(now: now)
            let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
            let baby = try logbook.createBaby(name: "Ada", birthDate: now.addingTimeInterval(-70 * 86_400), in: context)
            for row in phone.entries() {
                let entry = LogEntry(context: context)
                entry.baby = baby
                (entry.id, entry.kindRaw, entry.startedAt, entry.endedAt, entry.createdAt) = (row["id"] as? UUID, row["kindRaw"] as? String, row["startedAt"] as? Date, row["endedAt"] as? Date, row["createdAt"] as? Date)
                (entry.sideRaw, entry.diaperRaw, entry.label, entry.note) = (row["sideRaw"] as? String, row["diaperRaw"] as? String, row["label"] as? String, row["note"] as? String)
                (entry.loggedBy, entry.deviceID, entry.amountML) = (row["loggedBy"] as? String, row["deviceID"] as? String, row["amountML"] as? Double ?? 0)
                entry.weightGrams = row["weightGrams"] as? Double ?? 0
            }
            try context.save()
            let log = Array(logbook.entries(for: baby, from: .distantPast, in: context).reversed())
            let day = DaySummary(entries: log, day: now, now: now, calendar: calendar)
            XCTAssertEqual([day.feeds, day.nursingCount, day.diapers, day.wet, day.dirty, day.sleeps], [5, 2, 4, 4, 1, 2], "at \(hour):\(minute)")
            XCTAssertEqual(VolumeUnit.ounces.format(ml: day.bottleML), "11.5 oz")
            XCTAssertEqual((day.sleepSeconds / 60).rounded(.down), 125)
            let feed = try XCTUnwrap(log.last { $0.kind.isFeed }?.startedAt)
            XCTAssertEqual(now.timeIntervalSince(feed), 3620, accuracy: 1)

            let questions = DuplicateQuestion.open(in: log, answered: "", isViewOnly: false, deviceID: phone.phone, now: now, calendar: calendar)
            XCTAssertEqual(questions.count, 2, "one for this visit and one for the next")
            XCTAssertFalse(questions.contains(where: \.isUrgent), "or it would come up at the first open")
            let first = DuplicateQuestion.due(among: questions).first, diapers = questions.first { $0.pair.first.kind == .diaper }
            XCTAssertEqual(first, diapers.map { .loggedTwice($0.id) })
            XCTAssertNil(LongSleep.find(in: log, birthDate: baby.birthDate, from: TodayLog.firstDay(now: now, calendar: calendar), answered: "", now: now).first)
        }
    }
}
