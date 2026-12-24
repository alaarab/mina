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

extension MergeOffer {
    /// Merges, with a backup of the parent's own log right before it goes. If
    /// their partner's phone merged as well before the two heard from each
    /// other, each has deleted the log the other moved to, and these backups are
    /// how both get theirs back. Without one, the log stays.
    ///
    /// Never one of the shared log: that would keep the partner's entries on
    /// this phone after they stop sharing.
    @discardableResult
    func merge(in context: NSManagedObjectContext, logbook: Logbook = .shared, backups: AutoBackup = AutoBackup()) throws -> Int {
        // Said before anything is moved, if it is clear by then.
        let count = try context.count(for: LogEntry.request(for: local, from: .distantPast))
        if count > 0, backups.freeSpace(backups.root) < AutoBackup.roomForTheLog { throw NotBackedUp(cause: CocoaError(.fileWriteOutOfSpace)) }
        return try logbook.merge(local, into: shared, in: context) { log in
            do { try backups.save(log, in: context, isLast: true) } catch { throw NotBackedUp(cause: error) }
        }
    }
}
