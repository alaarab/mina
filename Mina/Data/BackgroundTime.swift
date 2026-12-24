import Foundation

/// Keeps iOS from suspending Mina in the middle of work it was woken for. The
/// partner's feed wakes Mina for a few seconds; suspended before the alarm has
/// moved, the old one rings for a feed she has already had.
///
/// One grant covers a whole burst: it lasts until everything begun has been
/// claimed by a run of the work, and every run has ended. Safe on any thread.
final class BackgroundTime: @unchecked Sendable {
    private let reason: String
    private let lock = NSLock()
    private var isUnclaimed = false
    private var running = 0
    private var grant: DispatchSemaphore?

    init(_ reason: String) { self.reason = reason }

    var isHeld: Bool {
        lock.lock(); defer { lock.unlock() }
        return grant != nil
    }

    /// There is something to do, now or in a moment.
    func begin() {
        lock.lock(); defer { lock.unlock() }
        isUnclaimed = true
        guard grant == nil else { return }
        let grant = DispatchSemaphore(value: 0)
        self.grant = grant
        #if os(iOS)
        // Runs on a queue of its own, and Mina stays awake until it returns.
        // Called a second time, or only once, with `expired` when time is up.
        ProcessInfo.processInfo.performExpiringActivity(withReason: reason) { expired in
            if expired { grant.signal() } else { grant.wait() }
        }
        #endif
    }

    /// A run of the work starts, and takes on everything begun so far.
    func claim() {
        lock.lock(); defer { lock.unlock() }
        isUnclaimed = false
        running += 1
    }

    func end() {
        lock.lock(); defer { lock.unlock() }
        running -= 1
        guard running == 0, !isUnclaimed else { return }
        grant?.signal()
        grant = nil
    }
}
