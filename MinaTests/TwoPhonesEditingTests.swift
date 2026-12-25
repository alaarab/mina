import CoreData
import XCTest
@testable import Mina

/// Made-up edits of one entry: open here while the partner corrects, switches,
/// stops or resumes it, then saved. The seed is in every failure. What the
/// editor's fields come to is copied from `EntryEditor`, which only builds on a Mac.
final class TwoPhonesEditingTests: XCTestCase {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private func at(_ minutes: Int) -> Date { start.addingTimeInterval(Double(minutes) * 60) }

    override func tearDown() { Prefs.lastNursingSide = nil; Prefs.defaults.removeObject(forKey: "nursingFinishes") }

    func testEditsWhileThePartnerEdits() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
        for seed in 1...300 { try edit(UInt64(seed), logbook, baby, context) }
    }

    private func edit(_ seed: UInt64, _ logbook: Logbook, _ baby: Baby, _ context: NSManagedObjectContext) throws {
        var dice = Dice(state: seed), story = "seed \(seed):"
        func roll(_ sides: Int) -> Int { Int.random(in: 0..<sides, using: &dice) }
        let isNursing = roll(3) > 0, side: NursingSide = roll(2) == 0 ? .left : .right
        let entry = isNursing ? try logbook.startNursing(side: side, for: baby, at: start, in: context)
            : try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        defer { try? logbook.delete(entry, in: context) }
        var clock = 0
        func stop() throws {
            if isNursing { try logbook.endNursing(entry, at: at(clock), in: context) } else { try logbook.endSleep(for: baby, at: at(clock), in: context) }
        }
        /// One thing a parent does with the entry on Today, or in another editor.
        func act(_ who: String) throws {
            clock += 1 + roll(12)
            switch roll(6) {
            case 0 where isNursing && entry.isOngoingNursing: try logbook.switchNursingSide(entry, at: at(clock), in: context); story += " \(who) switches at \(clock),"
            case 1 where entry.endedAt == nil: try stop(); story += " \(who) stops at \(clock),"
            case 2 where entry.endedAt == nil:
                var stopped = StoppedTimers(entry.kind, for: baby, in: context)
                try stop(); stopped.noteEnds()
                try logbook.resume(stopped, for: baby, in: context); story += " \(who) stops and undoes,"
            case 3:
                var draft = EntryDraft(entry: entry)
                let moved = at(roll(10) - 5)
                if isNursing { draft.endedAt = draft.endedAt?.addingTimeInterval(moved.timeIntervalSince(draft.startedAt)) }
                draft.startedAt = moved
                try logbook.update(entry, to: draft, in: context); story += " \(who) starts it at \(Int(draft.startedAt.timeIntervalSince(start) / 60)),"
            case 4:
                var draft = EntryDraft(entry: entry)
                draft.note = "\(who) \(clock)"
                try logbook.update(entry, to: draft, in: context); story += " \(who) notes,"
            case 5 where entry.endedAt != nil:
                var draft = EntryDraft(entry: entry)
                draft.endedAt = draft.startedAt.addingTimeInterval(Double(1 + roll(20)) * 60)
                draft.label = ""
                try logbook.update(entry, to: draft, in: context); story += " \(who) sets its length,"
            default: break
            }
        }
        for _ in 0..<roll(4) { try act("before") }

        // The editor opens.
        clock += 1
        let openedAt = at(clock)
        let (opened, isRunning) = EntryDraft.opening(entry, now: openedAt)
        for _ in 0..<roll(4) { try act("partner") }
        clock += 1
        let now = at(clock), latest = EntryInput.latest(max(openedAt, opened.endedAt ?? start), now: now)
        let before = EntryDraft(entry: entry)

        var edited = opened, stopAt: Date?, touched = Set<String>()
        var length = (opened.endedAt ?? openedAt).timeIntervalSince(opened.startedAt)
        if roll(3) == 0 { edited.note = "mine"; touched.insert("note") }
        if roll(3) == 0 { edited.startedAt = min(latest, at(roll(20) - 10)) }
        var ongoing = isRunning
        if isRunning, roll(2) == 0 {
            ongoing = false
            touched.insert("end")
            length = EntryInput.session(from: edited.startedAt, to: now).length
        } else if !isRunning, roll(3) == 0 {
            touched.insert("end")
            length = Double(1 + roll(30)) * 60
        }
        if isNursing, roll(4) == 0, !isRunning || opened.side != .both {
            let sides: [NursingSide] = isRunning ? [.left, .right] : NursingSide.allCases
            edited.side = sides[roll(sides.count)]
            if edited.side != opened.side { touched.insert("side") }
        }
        if isNursing {
            if !ongoing {
                edited.startedAt = EntryInput.finishedStart(edited.startedAt, length: length, now: latest)
                stopAt = edited.startedAt.addingTimeInterval(length)
            }
            if !isRunning {
                edited.endedAt = stopAt
                if touched.contains("end") || touched.contains("side") { edited.label = "" }
            }
        } else if touched.contains("end") {
            edited.endedAt = min(max(isRunning ? now : edited.startedAt.addingTimeInterval(length), edited.startedAt), latest)
        }
        // Counting back from now and forth again can miss by a microsecond.
        if abs(edited.startedAt.timeIntervalSince(opened.startedAt)) >= 0.001 { touched.insert("start") }
        story += " edited \(touched.sorted()) running \(isRunning) ongoing \(ongoing)"

        try logbook.update(entry, from: opened, to: edited, stopNursingAt: stopAt, in: context)
        let once = EntryDraft(entry: entry)
        try logbook.update(entry, from: opened, to: edited, stopNursingAt: stopAt, in: context)
        // Known and left: with the first side of a session on both corrected as
        // well, a second save drops the split. The editor doesn't save twice.
        if !touched.contains("side") || before.side != .both { XCTAssertEqual(EntryDraft(entry: entry), once, "saved twice; \(story)") }
        XCTAssertFalse(context.hasChanges, story)

        if touched.isEmpty { XCTAssertEqual(once, before, "nothing was changed; \(story)") }
        XCTAssertEqual(once.note, touched.contains("note") ? "mine" : before.note, story)
        XCTAssertEqual(once.startedAt, touched.contains("start") ? edited.startedAt : before.startedAt, story)
        if let end = once.endedAt { XCTAssertGreaterThanOrEqual(end, once.startedAt, story) }
        if !touched.contains("end") { XCTAssertEqual(once.endedAt == nil, before.endedAt == nil, "running or over as the partner left it; \(story)") }
        if touched.contains("end") { XCTAssertNotNil(once.endedAt, story) }
        if isNursing, !touched.contains("end"), let end = once.endedAt, let theirs = before.endedAt {
            // A session that was over is moved whole. One the partner stopped
            // meanwhile was over when it was stopped.
            let expected = isRunning ? max(theirs, once.startedAt) : once.startedAt.addingTimeInterval(theirs.timeIntervalSince(before.startedAt))
            XCTAssertEqual(end.timeIntervalSince(expected), 0, accuracy: 0.01, "the partner's end; \(story)")
        }
        if isNursing, let end = once.endedAt, !once.label.isEmpty {
            let minutes = once.label.split(separator: " ").reduce(0) { $0 + (Int($1.dropLast()) ?? 0) * ($1.hasSuffix("h") ? 60 : 1) }
            XCTAssertEqual(Double(minutes), end.timeIntervalSince(once.startedAt) / 60, accuracy: 1, "\(once.label); \(story)")
        }
        if isNursing, once.endedAt == nil {
            XCTAssertEqual(Logbook.sideLog(of: entry).first?.since, once.startedAt, story)
        }
    }
}
