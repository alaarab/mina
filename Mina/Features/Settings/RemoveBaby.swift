import CloudKit
import CoreData
import SwiftUI

/// Takes a child and her log out of Mina: a second "Mina" added by mistake, or
/// one to try things out with. Until now each stayed, with an alarm of her own.
///
/// It goes the way a merge removes the parent's own log, on every device with
/// their Apple Account. So it is only for a log nobody else has, and never for
/// the last child: she can be renamed, and an empty Mina looks like a lost log.
@MainActor
enum RemoveBaby {
    enum Offer: Equatable {
        case yes
        /// The other parent, or somebody invited, would lose it too.
        case shared
        /// iCloud hasn't said whether anybody else has it.
        case notSure
        /// The only child, or the other parent's log, which can be left under Sharing.
        case no
    }

    /// `isInStep` is whether iCloud has told this phone of every share by now.
    static func offer(for baby: Baby, in context: NSManagedObjectContext, persistence: PersistenceController = .shared, isInStep: Bool) -> Offer {
        guard persistence.loadError == nil, !persistence.isShared(baby), ((try? context.count(for: Baby.request())) ?? 0) > 1 else { return .no }
        guard persistence.cloud else { return .yes }
        guard let shares = try? persistence.container.fetchShares(matching: [baby.objectID]) else { return .notSure }
        return offer(others: .init(shares[baby.objectID]), isInStep: isInStep)
    }

    static func offer(others: SharingEnded.Others, isInStep: Bool) -> Offer {
        guard case .nobody = others else { return .shared }
        return isInStep ? .yes : .notSure
    }

    /// Signed out, the log is on this phone only.
    static func isInStep(_ account: CKAccountStatus, isOffline: Bool, now: Date = .now) -> Bool {
        account == .noAccount || account == .available && !isOffline && OwnLog.isInStep(at: now)
    }

    // MARK: Removing her

    nonisolated private static let awake = BackgroundTime("Removing a child's log")
    nonisolated static var isWorking: Bool { awake.isHeld }

    /// Backs her log up, and removes it only if every entry there is by then is in
    /// that backup. `offer` is asked again right before: somebody can have been
    /// invited on the iPad meanwhile. On the main thread there, as merges are, so
    /// that the two can't meet.
    static func remove(_ baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, backups: AutoBackup = AutoBackup(),
                       patience: Int = 30, backupIsBusy: () -> Bool = { AutoBackup.isBusy || Backup.isBusy }, offer: @MainActor () -> Offer) async throws {
        awake.begin()
        awake.claim()
        defer { awake.end() }
        let name = baby.displayName, id = try identify(baby, in: context)
        func waitForQuiet() async throws {
            var left = patience
            while backupIsBusy() || offer() == .notSure {
                guard left > 0 else { throw NotRemoved(name: name, cause: .busy) }
                left -= 1
                try await Task.sleep(for: .seconds(1))
            }
        }
        // Each time round is one more copy, and those push older ones out.
        for _ in 0..<3 {
            try await waitForQuiet()
            let saved: AutoBackup.LastCopy
            do {
                saved = try await logbook.perform(babyID: id) { context, baby in try backups.saveLast(baby, in: context) }
            } catch let conflict as Backup.ConflictingEntries {
                throw conflict
            } catch LogbookError.logGone {
                throw LogbookError.logGone
            } catch { throw NotRemoved(name: name, cause: .noBackup(error)) }
            try await waitForQuiet()
            // From here to the end nothing else gets a turn on the main thread.
            let now = offer()
            guard now == .yes else { throw NotRemoved(name: name, cause: now == .shared ? .shared : .isLast) }
            if try delete(baby, id: id, backedUp: saved, backups: backups, in: context, logbook: logbook) { return }
        }
        throw NotRemoved(name: name, cause: .busy)
    }

    /// Backups go by the id of the baby and of each entry.
    private static func identify(_ baby: Baby, in context: NSManagedObjectContext) throws -> UUID {
        let entries = try Backup.entries(for: baby, in: context, beforeRemoval: true)
        let id = baby.id ?? UUID()
        if baby.id == nil { baby.id = id }
        for entry in entries where entry.id == nil { entry.id = UUID() }
        if context.hasChanges { try Logbook.commit(context) }
        return id
    }

    /// False if something was logged or changed for her that isn't in the backup.
    private static func delete(_ baby: Baby, id: UUID, backedUp: AutoBackup.LastCopy, backups: AutoBackup, in context: NSManagedObjectContext, logbook: Logbook) throws -> Bool {
        let babies = try context.fetch(Baby.request())
        guard babies.contains(baby) else { throw LogbookError.logGone }
        guard let next = logbook.persistence.preferredBaby(from: babies.filter { $0 != baby }) else { throw NotRemoved(name: baby.displayName, cause: .isLast) }
        // A context of its own: this one may still have an entry as it was before
        // the iPad's correction came in.
        let store = logbook.persistence.newBackgroundContext(), log = baby.objectID
        let covered = try store.performAndWait {
            guard let stored = try store.fetch(Baby.request()).first(where: { $0.objectID == log }) else { throw LogbookError.logGone }
            return try backups.covers(stored, in: store, saved: backedUp)
        }
        guard covered else { return false }
        let picked = Prefs.selectedBabyID, declined = MergeOffer.declinedKey(baby)
        let owner = Prefs.lastBottleBabyID ?? FirstBottle.remembered(in: context)?.baby?.id
        let removedML = owner == id ? Prefs.lastBottleML : nil
        Prefs.selectedBabyID = next.id
        context.delete(baby)
        do { try Logbook.commit(context) } catch {
            Prefs.selectedBabyID = picked
            throw error
        }
        if let removedML, removedML == Prefs.lastBottleML {
            Prefs.defaults.removeObject(forKey: Prefs.lastBottleKey)
            Prefs.defaults.removeObject(forKey: Prefs.lastBottleBabyKey)
        }
        RemovedLogs.remember(id)
        Prefs.feedAlertChoices[id.uuidString] = nil
        if !Goals.custom(for: id).isEmpty { Goals.setCustom([:], for: id) }
        SharingEnded.forget(id)
        ShiftsFromBackup.forget(id)
        Prefs.defaults.removeObject(forKey: declined)
        // Alarm, reminders, digest, widgets, watch and Search all go by who is here.
        logbook.didChangeEntries(for: next, in: context)
        return true
    }

