import CoreData
import XCTest
@testable import Mina

/// She may have had a medicine twice, and Mina is the first to know: whom to
/// call has to be there, in the Guide's words, and never over vitamin D.
final class DoubleDoseTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    /// Six in the evening, so that the day has room before and after.
    private let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mia", birthDate: evening.addingTimeInterval(-120 * 86_400), in: context)
    }
    override func tearDown() { (logbook, baby) = (nil, nil) }

    private func at(_ minutes: Double) -> Date { evening.addingTimeInterval(minutes * 60) }

    @discardableResult
    private func log(_ label: String, kind: EntryKind = .medicine, minutes: Double = 0, by phone: String = "Dad") throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: at(minutes))
        (draft.label, draft.loggedBy) = (label, phone)
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = phone
        entry.createdAt = entry.startedAt
        try context.save()
        return entry
    }

    // MARK: What is plainly a vitamin

    func testOnlyAVitaminByNameIsLeftAlone() {
        for label in ["Vitamin D", "vitamin d · 400 IU", "Vit. D3 1 drop", "Vitamin D3 400IU", "baby vitamin D drops · 10 µg", "Vitamin K", "D3 · 0.5 ml", "vitamins"] {
            XCTAssertTrue(Medicines.isPlainlyAVitamin(label), label)
        }
        // Some multivitamins have iron in them, and the name doesn't say. The rest is not for Mina to know.
        for label in ["Tylenol", "ibuprofen · 2.5 ml", "Multivitamin", "Vitamin D with iron", "Vitamin D 400 IU and Tylenol", "Gripe water", "Amoxicillin", "drops", "D", "400 IU", ""] {
            XCTAssertFalse(Medicines.isPlainlyAVitamin(label), label)
        }
    }

    // MARK: Whom to call

    /// The lines are the Guide's own, turned into another country's by the Guide.
    func testTheWordsAreTheGuidesInEveryRegion() throws {
        for region in HelpRegion.allCases {
            let help = Emergencies.twice(in: region), guide = try XCTUnwrap(Emergencies.topics(ageDays: 400, in: region).first { $0.id == "poison" })
            XCTAssertEqual(help.title, "If she had it twice")
            XCTAssertEqual(help.groups.map(\.step), [.call911, .poisonControl], "\(region)")
            for group in help.groups {
                let whole = try XCTUnwrap(guide.groups.first { $0.step == group.step })
                XCTAssertEqual(group.title, whole.title)
                XCTAssertFalse(group.lines.isEmpty)
                for line in group.lines { XCTAssertTrue(whole.lines.contains(line), line.text) }
            }
            XCTAssertTrue(help.lines.contains { $0.text.hasPrefix("You think she had too much of any medicine") })
            XCTAssertTrue(help.lines.contains { $0.text.hasPrefix("You're not sure") }, "nobody can say whether twice is too much")
            XCTAssertTrue(help.callsPoisonControl, "or its number isn't offered")
            for number in ["911", "1-800-222-1222"] where region == .elsewhere { XCTAssertFalse(help.aloud.joined().contains(number)) }
        }
        XCTAssertEqual(Emergencies.twice(in: .elsewhere).groups.last?.title, "Call your local poison center, or emergency services, now if")
    }

    /// Nothing about how much, how often, or whether she may have it again.
    func testNothingSaysHowMuchOrHowOften() {
        let shown = Emergencies.twice(in: .unitedStates).aloud
        XCTAssertEqual(shown.count, 6)
        for text in shown {
            for word in ["wait", "every", "again", "next", "safe", " allowed", "at least", "maximum", "dose", "until"] { XCTAssertFalse(text.localizedCaseInsensitiveContains(word), "“\(word)” in: \(text)") }
        }
    }

    // MARK: "Did you both log this?"

    private func question(_ first: String, _ second: String, kind: EntryKind = .medicine) throws -> DuplicateQuestion {
        let pair = LikelyDuplicate(first: try log(first, kind: kind), second: try log(second, kind: kind, minutes: 3, by: Prefs.deviceID))
        return try XCTUnwrap(DuplicateQuestion(pair))
    }

    func testTheQuestionSaysWhomToCallForAMedicine() throws {
        for (one, other) in [("Tylenol · 2.5 ml", "acetaminophen"), ("Amoxicillin", "amoxicillin"), ("Vitamin D 400 IU", "Vitamin D and Tylenol")] {
            XCTAssertEqual(try question(one, other).help(in: .unitedStates)?.lines, Emergencies.twice(in: .unitedStates).lines, one)
        }
        XCTAssertNil(try question("Vitamin D", "vitamin d · 400 IU").help(in: .unitedStates))
        XCTAssertNil(try question("", "", kind: .bath).help(in: .unitedStates))
    }
}
