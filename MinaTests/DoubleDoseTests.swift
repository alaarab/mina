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
    func testNothingSaysHowMuchOrHowOften() throws {
        let dose = try log("Tylenol · 2.5 ml")
        let shown = Emergencies.twice(in: .unitedStates).aloud + [30.0, 90, 400].compactMap { MedicineName.notice("Tylenol", at: at($0), for: baby, in: context, now: at($0))?.text }
        XCTAssertEqual(shown.count, 9)
        for text in shown {
            for word in ["wait", "every", "again", "next", "safe", " allowed", "at least", "maximum", "dose", "until"] { XCTAssertFalse(text.localizedCaseInsensitiveContains(word), "“\(word)” in: \(text)") }
        }
        XCTAssertNotNil(dose.startedAt)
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

    // MARK: One step earlier: the medicine sheet

    private func notice(_ name: String, at minutes: Double, now: Double? = nil) -> MedicineName.Notice? {
        MedicineName.notice(name, at: at(minutes), for: baby, in: context, now: at(now ?? minutes))
    }

    func testAnAccentedAliasWarnsAboutTheNearbyDose() throws {
        try log("Tylenol", minutes: -600)
        try log("Paracétamol", minutes: -375)
        let warning = try XCTUnwrap(notice("acetaminophen", at: -360))
        XCTAssertTrue(warning.mayBeTwice)
        XCTAssertTrue(warning.text.contains("Paracétamol, today at \(Format.time(at(-375)))"), warning.text)
    }

    func testADoseBesideAnotherOneSaysSo() throws {
        let theirs = try log("Tylenol · 2.5 ml")
        let logged = "Tylenol · 2.5 ml, today at \(Format.time(theirs.startedAt!)) by Dad"
        let soon = try XCTUnwrap(notice("acetaminophen", at: 20))
        XCTAssertEqual(soon.text, "Already logged: \(logged), 20 minutes before this one.")
        XCTAssertTrue(soon.mayBeTwice)
        XCTAssertFalse(soon.isVitamin)
        XCTAssertEqual(notice("Tylenol", at: 0.5)?.text, "Already logged: \(logged), at the same time as this one.")

        let later = try XCTUnwrap(notice("acetaminophen", at: 190))
        XCTAssertEqual(later.text, "Last logged 3 hours 10 minutes ago: \(logged).")
        XCTAssertFalse(later.mayBeTwice)
        XCTAssertFalse(later.isVitamin, "it stands out as much as before")
        XCTAssertNil(notice("Motrin", at: 20))
    }

    /// Typed in at eight, for five past six: what matters is what is beside that, not the last one.
    func testADoseTypedInLateIsComparedWithTheOneBesideIt() throws {
        let theirs = try log("Tylenol"), last = try log("Motrin", minutes: 100)
        try log("Tylenol", minutes: 115)
        XCTAssertEqual(notice("Tylenol", at: 5, now: 120)?.text, "Already logged: Tylenol, today at \(Format.time(theirs.startedAt!)) by Dad, 5 minutes before this one.")
        XCTAssertEqual(notice("Advil", at: 90, now: 120)?.text, "Already logged: Motrin, today at \(Format.time(last.startedAt!)) by Dad, 10 minutes after this one.")
    }

    func testABackfilledDoseFindsItsNeighborBeyondTheHundredSuggestions() throws {
        let original = try log("Tylenol", minutes: -100 * 1440)
        for day in 0..<100 {
            var draft = EntryDraft(kind: .medicine, startedAt: at(-Double(day) * 1440))
            draft.label = "Vitamin D"
            try logbook.add(draft, to: baby, in: context, save: false)
        }
        try context.save()
        let date = try XCTUnwrap(original.startedAt)
        let near = try XCTUnwrap(notice("acetaminophen", at: -100 * 1440 + 5, now: 0))
        XCTAssertTrue(near.mayBeTwice)
        XCTAssertEqual(near.text, "Already logged: Tylenol, \(Format.dayTitle(date, now: evening)) at \(Format.time(date)) by Dad, 5 minutes before this one.")
        let last = try XCTUnwrap(notice("acetaminophen", at: 0))
        XCTAssertFalse(last.mayBeTwice)
        XCTAssertTrue(last.text.contains("Last logged 100 days ago: Tylenol"), last.text)
    }

    @MainActor func testSavingBeforeTheNameChangeIsHandledShowsTheWarningFirst() async throws {
        try log("Tylenol", minutes: 15)
        let lookup = MedicineName.Lookup()
        lookup.update("acet", at: evening, for: baby, in: context, now: evening)
        let search = try XCTUnwrap(lookup.history)
        XCTAssertFalse(lookup.canSave("acetaminophen", at: evening, for: baby, in: context, showing: nil, now: evening))
        XCTAssertTrue(search.isCancelled)
        XCTAssertEqual(lookup.notice?.mayBeTwice, true)
        XCTAssertFalse(lookup.canSave("acetaminophen", at: evening, for: baby, in: context, showing: nil, now: evening))
        XCTAssertTrue(lookup.canSave("acetaminophen", at: evening, for: baby, in: context, showing: lookup.notice, now: evening))
    }

    @MainActor func testBackgroundLookupFindsAnOlderDoseBeyondTheSuggestions() async throws {
        try log("Panadol", minutes: -101 * 1440)
        for day in 1...100 {
            var draft = EntryDraft(kind: .medicine, startedAt: at(-Double(day) * 1440))
            draft.label = "Vitamin D"
            try logbook.add(draft, to: baby, in: context, save: false)
        }
        try context.save()
        let lookup = MedicineName.Lookup()
        let main = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        main.persistentStoreCoordinator = context.persistentStoreCoordinator
        main.retainsRegisteredObjects = true
        let child = try XCTUnwrap(main.fetch(Baby.request()).first)
        lookup.update("Tylenol", at: evening, for: child, in: main, now: evening)
        let search = try XCTUnwrap(lookup.history)
        defer { lookup.cancel() }
        let finished = expectation(description: "The older dose was looked up")
        Task { await search.value; finished.fulfill() }
        await fulfillment(of: [finished], timeout: 5)
        XCTAssertEqual(lookup.notice?.mayBeTwice, false)
        XCTAssertTrue(lookup.notice?.text.contains("Panadol") == true)
        XCTAssertFalse(main.registeredObjects.contains { $0 is LogEntry })
    }

    func testVitaminDIsShownWithoutAnAlarm() throws {
        try log("Vitamin D · 400 IU")
        let notice = try XCTUnwrap(notice("vitamin d", at: 20))
        XCTAssertTrue(notice.text.hasPrefix("Already logged: Vitamin D · 400 IU"))
        XCTAssertTrue(notice.isVitamin)
        XCTAssertFalse(notice.mayBeTwice)
        try log("Vitamin D and Tylenol", minutes: 10)
        XCTAssertEqual(self.notice("vitamin d", at: 12)?.mayBeTwice, true)
    }
}