    // MARK: Words

    static func question(_ baby: Baby, in context: NSManagedObjectContext, now: Date = .now) -> String {
        func count(_ baby: Baby) -> Int { (try? context.count(for: LogEntry.request(for: baby, from: .distantPast))) ?? 0 }
        let entries = count(baby), name = baby.displayName
        let places = "from this phone and from every other device with your Apple Account"
        var text = entries == 0 ? "\(name) has no entries. She goes \(places), and so do her alarm and reminders."
            : "\(name) and \(Format.count(entries, "entry", "entries")) go \(places). So do her alarm and reminders."
        // The one by mistake and the real one have the same name.
        for other in (try? context.fetch(Baby.request())) ?? [] where other != baby && other.displayName.lowercased() == name.lowercased() {
            text += " The other log for \(other.displayName), with \(Format.count(count(other), "entry", "entries")), stays."
        }
        // Two parents can use one Apple Account, and then nothing is shared.
        if Shifts.hasPartner(for: baby, in: context, now: now) { text += "\n\nAnother phone logs for her as well, and she goes from that one too." }
        if entries > 0 { text += "\n\nMina makes a backup first. It's on this phone, in Settings → Automatic backups, and can bring her back." }
        return text
    }

    static func whyNot(_ offer: Offer, _ name: String) -> String? {
        switch offer {
        case .yes, .no: return nil
        case .shared: return "To remove \(name), stop sharing her log first. That takes it off the other phones."
        case .notSure: return "To remove \(name), keep Mina open and online until iCloud has said that nobody else has her log."
        }
    }
}

struct NotRemoved: LocalizedError {
    enum Cause { case noBackup(Error), busy, shared, isLast }
    let name: String
    let cause: Cause

    var errorDescription: String? {
        "\(name) is still here, and nothing was deleted. " + {
            switch cause {
            case .noBackup(let error):
                return "Before a log is removed, Mina makes a backup of it, and " + (AutoBackupWords.isOutOfSpace(error)
                    ? "this phone is too full for that. Free up some space, then try again." : "that didn't work. Try again. \(error.localizedDescription)")
            case .busy: return "Her log was still being written to, or iCloud was bringing something in. Try again in a minute."
            case .shared: return "Her log is shared with somebody now."
            case .isLast: return "She is the only one left in Mina."
            }
        }()
    }
}

/// The logs a parent removed on this phone.
enum RemovedLogs {
    static let key = "log.removed"   // [baby id]

    static func contains(_ id: UUID) -> Bool { (Prefs.defaults.stringArray(forKey: key) ?? []).contains(id.uuidString) }

    static func remember(_ id: UUID) { Prefs.defaults.set((Prefs.defaults.stringArray(forKey: key) ?? []) + [id.uuidString], forKey: key) }
}

// MARK: In Settings

/// How far the parent is with it. Settings holds this: the row comes and goes.
struct BabyRemoval {
    var offer = RemoveBaby.Offer.no
    var question: String?
    var isWorking = false
}

/// The last row under Baby, or why it isn't there.
struct RemoveBabyRow: View {
    @ObservedObject var baby: Baby
    @Binding var removal: BabyRemoval
    @Environment(\.managedObjectContext) private var context

    var body: some View {
        if removal.isWorking {
            HStack(spacing: 10) {
                ProgressView()
                Text("Backing up \(baby.displayName)'s log…").foregroundStyle(MinaTheme.textSecondary)
            }
        } else if removal.offer == .yes {
            Button(role: .destructive) { removal.question = RemoveBaby.question(baby, in: context) } label: {
                Label("Remove \(baby.displayName)…", systemImage: "trash")
            }
        } else if let why = RemoveBaby.whyNot(removal.offer, baby.displayName) {
            Text(why).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
        }
    }
}

struct RemovingBaby: ViewModifier {
    let baby: Baby
    @Binding var removal: BabyRemoval
    @Environment(\.managedObjectContext) private var context
    @EnvironmentObject private var sync: SyncMonitor

    func body(content: Content) -> some View {
        content
            .task {
                // iCloud's last word is only that once nothing has followed for a while.
                while !Task.isCancelled {
                    removal.offer = look()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            .alert("Remove \(baby.displayName)?", isPresented: Binding(get: { removal.question != nil }, set: { if !$0 { removal.question = nil } }), presenting: removal.question) { _ in
                Button("Remove \(baby.displayName)", role: .destructive) { remove() }
                Button("Cancel", role: .cancel) {}
            } message: { question in
                Text(question)
            }
    }

    @MainActor private func look() -> RemoveBaby.Offer {
        RemoveBaby.offer(for: baby, in: context, isInStep: RemoveBaby.isInStep(sync.accountStatus, isOffline: sync.troubles.isOffline))
    }

    @MainActor private func remove() {
        guard !removal.isWorking else { return }
        removal.isWorking = true
        Task { @MainActor in
            // By then another tab can be open, and only `RootView` can say it there.
            do { try await RemoveBaby.remove(baby, in: context, offer: { look() }) } catch { PutBackNotice.shared.text = error.localizedDescription }
            removal.isWorking = false
        }
    }
}
