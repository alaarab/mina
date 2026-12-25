import CoreData
import XCTest
@testable import Mina

/// What Today says of the time this phone was off, and no more than that.
final class WhileYouWereOffTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let keys = [Prefs.nameKey, Prefs.unitKey, Prefs.manyPhonesKey]
    private var before: [String: Any] = [:]
    private var logged: ((Baby, NSManagedObjectContext) -> Void)?

    override func setUpWithError() throws {
        for key in keys { before[key] = Prefs.defaults.object(forKey: key) }
        (logged, Logbook.anyEntryLogged) = (Logbook.anyEntryLogged, nil)
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-90, 0), in: context)
    }

    override func tearDown() {
        for key in keys { Prefs.defaults.set(before[key], forKey: key) }
        Logbook.anyEntryLogged = logged
        baby = nil
        logbook = nil
    }

    /// Day 0 is June 10. Sam was off from 10 PM to 6 AM.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 10 + day, hour: hour, minute: minute))!
    }
    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> String { Format.time(at(day, hour, minute)) }

    @discardableResult
    private func log(_ kind: EntryKind, _ start: Date, by name: String? = "Kim", for child: Baby? = nil, loggedAt: Date? = nil, _ fill: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        fill(&draft)
        let entry = try logbook.add(draft, to: child ?? baby, in: context, save: false)
        entry.endedAt = draft.endedAt
        (entry.deviceID, entry.loggedBy, entry.createdAt) = (name == "Sam" ? Prefs.deviceID : "\(name ?? "nobody")s-phone", name, loggedAt ?? draft.endedAt ?? start)
        try context.save()
        return entry
    }
    private func bottle(_ start: Date, _ ml: Double = 120, by name: String? = "Kim", for child: Baby? = nil) throws {
        try log(.bottle, start, by: name, for: child) { $0.amountML = ml }
    }
    private func dose(_ label: String, _ start: Date, by name: String? = "Kim", loggedAt: Date? = nil, note: String = "") throws {
        try log(.medicine, start, by: name, loggedAt: loggedAt) { ($0.label, $0.note) = (label, note) }
    }

    private func missed(_ now: Date? = nil, since: Date? = nil, ended: Date? = nil, shown: Date? = nil, before: Date? = nil, children: [Baby]? = nil) throws -> Missed? {
        let now = now ?? at(1, 6, 10), over = ended ?? at(1, 6)
        var due = WhileOff.Due(ended: Dictionary(uniqueKeysWithValues: (children ?? [baby]).map { ($0.id!, over) }), since: since ?? at(0, 22), shown: shown)
        due.before[baby.id!] = before
        return TodayFacts(baby: baby, now: now, logbook: logbook, in: context).missed(due, among: try context.fetch(TodayLog.request(for: baby, now: now)), unit: .milliliters)
    }
    /// Without "Since 10:00 PM: ", which every line but one here begins with.
    private func words(_ now: Date? = nil) throws -> [String] {
        try missed(now)?.children.flatMap { child -> [String] in
            let line = child.line.map { line -> String in
                XCTAssertTrue(line.hasPrefix("Since \(time(0, 22)): "), line)
                return String(line.dropFirst("Since \(time(0, 22)): ".count))
            }
            return [child.name].compactMap { $0 } + child.doses + [line].compactMap { $0 } + child.notes
        } ?? []
    }

    // MARK: A night

    func testANight() throws {
        try bottle(at(0, 21, 30))
        for hour in [23, 26, 29] { try bottle(at(0, 0).addingTimeInterval(Double(hour) * 3600)) }
        try log(.diaper, at(1, 2, 10)) { $0.diaper = .dirty }
        try log(.diaper, at(1, 5, 10)) { $0.diaper = .wet }
        try log(.sleep, at(1, 2, 30)) { $0.endedAt = self.at(1, 4, 50) }
        let missed = try XCTUnwrap(missed())
        XCTAssertEqual(missed.title, "Logged by Kim")
        XCTAssertEqual(try words(), ["3 feeds · 2 diapers, 1 dirty · slept \(time(1, 2, 30)) to \(time(1, 4, 50))"], "the last feed is on the card above")
    }

    func testNothingWithoutAnythingNew() throws {
        XCTAssertNil(try missed())
        try bottle(at(0, 21))
        try bottle(at(1, 1), by: "Sam")
        XCTAssertNil(try missed(), "his own, and one from before")
        try bottle(at(1, 5))
        XCTAssertNil(try missed(), "one feed, which the card above has")
        try bottle(at(1, 5, 50), by: "Sam")
        XCTAssertEqual(try words(), ["1 feed"])
    }

    /// The card above says how long she has been asleep.
    func testTheSleepSheIsInIsntRepeated() throws {
        try log(.sleep, at(1, 1)) { $0.endedAt = self.at(1, 3) }
        try log(.sleep, at(1, 5))
        XCTAssertNil(try missed())
    }

    /// Told of when it began. That she woke isn't told on any phone.
    func testASleepFromBeforeThatEndedInIt() throws {
        let sleep = try log(.sleep, at(0, 21))
        XCTAssertNil(try missed(), "she is still in it")
        sleep.endedAt = at(1, 5, 30)
        try context.save()
        XCTAssertEqual(try words(), ["slept \(time(0, 21)) to \(time(1, 5, 30))"])
    }

    func testTheLastSleepWasHisOwn() throws {
        try log(.sleep, at(1, 1)) { $0.endedAt = self.at(1, 3) }
        XCTAssertEqual(try words(), ["slept \(time(1, 1)) to \(time(1, 3))"])
        try log(.sleep, at(1, 4), by: "Sam") { $0.endedAt = self.at(1, 5) }
        XCTAssertNil(try missed())
    }

    func testWhatCameOnlyAfterwardsIsNoReason() throws {
        try log(.diaper, at(1, 7))
        XCTAssertNil(try missed(at(1, 7, 10)), "this phone was told, or could have been")
        try log(.diaper, at(1, 5))
        XCTAssertEqual(try words(at(1, 7, 10)), ["2 wet diapers"], "but the numbers are of all since then")
    }

    func testTheOtherPhonesClockIsAhead() throws {
        try dose("Tylenol", at(1, 6, 4))
        XCTAssertEqual(try words(at(1, 6, 5)), ["Tylenol at \(time(1, 6, 4))"], "given at 5:59, and announced nowhere")
    }

    func testAnEntryThatGetsHereLate() throws {
        XCTAssertNil(try missed())
        try log(.diaper, at(1, 3))
        XCTAssertNotNil(try missed(at(1, 6, 30)))
    }

    // MARK: Doses and fevers

    func testEveryDoseAndFeverHoweverMany() throws {
        try dose("Tylenol · 2.5 ml", at(0, 22, 15))
        try dose("Vitamin D · 400 IU", at(0, 23))
        try dose("Ibuprofen", at(1, 1))
        try dose("Tylenol · 2.5 ml", at(1, 5), note: "spat half of it out")
        try log(.temperature, at(1, 0, 50)) { $0.temperatureC = 38.6 }
        try log(.temperature, at(1, 4, 50)) { $0.temperatureC = 37.2 }
        let fever = try XCTUnwrap(context.fetch(LogEntry.request()).first { $0.temperatureC > 38 }).title(unit: .milliliters)
        XCTAssertEqual(try words(), ["Tylenol · 2.5 ml at \(time(1, 5)): “spat half of it out”", "Ibuprofen at \(time(1, 1))", "\(fever) at \(time(1, 0, 50))",
                                     "Tylenol · 2.5 ml at \(time(0, 22, 15)) yesterday"])
    }

    /// Given at 9 PM and written down at 11. No alert told this phone at 11.
    func testADoseLoggedLate() throws {
        try dose("Tylenol", at(0, 21), loggedAt: at(0, 23))
        try log(.diaper, at(0, 21), loggedAt: at(0, 23))
        XCTAssertEqual(try words(), ["Tylenol at \(time(0, 21)) yesterday"])
    }

    /// One from before he was off was announced here, and still counts for whoever is on now.
    func testADoseFromBefore() throws {
        try dose("Tylenol", at(0, 6, 30))
        XCTAssertEqual(try words(), ["Tylenol at \(time(0, 6, 30)) yesterday"])
        XCTAssertNil(try missed(at(1, 6, 30)), "a day ago")
        try dose("Ibuprofen", at(0, 21), by: "Sam")
        XCTAssertEqual(try words().count, 1, "his own he knows")
        XCTAssertNil(try missed(before: at(0, 12)), "he has read of it here at noon, and it is no reason to come up again")
        try log(.diaper, at(1, 2))
        XCTAssertEqual(try missed(before: at(0, 12))?.children.first?.doses, ["Tylenol at \(time(0, 6, 30)) yesterday"], "but with anything else it is there")
    }

    func testADoseReadOfAndOneLoggedLater() throws {
        try dose("Tylenol", at(0, 11), loggedAt: at(0, 13))
        XCTAssertNotNil(try missed(before: at(0, 12)), "it wasn't in the log at noon")
    }

    func testItSaysNothingOfTheNextOne() throws {
        try dose("Tylenol · 2.5 ml", at(1, 2))
        XCTAssertEqual(try words(), ["Tylenol · 2.5 ml at \(time(1, 2))"])
    }

    // MARK: Notes

    func testNotesIfTheyAreFew() throws {
        try log(.note, at(1, 3)) { $0.note = "She likes the hallway light on" }
        try log(.diaper, at(1, 4)) { $0.note = "Rash is better" }
        XCTAssertEqual(try words(), ["1 wet diaper", "Diaper at \(time(1, 4)): “Rash is better”", "Note at \(time(1, 3)): “She likes the hallway light on”"])
        try log(.note, at(1, 5)) { $0.note = "Out of size 2" }
        XCTAssertEqual(try words(), ["1 wet diaper · 3 notes"])
    }

    /// For the doctor. They come up on the day of the visit.
    func testQuestionsForTheVisitAreLeftOut() throws {
        try log(.note, at(1, 3)) { ($0.note, $0.label) = ("Is the rash normal?", VisitMark.open.rawValue) }
        XCTAssertNil(try missed())
    }

    func testALongNoteIsCut() throws {
        try log(.note, at(1, 3)) { $0.note = String(repeating: "awake again ", count: 40) }
        XCTAssertLessThan(try XCTUnwrap(words().first).count, 160)
    }

    // MARK: Whose

    func testWhoLogged() throws {
        try log(.diaper, at(1, 1))
        try log(.sleep, at(1, 2), by: "Nanit") { ($0.endedAt, $0.label) = (self.at(1, 4), "nanit:1") }
        XCTAssertEqual(try missed()?.title, "Logged by Kim", "the camera isn't anybody")
        try log(.diaper, at(1, 3), by: "Grandma")
        XCTAssertEqual(try missed()?.title, "Logged by Grandma and Kim")
        try log(.diaper, at(1, 4), by: "Ada")
        XCTAssertEqual(try missed()?.title, "Logged by Ada, Grandma and Kim")
    }

    /// The other parent's, or that of a sitter who looks at the parents' log: "your partner" may be wrong.
    func testAPhoneWithoutAName() throws {
        try log(.diaper, at(1, 1), by: "Me")
        XCTAssertEqual(try missed()?.title, "Logged on another phone")
        try log(.diaper, at(1, 2))
        XCTAssertEqual(try missed()?.title, "Logged by Kim and on another phone")
    }

    func testOnlyTheCamera() throws {
        try log(.sleep, at(1, 2), by: "Nanit") { ($0.endedAt, $0.label) = (self.at(1, 4), "nanit:1") }
        XCTAssertEqual(try missed()?.title, "Logged by Nanit")
    }

    /// On his iPad he knew of it.
    func testHisOtherPhone() throws {
        try log(.diaper, at(1, 1), by: "Sam").deviceID = "sams-ipad"
        XCTAssertNil(try missed())
    }

    func testADayAgo() throws {
        try log(.diaper, at(0, 12))
        XCTAssertEqual(try missed(at(1, 6, 10), since: at(0, 6, 10))?.children.first?.line, "Since yesterday, \(time(0, 6, 10)): 1 wet diaper")
    }

    // MARK: Until it is over

    func testTheNextEntryLoggedHereEndsIt() throws {
        try log(.diaper, at(1, 3))
        try log(.diaper, at(1, 5), by: "Sam")
        let shown = at(1, 6, 5)
        XCTAssertNotNil(try missed(shown: shown))
        try log(.diaper, at(1, 6, 7), by: "Kim")
        try log(.sleep, at(1, 6, 7), by: "Nanit", loggedAt: at(1, 6, 8)) { ($0.endedAt, $0.label) = (self.at(1, 6, 8), "nanit:1") }.deviceID = Prefs.deviceID
        XCTAssertNotNil(try missed(shown: shown), "Kim's, and what this phone took from the camera by itself")
        let own = try log(.diaper, at(1, 5, 30), by: "Sam", loggedAt: at(1, 6, 8))
        XCTAssertNil(try missed(shown: shown))
        context.delete(own)
        try context.save()
        XCTAssertNotNil(try missed(shown: shown), "it was undone")
    }

    // MARK: Twins

    func testTwins() throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: at(-90, 0), in: context)
        try bottle(at(1, 1))
        try bottle(at(1, 4))
        try bottle(at(1, 1, 20), for: olivia)
        try bottle(at(1, 4, 20), 90, for: olivia)
        try log(.sleep, at(1, 5), for: olivia)
        try log(.medicine, at(1, 2), for: olivia) { $0.label = "Tylenol" }
        let both = try XCTUnwrap(missed(children: [baby, olivia]))
        XCTAssertEqual(both.children.map(\.name), ["Mina", "Olivia"])
        XCTAssertEqual(both.children[0].line, "Since \(time(0, 22)): 2 feeds")
        XCTAssertEqual(both.children[1].line, "Since \(time(0, 22)): 2 feeds, the last 90 ml at \(time(1, 4, 20)) · asleep since \(time(1, 5))", "no card on this screen has them")
        XCTAssertEqual(both.children[1].doses, ["Tylenol at \(time(1, 2))"])
        XCTAssertEqual(try missed(children: [baby])?.children.map(\.name), ["Mina"], "this phone was on for Olivia")
        XCTAssertEqual(Spoken.missed(both.children[1]), "Olivia, Tylenol at \(time(1, 2)), Since \(time(0, 22)): 2 feeds, the last 90 milliliters at \(time(1, 4, 20)), asleep since \(time(1, 5))")
    }

    func testATwinWhoNursed() throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: at(-90, 0), in: context)
        try log(.nursing, at(1, 4), for: olivia) { ($0.side, $0.endedAt) = (.left, self.at(1, 4, 15)) }
        let missed = try XCTUnwrap(missed(children: [baby, olivia]))
        XCTAssertEqual(missed.children.map(\.line), ["Since \(time(0, 22)): 1 feed, on the left at \(time(1, 4))"])
    }

    // MARK: Food

    /// From six months. The card above has her last bottle.
    func testMeals() throws {
        baby.birthDate = at(-250, 0)
        try log(.solid, at(1, 5)) { $0.label = "Banana" }
        XCTAssertEqual(try words(), ["1 meal"])
        try bottle(at(1, 5, 30))
        try log(.solid, at(1, 5, 40)) { $0.label = "Toast" }
        XCTAssertEqual(try words(), ["2 meals"])
    }

    /// From her first birthday the card has her last meal of any kind.
    func testATwoYearOld() throws {
        baby.birthDate = at(-800, 0)
        try log(.solid, at(1, 5)) { $0.label = "Banana" }
        XCTAssertNil(try missed())
        try bottle(at(1, 1))
        XCTAssertEqual(try words(), ["1 feed"], "that isn't the one on the card")
        try log(.solid, at(1, 2)) { $0.label = "Toast" }
        try dose("Ibuprofen", at(0, 14))
        XCTAssertEqual(try words(), ["Ibuprofen at \(time(0, 14)) yesterday", "2 meals · 1 feed"])
    }

    func testAToddlerWhoIsntOnTheScreen() throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: at(-800, 0), in: context)
        try log(.solid, at(1, 4), for: olivia) { $0.label = "Toast" }
        try log(.solid, at(1, 5), for: olivia) { $0.label = "Banana" }
        XCTAssertEqual(try missed(children: [baby, olivia])?.children.map(\.line), ["Since \(time(0, 22)): 2 meals, the last at \(time(1, 5))"])
    }

    // MARK: Asked for once

    /// Drawn for every tap, and a twin's entries come from the store each time they are read.
    func testTheAnswerIsKept() throws {
        let entry = try log(.diaper, at(1, 3)), now = at(1, 6, 10)
        let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context), entries = try context.fetch(TodayLog.request(for: baby, now: now))
        let due = WhileOff.Due(ended: [baby.id!: at(1, 6)], since: at(0, 22), shown: nil)
        XCTAssertEqual(facts.missed(due, among: entries, unit: .ounces)?.children.first?.line, "Since \(time(0, 22)): 1 wet diaper")
        entry.diaper = .dirty   // `TodayLookups` makes new facts then
        XCTAssertEqual(facts.missed(due, among: entries, unit: .ounces)?.children.first?.line, "Since \(time(0, 22)): 1 wet diaper")
        XCTAssertNil(facts.missed(WhileOff.Due(ended: [:], since: at(0, 22), shown: nil), among: entries, unit: .ounces))
        XCTAssertNil(facts.missed(due, among: [], unit: .ounces), "the view had none yet a moment ago")
    }

    /// Which of the questions comes first in it.
    func testOneDoseOrTwo() throws {
        try dose("Tylenol", at(1, 2))
        try dose("acetaminophen", at(1, 2, 20), by: "Sam")
        try dose("Vitamin D", at(1, 3))
        try dose("Vitamin D", at(1, 3, 1), by: "Sam")
        let questions = DuplicateQuestion.open(in: try context.fetch(LogEntry.request()), answered: "", isViewOnly: false, now: at(1, 6))
        XCTAssertEqual(questions.count, 2)
        XCTAssertEqual(questions.filter(\.isAboutADose).map(\.title), ["One dose or two?"])
    }
}
