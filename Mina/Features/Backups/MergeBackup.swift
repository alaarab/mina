import CloudKit
import CoreData
import Foundation

/// The parent's own log couldn't be backed up, so the merge left it alone.
struct NotBackedUp: LocalizedError {
    let cause: Error

    var errorDescription: String? {
        "Your own log is still here. Before a merge removes it, Mina makes a backup of it, and "
            + (AutoBackupWords.isOutOfSpace(cause)
                ? "this phone is too full for that. Free up some space, then merge again in Settings, under Baby."
                : "that didn't work. Try again in Settings, under Baby. \(cause.localizedDescription)")
    }
}

/// iCloud hasn't brought all of the parent's own log to this phone yet.
struct StillArriving: LocalizedError {
    var errorDescription: String? {
        "Nothing was moved. iCloud is still bringing your own log to this phone, and a merge now would leave out the rest of it. Keep Mina open for a few minutes with the phone online, then merge in Settings, under Baby."
    }
}

/// Nothing this phone adds to the shared log gets out, for as long as nobody
/// makes room. The parent's own log would leave their iCloud, and then be on
/// this phone alone.
struct SharedLogFull: LocalizedError {
    let title: String

    var errorDescription: String? {
        "Nothing was moved. \(title), so your entries would be on this phone only. Once there is room, merge in Settings, under Baby."
    }
}

/// Whether this phone has all of the parent's own log. A new one starts with
/// none of it, and iCloud brings a long one in pieces, one import after the
/// other. `SyncMonitor` tells of each. So does one that signed out of iCloud,
/// which takes the log away, and in again.
enum OwnLog {
    /// The latest since Mina was opened, without an end while it goes on.
    static var latest: (end: Date?, failed: Bool)?

    static func imported(until end: Date?, failed: Bool = false, intoEmptyLog isEmpty: Bool = false, at now: Date = .now) {
        _ = isHere(at: now)   // the one before may have been the last
        if isEmpty, end == nil { Prefs.defaults.set(true, forKey: Prefs.ownLogArrivingKey) }
        latest = (end, failed)
    }

    /// Not while one goes on, or was only just over: an iPad from a drawer lacks
    /// the last few weeks. Without any, what was here at the last launch counts,
    /// because iCloud may not look again for a day.
    static func isHere(at now: Date = .now) -> Bool {
        if let latest {
            guard let end = latest.end, .seconds(now.timeIntervalSince(end)) >= LostLog.quiet else { return false }
            if !latest.failed { Prefs.defaults.removeObject(forKey: Prefs.ownLogArrivingKey) }
        }
        return !Prefs.defaults.bool(forKey: Prefs.ownLogArrivingKey)
    }

    /// Whether what a parent is about to add by hand could come by itself as well.
    /// iCloud doesn't go by the ids, so she would have it twice, on every phone.
    /// A phone without an account waits for nothing.
    static func mayStillCome(_ account: CKAccountStatus, at now: Date = .now) -> Bool {
        account != .noAccount && account != .restricted && !isHere(at: now)
    }

    static let mayComeTwice = "iCloud may still be bringing your own log to this phone. What it brings would then be there twice, so first keep Mina open for a few minutes with the phone online."

    /// Whether this phone also knows who else has the log. A share made on the
    /// iPad comes with an import like the rest, and without one since Mina was
    /// opened, or for a day, this phone can be offline and not have heard.
    static func isInStep(at now: Date = .now) -> Bool {
        guard isHere(at: now), let latest, let end = latest.end, !latest.failed else { return false }
        return now.timeIntervalSince(end) < 86_400
    }
}

extension MergeOffer {
    /// Merges, with a backup of the parent's own log right before it goes. If
    /// their partner's phone merged as well before the two heard from each
    /// other, each has deleted the log the other moved to, and these backups are
    /// how both get theirs back. Without one, the log stays.
    ///
    /// Never one of the shared log: that would keep the partner's entries on
    /// this phone after they stop sharing.
    @discardableResult
    func merge(in context: NSManagedObjectContext, logbook: Logbook = .shared, backups: AutoBackup = AutoBackup(), isHere: Bool? = nil) throws -> Int {
        guard isHere ?? (logbook.persistence.inMemory || OwnLog.isHere()) else { throw StillArriving() }
        // Said before anything is moved, if it is clear by then.
        let count = try Backup.entries(for: local, in: context, beforeRemoval: true).count
        func requireRoom() throws {
            if backups.freeSpace(backups.root) < AutoBackup.roomForTheLog { throw NotBackedUp(cause: CocoaError(.fileWriteOutOfSpace)) }
        }
        if count > 0 { try requireRoom() }
        return try logbook.merge(local, into: shared, in: context, beforeNextPart: requireRoom) { log in
            do { try backups.save(log, in: context, isLast: true) }
            catch let conflict as Backup.ConflictingEntries { throw conflict }
            catch { throw NotBackedUp(cause: error) }
        }
    }
}
