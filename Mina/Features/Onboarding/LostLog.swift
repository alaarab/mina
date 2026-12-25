import Combine
import CoreData
import Foundation

/// A log that is gone from this phone while its automatic backups are still
/// here, for the first screen to offer. The usual way there: both parents merged
/// their own log into the other's before their phones heard from each other,
/// and each deleted the one the other had moved to.
struct LostLog: Identifiable, Equatable {
    /// The id the log had, which its folder of backups is named after.
    let id: UUID
    let name: String
    let birthDate: Date?
    /// The newest that can be read.
    let copy: AutoBackup.Copy
    var hasShifts = false

    @MainActor static func find() async -> [LostLog] {
        // `-fresh-install` starts beside what the simulator already holds.
        guard Prefs.freshInstall == nil else { return [] }
        // Two busy years are 5 MB to read.
        return await Task.detached(priority: .userInitiated) { offered(AutoBackup().lostLogs()) }.value
    }

    /// One a parent removed isn't lost. It comes back only from the backups screen.
    static func offered(_ logs: [LostLog]) -> [LostLog] { logs.filter { !RemovedLogs.contains($0.id) } }

    static func putBack(_ logs: [LostLog]) async throws -> String? {
        let context = PersistenceController.shared.newBackgroundContext()
        return try await context.perform { try AutoBackup().putBack(logs, in: context) }
    }

    /// Those whose name a newer one has too: most likely the same child, and
    /// two logs for her is what a merge was for.
    static func olderOfTheSameName(_ logs: [LostLog]) -> Set<UUID> {
        var names: Set<String> = []
        return Set(logs.filter { !names.insert($0.name.lowercased()).inserted }.map(\.id))
    }

    // MARK: Whether it may still come by itself

    /// Signed out of iCloud, or on a new sign-in, the first screen comes up
    /// although the log is safe. Put back then, she would have two.
    enum Step: Equatable {
        case checking, signIn
        /// iCloud has brought what it has, and the log wasn't in it.
        case ready
        /// Offline, or iCloud has trouble: only the parent knows.
        case unanswered

        init(isSignedOut: Bool, hasAnswered: Bool, hasWaited: Bool) {
            self = isSignedOut ? .signIn : hasAnswered ? .ready : hasWaited ? .unanswered : .checking
        }
    }

    /// iCloud delivers a long log in pieces, one import right after the other,
    /// so it is done once none has followed for this long.
    static let quiet: Duration = .seconds(10)
    /// Longer than an invite or an import takes on a slow connection.
    static let patience: Duration = .seconds(60)

    /// How the last import of the own and of the shared log went, as
    /// `SyncMonitor.steps` has it. It changes with every import.
    static func imports(_ steps: [String: String]) -> [String?] { [steps["Your log Import"], steps["Shared log Import"]] }

    static func isDone(_ imports: [String?]) -> Bool {
        imports.first??.hasPrefix("ok") == true && !imports.contains { $0?.hasPrefix("running") == true }
    }
}

// MARK: Putting one back

extension AutoBackup {
    /// The newest copy of each log that is no longer here, newest first.
    func lostLogs(notOf babyIDs: Set<UUID> = []) -> [LostLog] {
        var found: [LostLog] = []
        for copy in copies(notOf: babyIDs) {
            guard let id = UUID(uuidString: copy.url.deletingLastPathComponent().lastPathComponent), !found.contains(where: { $0.id == id }),
                  let data = try? Data(contentsOf: copy.url), let file = try? Backup.decode(data) else { continue }
            found.append(LostLog(id: id, name: file.babyName, birthDate: file.birthDate, copy: copy, hasShifts: file.shifts?.isEmpty == false))
        }
        return found
    }

    /// Starts the logs again from their backups. Returns what the parent has to
    /// know if not all of it is back, and throws if nothing is: then there is no
    /// new log either.
    ///
    /// Each gets an id of its own. Should the old log turn up after all, two
    /// with one id couldn't be told apart, and each phone could log to another.
    ///
    /// Known and left: put back on an iPhone and an iPad within the minutes an
    /// upload takes, she has two whole logs, and only the words on the button's
    /// card ask to do it on one. Merging those two by itself could delete the
    /// one that has meanwhile been shared, with the partner on it.
    ///
    /// `besideOthers` is for the backups screen, where there are children already.
    func putBack(_ logs: [LostLog], besideOthers: Bool = false, logbook: Logbook = .shared, in context: NSManagedObjectContext) throws -> String? {
        if besideOthers {
            for log in logs { if let home = try home(of: log.copy, in: context) { throw LogIsHere(name: home.displayName) } }
        } else if try context.count(for: Baby.request()) > 0 {
            return LostLogWords.anotherCameFirst
        }
        guard let store = logbook.persistence.privateStore else { throw OwnLogClosed() }
        var notices: [String] = [], started: UUID?
        for log in logs {
            // Not saved here, but with the first of its entries: whatever goes
            // wrong before that, no empty log stays behind.
            let baby = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: context) as! Baby
            let id = UUID()
            baby.id = id
            baby.name = log.name
            baby.birthDate = log.birthDate
            context.assign(baby, to: store)
            var stopped: Backup.Stopped?
            do {
                // Entries go to the store their baby's id names. A new one names none yet.
                try context.obtainPermanentIDs(for: [baby])
                let back = try restore(log.copy, to: baby, in: context)
                if back.lostPictures > 0 { notices.append(LostLogWords.withoutPictures(back.lostPictures, of: log)) }
            } catch let error as Backup.Stopped {
                stopped = error
            } catch {
                context.rollback()
                guard started != nil else { throw error }
                notices.append(LostLogWords.notBack(log, error))
                break
            }
            if started == nil { started = id; Prefs.selectedBabyID = id }
            logbook.rememberPutBack(of: log.id, as: id)
            // Hers again, so that they thin out like any others, and the rest of
            // one that stopped is found under her name.
            let folder = log.copy.url.deletingLastPathComponent()
            try? FileManager.default.moveItem(at: folder, to: folder.deletingLastPathComponent().appendingPathComponent(id.uuidString, isDirectory: true))
            if let stopped { notices.append(LostLogWords.stopped(stopped, log)) }
        }
        return notices.isEmpty ? nil : notices.joined(separator: "\n\n")
    }
}

