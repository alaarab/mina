import CoreData
import XCTest
@testable import Mina

/// What Today leaves out, because it is there already or hasn't changed in weeks.
/// Nothing that is short, late or worth a call may go with it.
final class LessOnTodayTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 5, day: 28, hour: 14))! }

    override func setUp() {
        super.setUp()
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
    }

    override func tearDown() {
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        logbook = nil
        super.tearDown()
    }

    // MARK: Goals

    private func goals(feeds: [(kind: EntryKind, hoursAgo: Double)], ageDays: Int, at now: Date, custom: [Goal.Kind: Double] = [:]) throws -> (all: [Goal], shown: [Goal]) {
        let baby = try logbook.createBaby(name: "Mina", birthDate: calendar.date(byAdding: .day, value: -ageDays, to: calendar.startOfDay(for: now))!, in: context)
        // One child at a time: with six hundred here, each save went through them all.
        defer { context.delete(baby) }
        for feed in feeds {
            var draft = EntryDraft(kind: feed.kind, startedAt: now.addingTimeInterval(-feed.hoursAgo * 3600))
            if feed.kind == .bottle { draft.amountML = 90 } else { draft.endedAt = draft.startedAt.addingTimeInterval(900) }
            try logbook.add(draft, to: baby, in: context)
        }
        let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context), entries = logbook.entries(for: baby, from: now.addingTimeInterval(-86_400), in: context)
        let summary = DaySummary(entries: entries, day: now, now: now)
        let all = facts.goals(for: summary, lastFeed: feeds.map(\.hoursAgo).min().map { now.addingTimeInterval(-$0 * 3600) }, custom: custom)
        return (all, TodayLog.shown(all, for: summary, custom: custom))
    }

    /// "Fed 1h 26m ago" is the first thing on the screen, and "1h 26m since the last feed"
    /// stood at the end of the goals all day.
    func testTheTimeSinceHerLastFeedIsSaidOnceUntilItIsLate() throws {
        func gap(_ hours: Double, custom: [Goal.Kind: Double] = [:]) throws -> Goal? {
            try goals(feeds: [(.bottle, hours)], ageDays: 9, at: now, custom: custom).shown.first { $0.kind == .feedGap }
        }
        XCTAssertNil(try gap(1.4))
        XCTAssertNil(try gap(3.4))
        XCTAssertEqual(try gap(3.6)?.status, .behind, "half an hour before her four hours are up")
        XCTAssertEqual(try gap(4.2)?.status, .short)
        XCTAssertEqual(try gap(1.4, custom: [.feedGap: 6])?.status, .onTrack, "a number of their own stays where they look for it")
        XCTAssertNil(try goals(feeds: [], ageDays: 9, at: now).shown.first { $0.kind == .feedGap }, "\"No feeds logged yet\" is up there too")
    }

    /// "0 oz by bottle + 6 nursings · 21 oz goal", for a baby who gets no bottle.
    func testNoOuncesAreAskedOfABabyWhoOnlyNurses() throws {
        func milk(_ feeds: [(kind: EntryKind, hoursAgo: Double)], custom: [Goal.Kind: Double] = [:]) throws -> Bool {
            try goals(feeds: feeds, ageDays: 21, at: now, custom: custom).shown.contains { $0.kind == .volume }
        }
        XCTAssertFalse(try milk([(.nursing, 1), (.nursing, 4)]))
        XCTAssertTrue(try milk([(.nursing, 1), (.bottle, 4)]))
        XCTAssertTrue(try milk([(.bottle, 1)]))
        XCTAssertTrue(try milk([]), "nothing says yet how she is fed")
        XCTAssertTrue(try milk([(.nursing, 1)], custom: [.volume: 300]), "a plan to top her up")
    }

    func testNothingLateOrShortIsEverLeftOut() throws {
        for ageDays in [0, 2, 5, 9, 21, 40, 70, 120, 250, 400] {
            for hour in [1, 8, 14, 20, 23] {
                for hoursAgo in [0.5, 2, 3.7, 4.5, 7, 13] {
                    for kind in [EntryKind.bottle, .nursing] {
                        let at = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now)!
                        let (all, shown) = try goals(feeds: [(kind, hoursAgo)], ageDays: ageDays, at: at)
                        for goal in all where !shown.contains(goal) {
                            XCTAssertEqual(goal.status, .onTrack, "\(goal.title), day \(ageDays), \(hour):00")
                            XCTAssertNil(goal.guideShortOf, "\(goal.title), day \(ageDays), \(hour):00")
                        }
                        XCTAssertEqual(shown, all.filter(shown.contains), "in the same order")
                    }
                }
            }
        }
    }

    // MARK: The recap

    /// "5 feeds · 15 oz · 4 diapers" stood right under the tiles that say so. What was pumped
    /// is in none of them: the button has the stash.
    func testTodaysRecapSaysOnlyWhatTheTilesDoNot() {
        var day = DaySummary()
        (day.feeds, day.bottleML, day.foods, day.diapers, day.sleepSeconds) = (5, VolumeUnit.ounces.milliliters(fromDisplay: 15), 2, 4, 9 * 3600)
        XCTAssertEqual(TodayLog.recap(day, isToday: true, unit: .ounces), "")
        XCTAssertEqual(TodayLog.recap(day, isToday: false, unit: .ounces), "5 feeds · 15 oz · 2 food entries · 4 diapers · 9h sleep")
        day.pumpedML = VolumeUnit.ounces.milliliters(fromDisplay: 6)
        XCTAssertEqual(TodayLog.recap(day, isToday: true, unit: .ounces), "6 oz pumped")
        XCTAssertEqual(TodayLog.recap(day, isToday: false, unit: .ounces), "5 feeds · 15 oz · 2 food entries · 4 diapers · 9h sleep · 6 oz pumped")
    }

    // MARK: The next feed

    /// "around 4:00 AM, every 3h going by her last 9 feeds" took two lines on every phone.
    func testTheNextFeedSaysWhenAndHowMinaKnows() {
        let at = calendar.date(bySettingHour: 4, minute: 0, second: 0, of: now)!
        func line(_ basis: String) -> String { TodayLog.line(under: FeedPrediction(expectedAt: at, interval: 3 * 3600, basis: basis)) }
        XCTAssertEqual(line("her last 9 feeds"), "around \(Format.time(at)), by her last 9 feeds")
        XCTAssertEqual(line("the Guide for newborns"), "around \(Format.time(at)), by the Guide for newborns")
        XCTAssertEqual(line("typical for weeks 3–4"), "around \(Format.time(at)), typical for weeks 3–4")
    }

    /// The three there are, from where they are made.
    func testEveryBasisReadsAsASentence() throws {
        let asleep = (0..<6).map { now.addingTimeInterval(-Double($0) * 5.5 * 3600) }
        for (feeds, ageDays) in [((0..<6).map { now.addingTimeInterval(-Double($0) * 3 * 3600) }, 21), ([now], 21), (asleep, 9)] {
            let line = TodayLog.line(under: try XCTUnwrap(Predictor.nextFeed(feedTimes: feeds, stage: Guidance.stage(forAgeDays: ageDays), now: now)))
            XCTAssertNotNil(line.range(of: #", (by her last \d feeds|by the Guide for newborns|typical for weeks 3–4)$"#, options: .regularExpression), line)
        }
    }

    // MARK: Who logged it

    /// "by Kim" stood under every row of Kim's own day, on Kim's phone.
    func testOnlyTheOtherOnesRowsSayWho() throws {
        let baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-30 * 86_400), in: context)
        let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context)
        Prefs.defaults.set("Kim", forKey: Prefs.nameKey)
        func row(by name: String, on phone: String? = nil, note: String = "") throws -> String? {
            var draft = EntryDraft(kind: .bottle, startedAt: now)
            (draft.amountML, draft.loggedBy, draft.note) = (90, name, note)
            let entry = try logbook.add(draft, to: baby, in: context)
            if let phone { entry.deviceID = phone }
            XCTAssertEqual(Spoken.entry(entry, unit: .ounces, facts: facts).contains("by "), facts.subtitle(of: entry)?.hasPrefix("by ") ?? false, "VoiceOver says what is there")
            return facts.subtitle(of: entry)
        }
        XCTAssertNil(try row(by: "Kim"))
        XCTAssertEqual(try row(by: "Sam", on: "sams-phone"), "by Sam")
        XCTAssertEqual(try row(by: "", on: "sams-phone"), "by your partner")
        XCTAssertEqual(try row(by: "Kim", on: "another-phone"), "by Kim", "two of the same name, or an iPad")
        XCTAssertEqual(try row(by: "Sam"), "by Sam", "logged here before it was Kim's phone")
        XCTAssertEqual(try row(by: "Kim", note: "Spit up"), "Spit up")
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        XCTAssertEqual(try row(by: "Kim"), "by Kim", "no name on this phone to compare it with")
    }
}
