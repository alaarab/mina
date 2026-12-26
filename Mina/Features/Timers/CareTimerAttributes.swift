import ActivityKit
import CoreData
import Foundation

/// Shared by the app that starts the activity and the widget extension that
/// draws it. All changing values live in `ContentState`.
struct CareTimerAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var startedAt: Date
        /// For nursing the side she is on, by its title.
        var detail: String
        // The rest is newer than 1.1.1. An activity goes on over an update of Mina,
        // and one without these must still be readable, so they stay optional.
        /// "Nursing stopped · 14m", once the timer was ended from here.
        var logged: String?
        /// Why the last tap here wasn't saved.
        var problem: String?
        var babyName: String?

        /// The other side, for "Switch side" to ask for.
        var nextSide: NursingSide? {
            switch detail {
            case NursingSide.left.title: return .right
            case NursingSide.right.title: return .left
            default: return nil
            }
        }
    }

    let entryID: UUID
    let babyName: String
    /// `EntryKind.rawValue`; kept as a string so the activity payload stays
    /// independent of Core Data.
    let kind: String
}

extension LogEntry {
    /// "Nurse" and "Done" within a minute. Some parents log a feed like that, and some
    /// never meant to start the timer. By the clock and not by its length: one left on
    /// for a day is ended where it began.
    func isStoppedAtOnce(now: Date = .now) -> Bool {
        guard kind == .nursing, endedAt != nil, let start = startedAt else { return false }
        return now.timeIntervalSince(start) < 60
    }
}

/// The buttons on a timer's Live Activity. They go through `Logbook` as Today's do.
enum TimerTap {
    /// What the activity has to say about a tap. Nothing, while the timer goes on.
    struct Answer: Equatable {
        /// What was logged, and the line under it.
        var logged: String?
        var detail = ""
        var problem: String?
        var at = Date.now
        /// It has been up in the Dynamic Island, which drops an activity as it ends.
        var isRead = false

        static let shownFor: TimeInterval = 60
    }

    /// Asks for a side, as the switches in Control Center ask for a state: the
    /// second half of a double tap asks for the one she is on already.
    static func switchSide(_ timer: UUID, to side: NursingSide?, logbook: Logbook = .shared, now: Date = .now) -> Answer {
        answer(timer, logbook, now) { entry, baby, context in
            guard entry.isOngoingNursing else { return logged(entry, now) }
            guard let running = logbook.ongoingNursing(for: baby, in: context) else { return logged(try endLeftover(entry, logbook, now, context), now) }
            if side == nil || ControlState.currentSide(of: running) != side { try logbook.switchNursingSide(running, at: now, in: context) }
            return Answer(at: now)
        }
    }

    /// "Done" and "Woke up", for what is running now, whichever phone started it, as
    /// Today's and the widget's buttons. One that has ended by now stays as it is.
    static func end(_ timer: UUID, logbook: Logbook = .shared, now: Date = .now) -> Answer {
        answer(timer, logbook, now) { entry, baby, context in
            if entry.kind == .sleep { return logged(try logbook.endSleep(for: baby, at: now, in: context) ?? entry, now) }
            guard entry.isOngoingNursing else { return logged(entry, now) }
            guard let running = logbook.ongoingNursing(for: baby, in: context) else { return logged(try endLeftover(entry, logbook, now, context), now) }
            return logged(try logbook.endNursing(running, at: now, in: context), now)
        }
    }

    /// Both parents timed one feed, and the other phone has stopped the later timer. This
    /// one was over when that began: ended now, it added the time since to the feed.
    private static func endLeftover(_ entry: LogEntry, _ logbook: Logbook, _ now: Date, _ context: NSManagedObjectContext) throws -> LogEntry {
        try logbook.endNursing(entry, at: entry.openTimer(now: now)?.end ?? now, in: context)
    }

    private static func answer(_ timer: UUID, _ logbook: Logbook, _ now: Date, _ work: (LogEntry, Baby, NSManagedObjectContext) throws -> Answer) -> Answer {
        let context = logbook.persistence.container.viewContext
        return context.performAndWait {
            do {
                let request = LogEntry.request()
                request.predicate = NSPredicate(format: "id IN %@", [timer])
                request.fetchLimit = 1
                guard let entry = try context.fetch(request).first, let baby = entry.baby else {
                    // Its log may only be closed.
                    guard logbook.persistence.loadError == nil else { throw LogbookError.notSetUp }
                    return Answer(logged: "This timer was deleted", at: now)
                }
                return try work(entry, baby, context)
            } catch {
                NSLog("timer tap: \(error)")
                return Answer(problem: WidgetTap.words(for: error), at: now)
            }
        }
    }

    /// In the words of Today's message.
    private static func logged(_ entry: LogEntry, _ now: Date) -> Answer {
        let length = Format.duration(entry.duration(now: now) ?? 0)
        guard entry.kind == .sleep else {
            return Answer(logged: "Nursing stopped · \(length)", detail: entry.isStoppedAtOnce(now: now) ? "Counts as a feed. If not, delete it in Mina." : entry.label ?? "", at: now)
        }
        guard let start = entry.startedAt, let end = entry.endedAt else { return Answer(logged: "Woke up", at: now) }
        return Answer(logged: "Woke up · slept \(length)", detail: "\(Format.time(start)) to \(Format.time(end))", at: now)
    }
}
