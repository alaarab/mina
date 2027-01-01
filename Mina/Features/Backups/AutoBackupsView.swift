import CoreData
import SwiftUI
import UIKit

/// The copies Mina made by itself, and the way back to one. Opened from
/// Settings, under "Backups of the log".
struct AutoBackupsView: View {
    @ObservedObject var baby: Baby
    @State private var copies: [AutoBackup.Copy]?
    @State private var others: [LostLog] = []
    @State private var problem: String?
    @State private var inLog: Int?
    @State private var found: Found?
    @State private var working = false
    @State private var status: Status?
    @State private var confirmDelete = false
    @State private var error: String?
    @EnvironmentObject private var sync: SyncMonitor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// What putting a backup back would add, shown before anything is.
    private struct Found {
        let copy: AutoBackup.Copy
        let question: String
        let count: Int
        /// Whose log is no longer here, and can be one of its own again.
        var log: LostLog?
        var canAdd = true
    }

    /// What became of the copy that was tapped. Shown in its own row: the list
    /// is taller than the screen, and a line at either end of it goes unseen.
    private struct Status {
        let copy: URL
        let text: String
        var failed = false
    }

    var body: some View {
        Form {
            if !(copies ?? []).isEmpty || !others.isEmpty {
                Section {
                    Text("Lost something from the log? Tap the newest backup from before it happened. You'll see what would come back before anything changes.")
                    if let inLog {
                        line("In the log now", Format.count(inLog, "entry", "entries")).accessibilityElement(children: .combine)
                    }
                }
            }
            Section {
                if copies == nil { ProgressView().accessibilityLabel("Looking for backups") }
                if let copies, copies.isEmpty {
                    Text(PersistenceController.shared.isShared(baby)
                        ? "This log was shared with you. Its backups are on the phone of the parent who shared it. To put something back, open this page there."
                        : "No backups yet. Mina makes one a day, soon after you open it.").foregroundStyle(MinaTheme.textSecondary)
                }
                ForEach(copies ?? []) { row($0) }
                if let problem { Text(problem).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary) }
            } header: {
                Text("\(baby.displayName)'s log")
            } footer: {
                Text("Putting entries back only adds the ones that are missing. It doesn't undo edits or remove anything.\n\nMina keeps the last seven backups and one a week for four more weeks. They are only on this phone: if it's lost or Mina is deleted, they are gone too. For that, export a file and keep it somewhere else.")
            }
            ForEach(others) { log in
                Section {
                    ForEach(AutoBackup().copies(of: log.id)) { row($0, of: log) }
                } header: {
                    Text("\(log.name)'s log, no longer on this phone")
                } footer: {
                    if log == others.last {
                        Text("These stay until you delete them. Right before Mina removes a log, because you asked it to or merged it into another, it makes a last backup.")
                    }
                }
            }
            if !(copies ?? []).isEmpty || !others.isEmpty {
                Section {
                    Button("Delete all automatic backups", role: .destructive) { confirmDelete = true }
                        .confirmationDialog("Delete the automatic backups of every baby on this phone?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) {
                                do { try AutoBackup().deleteAll(); status = nil } catch { self.error = error.localizedDescription }
                                Task { await load() }
                            }
                        } message: {
                            Text("The log and any files you exported stay. Entries that are missing from the log can't be put back after this.")
                        }
                } footer: {
                    Text("Entries and photos you delete from the log stay in these backups for some weeks. This removes them now.")
                }
            }
        }
        .navigationTitle("Automatic backups")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .readableWidth()
        .minaCanvas()
        .disabled(working)
        .onAppear { AutoBackup.isOnScreen = true }
        .onDisappear { AutoBackup.isOnScreen = false }
        .task { await load() }
        .alert("Put these back?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), presenting: found) { found in
            if let log = found.log {
                Button("Put back as a log of its own") { putBack(log) }
                if found.canAdd { Button("Add to \(baby.displayName)'s log") { restore(found.copy) } }
            } else {
                Button("Put back \(Format.count(found.count, "entry", "entries"))") { restore(found.copy) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { found in
            Text(found.question)
        }
        .errorAlert($error, title: "Couldn't delete the backups")
    }

    private func row(_ copy: AutoBackup.Copy, of log: LostLog? = nil) -> some View {
        Button { if let log { look(in: copy, of: log) } else { look(in: copy) } } label: {
            VStack(alignment: .leading, spacing: 6) {
                line(copy.date.formatted(date: .abbreviated, time: .shortened), Format.count(copy.entries, "entry", "entries"))
                if let status, status.copy == copy.id {
                    HStack(spacing: 10) {
                        if working { ProgressView() }
                        if status.failed { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(MinaTheme.danger).accessibilityHidden(true) }
                        Text(status.text).font(.mina(.subheadline)).foregroundStyle(MinaTheme.text)
                    }
                }
            }
            .multilineTextAlignment(.leading)
        }
        .accessibilityHint("Shows what it has that the log doesn't")
    }

    /// Side by side, or one above the other once the text is large.
    @ViewBuilder private func line(_ label: String, _ value: String) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).foregroundStyle(MinaTheme.text)
                Text(value).foregroundStyle(MinaTheme.textSecondary)
            }
        } else {
            HStack(spacing: 12) {
                Text(label).foregroundStyle(MinaTheme.text)
                Spacer(minLength: 0)
                Text(value).foregroundStyle(MinaTheme.textSecondary)
            }
        }
    }

    @MainActor private func load() async {
        let log = PersistenceController.shared.loadError != nil ? nil : try? await Logbook.shared.perform(babyID: baby.id) { context, baby in
            let entries = LogEntry.request()
            entries.predicate = NSPredicate(format: "baby == %@", baby)
            let babies = Set(try context.fetch(Baby.request()).compactMap(\.id))
            return (others: AutoBackup().lostLogs(notOf: babies), entries: try context.count(for: entries))
        }
        copies = baby.id.map(AutoBackup().copies(of:)) ?? []
        problem = PersistenceController.shared.isShared(baby) ? nil
            : AutoBackup().shortage ?? baby.id.flatMap { AutoBackup().failingSince($0) }.map(AutoBackupWords.failing)
        // A log that couldn't be opened is not a log that is gone.
        others = log?.others ?? []
        inLog = log?.entries
    }

    private func look(in copy: AutoBackup.Copy) {
        run(copy, "Reading the backup…") { try await findMissing(in: copy) }
    }

    private func findMissing(in copy: AutoBackup.Copy) async throws -> String? {
        let file = try await Logbook.shared.perform(babyID: baby.id) { context, baby in try AutoBackup().missing(from: copy, in: baby, context: context) }
        let isArriving = OwnLog.mayStillCome(sync.accountStatus) && !PersistenceController.shared.isShared(baby)
        guard let question = AutoBackupWords.question(file, for: baby.displayName, isArriving: isArriving) else { return file.differences == 0 ? AutoBackupWords.nothingMissing : Backup.differenceText(file.differences) }
        found = Found(copy: copy, question: question, count: file.entries.count)
        return nil
    }

    /// Its entries can be in a log that is here: it was merged into that one, or
    /// put back. Then it is about what is missing there, like any other backup.
    private func look(in copy: AutoBackup.Copy, of log: LostLog) {
        run(copy, "Reading the backup…") {
            let (home, hasShifts) = try await Logbook.shared.perform(babyID: baby.id) { context, _ in
                (try AutoBackup().home(of: copy, in: context).map { (id: $0.id, name: $0.displayName) }, AutoBackup().hasShifts(copy))
            }
            if let home {
                guard home.id == baby.id else { throw LogIsHere(name: home.name) }
                return try await findMissing(in: copy)
            }
            let tapped = LostLog(id: log.id, name: log.name, birthDate: log.birthDate, copy: copy, hasShifts: hasShifts), canAdd = !RemovedLogs.contains(log.id)
            let question = LostLogWords.question(tapped, besides: baby.displayName, canAdd: canAdd, isArriving: OwnLog.mayStillCome(sync.accountStatus))
            found = Found(copy: copy, question: question, count: copy.entries, log: tapped, canAdd: canAdd)
            return nil
        }
    }

    /// Mina goes over to her log, and this page closes with the one it was opened from.
    private func putBack(_ log: LostLog) {
        run(log.copy, "Putting \(log.name)'s log back…") {
            let notice = try await Logbook.shared.perform(babyID: baby.id) { context, _ in try AutoBackup().putBack([log], besideOthers: true, in: context) }
            PutBackNotice.shared.text = notice ?? LostLogWords.back(log)
            return nil
        }
    }

    private func restore(_ copy: AutoBackup.Copy) {
        run(copy, "Putting the entries back…") {
            let message = try await Logbook.shared.perform(babyID: baby.id) { context, baby in
                var differences = 0
                let result = try AutoBackup().restore(copy, to: baby, in: context) { differences = $0 }
                return AutoBackupWords.putBack(result.entries, lostPictures: result.lostPictures)
                    + (differences == 0 ? "" : " " + Backup.differenceText(differences))
            }
            await load()
            return message
        }
    }

    /// Files are read away from the main thread, one at a time. What `work`
    /// returns, or how it failed, is left in the copy's row and read out.
    private func run(_ copy: AutoBackup.Copy, _ doing: String, _ work: @escaping @MainActor () async throws -> String?) {
        guard !working else { return }
        working = true
        status = Status(copy: copy.id, text: doing)
        Task { @MainActor in
            do {
                status = try await work().map { Status(copy: copy.id, text: $0) }
            } catch {
                await load()   // Some of it can be back.
                status = Status(copy: copy.id, text: AutoBackupWords.failure(error), failed: true)
            }
            working = false
            if let status { UIAccessibility.post(notification: .announcement, argument: status.text) }
        }
    }
}

