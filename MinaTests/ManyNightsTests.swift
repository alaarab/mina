import XCTest
@testable import Mina

/// Nights that nobody thought of: both phones, and what parents and iCloud do to
/// them in any order. One rule holds for all of them. A feed that comes due, and
/// that at least one phone knows of, rings on at least one phone, and on neither
/// phone twice. What is allowed to break it is in `silence` and `ringsAgain`,
/// each with its reason.
///
/// The same nights are played every time. A failure prints its night: put that
/// number alone in `nights`, as [417], to play it again.
@MainActor
final class ManyNightsTests: XCTestCase {
    /// The last four are for what goes wrong in one night out of a thousand: each
    /// broke the rule before the plan was mended, or does without a part of it.
    private let nights = Array<UInt64>(0..<146) + [894, 1_232, 1_399, 1_449]

    private var phones: [SimulatedPhone] = []
    private var before: [String: Any] = [:]

    override func setUp() async throws {
        before = SimulatedPhone.settings()
        phones = [try SimulatedPhone("Sam"), try SimulatedPhone("Kim")]
    }

    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        phones = []
    }

    func testEveryDueFeedRingsSomewhereAndNowhereTwice() async throws { try await check(nights) }

    /// The nights above start out from numbers so close together that many of them
    /// are alike. These have nothing to do with each other.
    func testSoDoesItOnNightsThatHaveNothingInCommon() async throws { try await check(Array(0..<300), apart: true) }

    private func check(_ nights: [UInt64], apart: Bool = false) async throws {
        for number in nights {
            let night = Night(number, apart: apart)
            try await play(night)
            for problem in [silence(night), ringsAgain(night, 0), ringsAgain(night, 1)].compactMap({ $0 }) {
                XCTFail("Night \(number): \(problem)\n\(night.diary.map { $0() }.joined(separator: "\n"))")
            }
        }
    }

    // MARK: A night

    private enum Event { case imOn, handOff, correct(by: Int), logAsWell(Int), feed, pause, resume, wakeUp }

    /// Minutes count from midnight.
    private final class Night {
        let scheduled: Bool, kinds: [SimulatedPhone.Kind]
        let logger: Int, fed: Int, logged: Int
        private(set) var events: [Int: [(phone: Int, what: Event)]] = [:]
        private var random: UInt64

        // What came of it.
        /// In words only when it is printed: writing out times is slow.
        var diary: [() -> String] = []
        /// When she was due, by each time the feed has had, and when that was logged.
        var dues: [(at: Int, logged: Int)]
        var firstDue: Int { dues.map(\.at).min()! }
        /// When each parent showed to be up, by a tap or by a ring.
        var up: [(phone: Int, at: Int)] = []
        /// When each parent handed off, and no longer was on.
        var backToBed: [(phone: Int, at: Int)] = []
        /// When each phone learned that who's on had changed.
        var changedHands: [(phone: Int, at: Int)] = []
        var pauses: [(phone: Int, from: Int, to: Int)] = []
        /// "I'm on" tapped when the feed had been logged, but not heard of there.
        var tookOverUnaware: Set<Int> = []
        var lastHandOff: Int?
        var fedAgain: Int?

        init(_ number: UInt64, apart: Bool) {
            random = number &* 0x9E37_79B9_7F4A_7C15
            if apart {
                random = (number &+ 1) &* 0xD134_2543_DE82_EF95
                random ^= random >> 29
                _ = Self.next(&random)
                random = Self.next(&random)
            }
            func pick<T>(_ from: [T], _ random: inout UInt64) -> T { from[Int(Self.next(&random) % UInt64(from.count))] }
            scheduled = pick([true, true, false], &random)
            kinds = [pick([.alarm, .alarm, .reminder], &random), pick([.alarm, .alarm, .reminder], &random)]
            logger = pick([0, 1], &random)
            // Mostly due around the handover, or well into Kim's shift.
            fed = pick([-70, -63, -63, -57, -57, 30, 125, 125], &random)
            logged = fed + pick([5, 10, 10, 10, 40, 170, 185, 200], &random)
            dues = [(fed + 180, logged)]
            let around = Array(fed + 170..<fed + 240), whole = Array(fed - 20..<fed + 270)
            if pick([true, true, false], &random) {
                // One parent takes the night, and at some point has had enough.
                let parent = pick([0, 1], &random), on = pick(whole, &random)
                events[on, default: []].append((parent, .imOn))
                events[max(on + 1, pick(around, &random)), default: []].append((parent, .handOff))
            }
            let whats: [Event] = [.imOn, .handOff, .handOff, .wakeUp, .feed, .pause, .resume, .logAsWell(3), .logAsWell(3), .logAsWell(3), .logAsWell(-6),
                                  .correct(by: 6), .correct(by: 6), .correct(by: 6), .correct(by: -6), .correct(by: -6), .correct(by: -25), .correct(by: 60)]
            for _ in 0..<pick([0, 1, 2, 3, 4], &random) {
                events[pick(pick([around, around, whole], &random), &random), default: []].append((pick([0, 1], &random), pick(whats, &random)))
            }
        }

        /// SplitMix64: the same on every machine and in every version of Swift.
        private static func next(_ state: inout UInt64) -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        func pick<T>(_ from: [T]) -> T { from[Int(Self.next(&random) % UInt64(from.count))] }
    }

    private nonisolated func date(_ minute: Int) -> Date {
        Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000)).addingTimeInterval(Double(minute) * 60)
    }

    private func play(_ night: Night) async throws {
        let phones = self.phones, date = self.date
        try SimulatedPhone.startTheNight(phones[0], phones[1], kinds: night.kinds, scheduled: night.scheduled, evening: date(night.fed - 180))
        func note(_ minute: Int, _ text: @escaping @autoclosure () -> String) { night.diary.append { "\(Format.time(date(minute))) \(text())" } }
        night.diary.append { "\(night.scheduled ? "Sam is on until 2, Kim until 7" : "no schedule"); Sam has the \(night.kinds[0]), Kim the \(night.kinds[1])" }
        var feed = UUID()
        var deliveries: [Int: [Int]] = [:], answers: [Int: [(phone: Int, snooze: Bool)]] = [:]
        var counted = [0, 0], countedSnoozes = [0, 0]

        for minute in (night.fed - 20)...(night.fed + 330) {
            let now = date(minute)
            // What goes off, and what is done about it.
            for (index, phone) in phones.enumerated() {
                phone.pass(now)
                let isNew = phone.rang.count > counted[index]
                if isNew || phone.rangAfterSnooze.count > countedSnoozes[index] {
                    if minute >= night.logged { night.up.append((index, minute)) }
                    note(minute, "\(phone.name)'s phone rings\(isNew ? "" : " after a snooze")")
                    (counted[index], countedSnoozes[index]) = (phone.rang.count, phone.rangAfterSnooze.count)
                    if phone.kind == .alarm {
                        let answer = night.pick([(1, false), (1, false), (6, false), (1, true)])
                        answers[minute + answer.0, default: []].append((index, answer.1))
                    }
                }
            }
            for (index, snooze) in answers[minute] ?? [] where phones[index].isRinging {
                note(minute, "\(phones[index].name) \(snooze ? "snoozes" : "stops") it")
                if minute >= night.logged { night.up.append((index, minute)) }
                if snooze { phones[index].snooze(now) } else { try await phones[index].stop(now) }
            }
            // What the parents do. iCloud takes its time to pass it on, or doesn't.
            var changed: [Int] = []
            if minute == night.logged {
                feed = try await phones[night.logger].bottle(date(night.fed), at: now)
                note(minute, "\(phones[night.logger].name) logs a bottle at \(Format.time(date(night.fed)))")
                night.up.append((night.logger, minute))
                changed.append(night.logger)
            }
            for (index, what) in night.events[minute] ?? [] {
                let phone = phones[index], known = minute >= night.logged ? try phone.time(of: feed) : nil
                switch what {
                case .imOn:
                    guard await !phone.use({ Shifts.tookOver(phone.baby) }) else { continue }
                    try await phone.takeOver(now)
                    note(minute, "\(phone.name) taps I'm on")
                    if minute >= night.logged, known == nil { night.tookOverUnaware.insert(index) }
                    night.up.append((index, minute))
                    night.changedHands.append((index, minute))
                case .handOff:
                    guard await phone.use({ Shifts.tookOver(phone.baby) }) else { continue }
                    try await phone.handOff(now)
                    note(minute, "\(phone.name) taps Hand off")
                    // With a schedule it can still be their turn.
                    if await phone.use({ Shifts.onDutyName(for: phone.baby, at: now) != phone.name }) { night.backToBed.append((index, minute)) }
                    night.changedHands.append((index, minute))
                    night.lastHandOff = minute
                case .correct(let by):
                    guard let known, night.fedAgain == nil, known.addingTimeInterval(Double(by) * 60) < now,
                          known.addingTimeInterval(Double(by) * 60) <= date(night.fed + 90) else { continue }
                    try await phone.correct(feed, to: known.addingTimeInterval(Double(by) * 60), at: now)
                    note(minute, "\(phone.name) corrects the bottle to \(Format.time(known.addingTimeInterval(Double(by) * 60)))")
                    night.dues.append((Int(known.timeIntervalSince(date(0)) / 60) + by + 180, minute))
                case .logAsWell(let by):
                    // Further from what is logged, it would be another feed.
                    let times = try phones.compactMap { try $0.time(of: feed) }
                    guard index != night.logger, minute >= night.logged, night.fedAgain == nil,
                          times.allSatisfy({ abs($0.timeIntervalSince(date(night.fed + by))) < 20 * 60 }) else { continue }
                    try await phone.bottle(date(night.fed + by), at: now)
                    note(minute, "\(phone.name) logs that bottle too, at \(Format.time(date(night.fed + by)))")
                    night.dues.append((night.fed + by + 180, minute))
                    night.up.append((index, minute))
                case .feed:
                    guard minute > max(night.logged, night.fed + 120), night.fedAgain == nil else { continue }
                    try await phone.bottle(now, at: now)
                    note(minute, "\(phone.name) feeds her")
                    night.fedAgain = minute
                case .pause:
                    try await phone.pause(until: date(minute + 60), at: now)
                    note(minute, "\(phone.name) pauses alerts for an hour")
                    night.pauses.append((index, minute, minute + 60))
                    continue
                case .resume:
                    guard let last = night.pauses.lastIndex(where: { $0.phone == index && $0.to > minute }) else { continue }
                    try await phone.pause(until: nil, at: now)
                    note(minute, "\(phone.name) ends the pause")
                    night.pauses[last].to = minute
                    continue
                case .wakeUp:
                    try await phone.refresh(now)
                    continue
                }
                changed.append(index)
            }
            for index in changed {
                guard let delay = night.pick([1, 1, 1, 6, 40, 90, nil, nil]) else { continue }
                deliveries[minute + delay, default: []].append(index)
            }
            for from in deliveries[minute] ?? [] {
                let to = 1 - from, shifts = phones[to].shiftsChanged
                try await phones[to].hears(from: phones[from], at: now)
                note(minute, "iCloud tells \(phones[to].name)'s phone")
                if phones[to].shiftsChanged > shifts { night.changedHands.append((to, minute)) }
            }
        }
    }

    // MARK: The rule

    /// Why nobody was up for her, or nil if somebody was or it is allowed.
    private func silence(_ night: Night) -> String? {
        let due = night.dues.map(\.at).max()!
        // Allowed: an alarm that was stopped isn't set again, though no feed was
        // logged. Whoever stopped it is up with her, until they tap "Hand off". In
        // their own block even that changes nothing: they are still on.
        let awake = night.up.filter { up in up.at >= night.firstDue && !night.backToBed.contains { $0.phone == up.phone && $0.at > up.at } }
        let latest = max(due, night.lastHandOff ?? due) + 30 + 3
        if awake.contains(where: { $0.at <= latest }) || night.fedAgain.map({ $0 <= latest }) ?? false { return nil }

        // Allowed: she was due over an hour before the hand-off. Somebody has been
        // up with her since, and a ring that late is more often for a feed that
        // nobody logged.
        if let handedOff = night.lastHandOff, handedOff > night.firstDue + 60 { return nil }
        // Allowed: a phone whose parent silenced it stays silent, and the other
        // one isn't told.
        if night.pauses.contains(where: { $0.from <= latest && $0.to >= night.firstDue }) { return nil }
        // Allowed: "I'm on" was tapped on a phone that hadn't heard of the feed.
        // The other can't tell, and lets the parent who has the phone in hand
        // take care of her.
        if !night.tookOverUnaware.isEmpty { return nil }
        return "nobody was woken by \(Format.time(date(latest))) for a feed due at \(Format.time(date(due)))"
    }

    /// Why a phone rang twice, or nil if it didn't or it is allowed. A snoozed
    /// alarm that rings again is still the same one.
    private func ringsAgain(_ night: Night, _ index: Int) -> String? {
        let rang = phones[index].rang.map { Int($0.timeIntervalSince(date(0)) / 60) }.filter { $0 >= night.firstDue && $0 < night.fedAgain.map { $0 + 180 } ?? .max }.sorted()
        for (first, second) in zip(rang, rang.dropFirst()) {
            // Allowed: "I'm on" or "Hand off" came in between. The feed is another
            // parent's now, and this phone backs that one up, or it is theirs again.
            if night.changedHands.contains(where: { $0.phone == index && $0.at >= first && $0.at <= second }) { continue }
            // Allowed: it was corrected by twenty minutes or more, and she wasn't due
            // yet the first time.
            if night.dues.contains(where: { due in due.at > first && due.logged <= second && night.dues.contains { $0.at <= due.at - 20 } }) { continue }
            return "\(phones[index].name)'s phone rang at \(Format.time(date(first))) and again at \(Format.time(date(second)))"
        }
        return nil
    }
}