extension AutoBackup {
    /// Each copy has the shifts of its day.
    func hasShifts(_ copy: Copy) -> Bool { (try? Backup.decode(Data(contentsOf: copy.url)))?.shifts?.isEmpty == false }

    /// The log here that has entries of this copy: hers was merged into it, or put
    /// back before, perhaps on this parent's iPad. A second one would double them.
    func home(of copy: Copy, in context: NSManagedObjectContext) throws -> Baby? {
        let entries = Set(try Backup.decode(try Data(contentsOf: copy.url)).entries.map(\.id))
        return try context.fetch(Baby.request()).first { try !Logbook.shared.entryIDs(for: $0, in: context).isDisjoint(with: entries) }
    }
}

struct LogIsHere: LocalizedError {
    let name: String

    var errorDescription: String? {
        "Entries of this backup are in \(name)'s log. To add what is missing there, choose \(name) under Settings → Baby, then open this page again."
    }
}

/// Said by `RootView`: once a log is open, the first screen is gone.
@MainActor
final class PutBackNotice: ObservableObject {
    static let shared = PutBackNotice()
    @Published var text: String?
}

// MARK: Words

enum LostLogWords {
    static func title(_ logs: [LostLog]) -> String {
        logs.count == 1 ? "\(logs[0].name)'s log is backed up on this phone" : "\(logs.count) logs are backed up on this phone"
    }

    static func detail(_ log: LostLog) -> String {
        "\(Format.count(log.copy.entries, "entry", "entries")), as of \(log.copy.date.formatted(date: .abbreviated, time: .shortened))"
    }

    static func explanation(_ step: LostLog.Step, hasShifts: Bool) -> String {
        switch step {
        case .checking: return "Looking in iCloud first, in case the log is still there…"
        case .signIn: return "This phone isn't signed in to iCloud. Sign in first, at the top of the phone's own Settings app: the log may come back by itself, and with the backup you'd have it twice."
        case .ready:
            return "Do this on one device only. Your others get the log from iCloud. " + (hasShifts
                ? "Sharing isn't in the backup, so invite whoever had the log again, in Settings. Your old shifts are offered there, under Shifts, once everyone in them has logged something."
                : "Shifts and sharing aren't in the backup, so set those up again in Settings afterwards.")
        case .unanswered: return "iCloud hasn't answered. If the log is still there, it comes back by itself once this phone is online, and with the backup you'd have it twice. If you know it's gone, put the backup back now."
        }
    }

    static func button(_ logs: [LostLog]) -> String {
        logs.count == 1 ? "Put \(logs[0].name)'s log back" : "Put \(logs.count) logs back"
    }

    /// While waiting for the partner's log, which is the one to go on with.
    static let whileJoining = "This phone has a backup of your own log, too. Once the shared log is here, Settings → Automatic backups can add what's missing from it."

    static let anotherCameFirst = "A log arrived by itself first, so the backup wasn't put back. It's still in Settings, under Automatic backups."

    /// `log.copy` is the backup that was tapped, not always the newest.
    static func question(_ log: LostLog, besides shown: String, canAdd: Bool, isArriving: Bool = false) -> String {
        "This backup of \(log.name)'s log has \(Format.count(log.copy.entries, "entry", "entries")). \(log.name) comes back with a log of her own, next to the others here. Do this on one device only. Your others get her from iCloud. \(notInIt(log))"
            + (canAdd ? "\n\nAdd them to \(shown)'s log only if both are the same child: the two can't be separated again." : "")
            + (isArriving ? "\n\n\(OwnLog.mayComeTwice)" : "")
    }

    private static func notInIt(_ log: LostLog) -> String {
        log.hasShifts ? "Goals you changed and sharing aren't in a backup. Her old shifts are offered in Settings, under Shifts, once everyone in them has logged something."
            : "Goals you changed, shifts and sharing aren't in a backup."
    }

    /// All of it is back, and on screen.
    static func back(_ log: LostLog) -> String {
        "\(log.name) is back with \(Format.count(log.copy.entries, "entry", "entries")), and Mina shows her log now. \(notInIt(log)) To go back to another child, open Settings and, under Baby, change “Showing”."
    }

    static func failure(_ error: Error) -> String { "\(reason(error)) The backup is still here, so you can try again." }

    static func withoutPictures(_ count: Int, of log: LostLog) -> String {
        "\(log.name)'s log is back, but \(Format.count(count, "photo")) could not be put back."
    }

    static func stopped(_ stopped: Backup.Stopped, _ log: LostLog) -> String {
        "\(Format.count(stopped.added, "entry", "entries")) of \(log.name)'s log are back, then it stopped. \(reason(stopped.cause)) For the rest, open Settings → Automatic backups and tap the newest one."
    }

    static func notBack(_ log: LostLog, _ error: Error) -> String {
        "\(log.name)'s log isn't back. \(reason(error)) To try again, add \(log.name) at the top of Settings, then open Automatic backups there."
    }

    private static func reason(_ error: Error) -> String {
        AutoBackupWords.isOutOfSpace(error) ? "This phone is out of storage. Free up some space first." : "Mina couldn't use the backup. \(error.localizedDescription)"
    }
}