/// What the screen above says, where a test can read it.
enum AutoBackupWords {
    static let nothingMissing = "The log already has everything in this backup. If something is missing, try an older one."

    /// Nil when the copy has nothing the log doesn't.
    static func question(_ missing: Backup.File, for name: String, isArriving: Bool = false) -> String? {
        let dates = missing.entries.map(\.startedAt)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        let from = first.formatted(date: .abbreviated, time: .omitted), to = last.formatted(date: .abbreviated, time: .omitted)
        let count = Format.count(missing.entries.count, "entry", "entries")
        return "This backup of \(missing.babyName)'s log has \(count) that the log doesn't, from \(from == to ? from : "\(from) to \(to)"). Entries deleted on purpose come back too."
            // A copy of a log that is gone goes into the one that is open.
            + (missing.babyName == name ? "" : "\n\nThey would go into \(name)'s log.")
            + (isArriving ? "\n\n\(OwnLog.mayComeTwice)" : "")
    }

    static func putBack(_ entries: Int, lostPictures: Int) -> String {
        "Put back \(Format.count(entries, "entry", "entries"))."
            + (lostPictures > 0 ? " \(Format.count(lostPictures, "photo")) could not be put back." : "")
    }

    static func failing(since date: Date) -> String {
        "Backing up hasn't worked since \(date.formatted(date: .abbreviated, time: .omitted)). Mina tries again each day you open it. Until it works, you can export a file in Settings."
    }

