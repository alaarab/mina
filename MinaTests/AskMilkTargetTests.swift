import CoreData
import XCTest
@testable import Mina

/// Ask tells the model the same targets Today, the widgets and Siri show.
final class AskMilkTargetTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 3, minute: 12))!

    override func setUpWithError() throws {
        Goals.setCustom([:])
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-120 * 86_400), in: context)
    }
    override func tearDown() { (logbook, baby) = (nil, nil) }

    /// 5.8 kg at ten weeks, and only measured since. Today, the widgets and Siri
    /// went by that weight, and Ask by a baby nobody had weighed.
    func testAskHasTheMilkTargetTodayHas() throws {
        var weighed = EntryDraft(kind: .growth, startedAt: now.addingTimeInterval(-46 * 86_400))
        weighed.weightGrams = 5800
        try logbook.add(weighed, to: baby, in: context)
        for days in [40.0, 33, 26] {
            var measured = EntryDraft(kind: .growth, startedAt: now.addingTimeInterval(-days * 86_400))
            measured.headCM = 40
            try logbook.add(measured, to: baby, in: context)
        }
        let stage = baby.guideStage(on: now), age = baby.ageDays(on: now), weight = logbook.latestWeight(for: baby, in: context)
        let milk = try XCTUnwrap(Goals.targets(for: stage, ageDays: age, weightGrams: weight?.grams, weighedAt: weight?.at, now: now)[.volume])
        XCTAssertNotEqual(milk, Goals.targets(for: stage, ageDays: age, now: now)[.volume])
        let entries = try AskContext.entries(for: baby, in: context, now: now)
        let text = AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: entries, unit: .milliliters, now: now)
        XCTAssertTrue(text.contains(" \(Int(milk.rounded())) ml of milk"), "\(milk); " + (text.components(separatedBy: "\n").first { $0.hasPrefix("Targets") } ?? text))
    }
}
