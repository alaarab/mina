import CoreData
import Foundation

/// Asked before a file goes into the log of somebody it doesn't name. On a new
/// phone with one twin added so far, the other's file would go in without a
/// word, and two logs run together can't be told apart again.
struct ImportQuestion {
    let file: Backup.File
    let title: String
    let text: String

    /// Nil when there is nothing to ask: the file has this log's name or some of
    /// its entries, so she was renamed since. `Backup.add` refuses the file of
    /// another baby on this phone by itself.
    init?(_ file: Backup.File, into baby: Baby, in context: NSManagedObjectContext) throws {
        func isNamed(_ candidate: Baby) -> Bool { candidate.displayName.caseInsensitiveCompare(file.babyName) == .orderedSame }
        guard !file.entries.isEmpty, try !context.fetch(Baby.request()).contains(where: isNamed) else { return nil }
        let known = try Logbook.shared.entryIDs(for: baby, in: context)
        guard !file.entries.contains(where: { known.contains($0.id) }) else { return nil }
        self.file = file
        title = "Import \(file.babyName)'s file into \(baby.displayName)'s log?"
        text = "The file is a log for \(file.babyName), with \(Format.count(file.entries.count, "entry", "entries")). Only import it if both names are for the same child: the two can't be separated again.\n\n"
            + "For another child, cancel, tap “Add another baby” at the top of Settings, and import the file there."
    }
}