    /// No entry is half back: a save that fails is taken back whole.
    static func failure(_ error: Error) -> String {
        if let stopped = error as? Backup.Stopped {
            return "Put back \(Format.count(stopped.added, "entry", "entries")), then it stopped. "
                + (isOutOfSpace(stopped.cause) ? "This phone is out of storage. Free up some space, then tap the backup again for the rest." : "Tap the backup again for the rest.")
        }
        if isOutOfSpace(error) { return "The log hasn't changed. This phone is out of storage. Free up some space, then tap the backup again." }
        if let own = (error as? LocalizedError)?.errorDescription { return "The log hasn't changed. \(own)" }
        return "The log hasn't changed. Mina couldn't use this backup, so try another one. \(error.localizedDescription)"
    }

    /// A file that couldn't be imported or exported.
    static func failure(_ what: String, _ error: Error) -> String {
        if let stopped = error as? Backup.Stopped, isOutOfSpace(stopped.cause) {
            return "\(what): \(Format.count(stopped.added, "entry is", "entries are")) in the log, then this phone ran out of storage. Free up some space, then import the same file again to add the rest."
        }
        return "\(what): " + (isOutOfSpace(error) ? "this phone is out of storage. Free up some space, then try again." : error.localizedDescription)
    }

    /// A full phone, whichever layer noticed. Core Data says only "Cocoa error 13".
    static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == CocoaError.fileWriteOutOfSpace.rawValue { return true }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return true }
        // SQLite's own code for "database or disk is full", as Core Data passes it on.
        if error.userInfo["NSSQLiteErrorDomain"] as? Int == 13 { return true }
        guard let cause = error.userInfo[NSUnderlyingErrorKey] as? Error else { return false }
        return isOutOfSpace(cause)
    }
}
