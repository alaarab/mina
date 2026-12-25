import Combine
import CoreData
import Foundation

/// The entry a parent tapped in the phone's own search. Mina may only be starting
/// for it, and something else may be on screen, so it waits in `RootView`'s line.
///
/// It opens over whatever is there and leaves the child on screen as she is, also
/// when it is her twin's: the sheet says whose it is. The child picked in Mina is the
/// one Siri, the widgets and the watch log for, and having looked something up is no
/// reason for the next bottle to go to the other one.
@MainActor
final class EntryToOpen: ObservableObject {
    static let shared = EntryToOpen()
    @Published private(set) var id: UUID?

    func open(_ id: UUID) { self.id = id }

    /// Seen, or said to be gone. One tapped since then stays.
    func done(_ id: UUID?) { if self.id == id { self.id = nil } }

    /// Mina was left, maybe with something still covering the screen. Hours later, with
    /// that saved, nobody remembers having looked for an entry. One that is open stays so.
    func forget() { id = nil }

    enum Found: Equatable {
        case entry(LogEntry)
        /// Why there is nothing to open.
        case nothing(String)
    }

    /// Looked up when it is about to be shown: it can be deleted while it waits.
    static func find(_ id: UUID, in context: NSManagedObjectContext, logbook: Logbook = .shared, logOpened: Bool) -> Found {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "id IN %@ AND baby != nil", [id])
        let copies = (try? context.fetch(request)) ?? []
        // Whoever kept their own log after joining the partner's can have it in both.
        let shown = logbook.persistence.preferredBaby(from: (try? context.fetch(Baby.request())) ?? [])
        if let entry = copies.first(where: { $0.baby == shown }) ?? copies.first { return .entry(entry) }
        return .nothing(logOpened ? "It was deleted, on this phone or another, or the log it was in is no longer on this phone."
            : "One of the logs on this phone couldn't be opened, and it may be in that one. Mina hasn't deleted anything. Close Mina in the app switcher and open it again.")
    }
}
