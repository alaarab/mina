import CoreData
import Foundation

/// Asked before a file goes into the log of somebody it doesn't name. On a new
/// phone with one twin added so far, the other's file would go in without a
/// word, and two logs run together can't be told apart again. Asked as well while
/// iCloud may be bringing the same entries: see `OwnLog.mayStillCome`.
struct ImportQuestion {
    let file: Backup.File
    let title: String
    let text: String

    /// Nil when there is nothing to ask. A file with this log's name or some of
    /// its entries is hers: she was renamed since. `Backup.add` refuses the file
    /// of another baby on this phone by itself.
    init?(_ file: Backup.File, into baby: Baby, in context: NSManagedObjectContext, isArriving: Bool = false) throws {
        func isNamed(_ candidate: Baby) -> Bool { candidate.displayName.caseInsensitiveCompare(file.babyName) == .orderedSame }
        let isNamedHere = try context.fetch(Baby.request()).contains(where: isNamed)
        guard !file.entries.isEmpty, isNamed(baby) || !isNamedHere else { return nil }
        let known = try Logbook.shared.entryIDs(for: baby, in: context)
        self.file = file
        guard !isNamedHere, !file.entries.contains(where: { known.contains($0.id) }) else {
            guard isArriving, file.entries.contains(where: { !known.contains($0.id) }) else { return nil }
            title = "Import before iCloud is done?"
            text = OwnLog.mayComeTwice
            return
        }
        title = "Import \(file.babyName)'s file into \(baby.displayName)'s log?"
        text = "The file is a log for \(file.babyName), with \(Format.count(file.entries.count, "entry", "entries")). Only import it if both names are for the same child: the two can't be separated again.\n\n"
            + "For another child, cancel, tap “Add another baby” at the top of Settings, and import the file there."
            + (isArriving ? "\n\n\(OwnLog.mayComeTwice)" : "")
    }
}
