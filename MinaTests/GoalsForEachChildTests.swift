import CoreData
import XCTest
@testable import Mina

/// Goals were one set for the whole phone: a toddler's four feeds, eight hours
/// apart, were also the four-day-old's.
final class GoalsForEachChildTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var toddler: Baby!
    private var newborn: Baby!
    private let now = Calendar.current.date(bySettingHour: 15, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    private let plan: [Goal.Kind: Double] = [.feeds: 4, .feedGap: 8]
    /// The plan as 1.1.1 saves it.
    private let old = Data(#"{"feeds":4,"feedGap":8}"#.utf8)

    override func setUpWithError() throws {
        forget()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        toddler = try logbook.createBaby(name: "Zayn", birthDate: now.addingTimeInterval(-790 * 86_400), in: context)
        newborn = try logbook.createBaby(name: "Olivia", birthDate: now.addingTimeInterval(-4 * 86_400), in: context)
        Prefs.selectedBabyID = toddler.id
    }

    override func tearDown() {
        forget()
        (toddler, newborn, logbook) = (nil, nil, nil)
    }

    private func forget() {
        for key in [Goals.customKey, Goals.phoneKey, "merge.into"] { Prefs.defaults.removeObject(forKey: key) }
        (Prefs.selectedBabyID, Prefs.shownBabyID) = (nil, nil)
    }

    private func goals(_ baby: Baby) -> [Goal.Kind: Double] { logbook.goals(setFor: baby, in: context) }
    private func update(from111 picked: Baby?) {
        Prefs.selectedBabyID = picked?.id
        Prefs.defaults.set(old, forKey: Goals.phoneKey)
    }

    // MARK: Each her own

    func testAToddlersPlanLeavesTheNewborns() {
        Goals.setCustom(plan, for: toddler.id)
        Goals.change(.wet, to: 9, from: [.wet: 4], unit: .ounces, for: newborn.id)
        XCTAssertEqual(goals(toddler), plan)
        XCTAssertEqual(goals(newborn), [.wet: 9])
        Goals.setCustom([:], for: newborn.id)
        XCTAssertEqual(goals(newborn), [:])
        XCTAssertEqual(goals(toddler), plan, "turned off for one")
        let hers = Goals.targets(for: newborn.guideStage(on: now), ageDays: newborn.ageDays(on: now), custom: goals(newborn), now: now)
        XCTAssertEqual(hers[.feeds], 8)
        XCTAssertEqual(hers[.feedGap], 4)
    }

    /// The goals widget kept the old number until the next entry.
    func testTheWidgetIsDrawnAgainForAChangedGoal() {
        let before = WidgetSettings.Shown()
        Goals.setCustom([.feeds: 9], for: newborn.id)
        XCTAssertNotEqual(WidgetSettings.Shown(), before)
    }

    // MARK: The set from before the update

    /// A widget or Siri can be first, and Siri can be asked about the other one.
    func testItGoesToTheOnePickedWhoeverIsAskedAboutFirst() {
        update(from111: toddler)
        XCTAssertEqual(goals(newborn), [:])
        XCTAssertEqual(goals(toddler), plan)
        Prefs.selectedBabyID = newborn.id
        XCTAssertEqual(goals(newborn), [:], "once")
        XCTAssertEqual(goals(toddler), plan)
        XCTAssertEqual(Prefs.defaults.data(forKey: Goals.phoneKey), old, "1.1.1 finds it as it was")
    }

    func testWithNobodyPickedItGoesToTheOneOnScreen() {
        update(from111: nil)
        for shown in [newborn!, toddler!] {
            Prefs.defaults.removeObject(forKey: Goals.customKey)
            Prefs.shownBabyID = shown.id
            XCTAssertEqual(logbook.currentBaby(in: context), shown)
            XCTAssertEqual(goals(shown == toddler ? newborn : toddler), [:])
            XCTAssertEqual(goals(shown), plan)
        }
    }

    /// Added before anything had read the goals. She is picked at once.
    func testAChildAddedAfterTheUpdateNeverGetsIt() throws {
        update(from111: toddler)
        let third = try logbook.createBaby(name: "Ada", birthDate: now, in: context)
        Prefs.selectedBabyID = third.id
        XCTAssertEqual(goals(third), [:])
        XCTAssertEqual(goals(toddler), plan)
    }

    func testTurnedOffItDoesNotComeBack() {
        update(from111: toddler)
        XCTAssertEqual(goals(toddler), plan)
        Goals.setCustom([:], for: toddler.id)
        XCTAssertEqual(goals(toddler), [:])
        XCTAssertEqual(goals(newborn), [:])
    }

    func testWithOneChildNothingChanges() throws {
        context.delete(newborn)
        try context.save()
        for picked in [toddler.id, nil, UUID()] {   // the last: a log that is gone since
            forget()
            Prefs.defaults.set(old, forKey: Goals.phoneKey)
            Prefs.selectedBabyID = picked
            XCTAssertEqual(goals(toddler), plan)
        }
    }

    /// The one picked isn't here: iCloud hasn't brought her log yet, or it is no
    /// longer shared. Nobody else gets her numbers meanwhile.
    func testItWaitsForTheOnePicked() throws {
        let missing = UUID()
        Prefs.selectedBabyID = missing
        Prefs.defaults.set(old, forKey: Goals.phoneKey)
        XCTAssertEqual(goals(toddler), [:])
        XCTAssertEqual(goals(newborn), [:])
        let baby = try logbook.createBaby(name: "Ada", birthDate: now, in: context)
        baby.id = missing
        XCTAssertEqual(goals(baby), plan)
    }

    /// Part of the log can't be opened: the one shown may not be the one from before.
    func testNothingIsGivenAwayWhileALogIsClosed() {
        update(from111: nil)
        logbook.persistence.loadError = LogbookError.notSetUp
        XCTAssertEqual(goals(toddler), [:])
        XCTAssertEqual(goals(newborn), [:])
        logbook.persistence.loadError = nil
        XCTAssertEqual([goals(toddler), goals(newborn)].filter { $0 == plan }.count, 1)
    }

    // MARK: Logs that go

    func testTheyMoveWithAMerge() throws {
        Goals.setCustom(plan, for: toddler.id)
        let gone = toddler.id
        try logbook.merge(toddler, into: newborn, in: context)
        XCTAssertEqual(goals(newborn), plan)
        XCTAssertEqual(Goals.custom(for: gone), [:])
    }

    func testAMergeKeepsWhatTheOneThatStaysHas() throws {
        Goals.setCustom(plan, for: toddler.id)
        Goals.setCustom([.feeds: 9], for: newborn.id)
        let gone = toddler.id
        try logbook.merge(toddler, into: newborn, in: context)
        XCTAssertEqual(goals(newborn), [.feeds: 9])
        XCTAssertEqual(Goals.custom(for: gone), [:])
    }

    /// Back from its backup, a log has a new id.
    func testTheyComeBackWithALog() {
        Goals.setCustom(plan, for: toddler.id)
        let back = UUID()
        logbook.rememberPutBack(of: toddler.id!, as: back)
        XCTAssertEqual(Goals.custom(for: back), plan)
    }

    func testALogThatIsGoneLeavesNothingForAnother() throws {
        Goals.setCustom(plan, for: toddler.id)
        context.delete(toddler)
        try context.save()
        XCTAssertEqual(goals(newborn), [:])
        XCTAssertEqual(goals(try logbook.createBaby(name: "Zayn", birthDate: now, in: context)), [:], "not even one of the same name")
    }
}
