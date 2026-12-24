import CoreData
import SwiftUI

/// The copies Mina made by itself, and the way back to one. Opened from
/// Settings → Backup.
struct AutoBackupsView: View {
    @ObservedObject var baby: Baby
    @State private var copies: [AutoBackup.Copy]?
    @State private var others: [AutoBackup.Copy] = []
    @State private var shortage: String?
    @State private var found: Found?
    @State private var working = false
    @State private var confirmDelete = false
    @State private var message: String?
    @State private var error: String?

    /// What going back to a copy would add, shown before anything is.
    private struct Found {
        let copy: AutoBackup.Copy
        let question: String
        let count: Int
    }

    var body: some View {
        Form {
            Section {
                if let copies, copies.isEmpty {
                    Text(PersistenceController.shared.isShared(baby)
                        ? "This log was shared with you. The copies are made on the phone of the parent who shared it."
                        : "No copies yet. Mina makes one a day, soon after you open it.").foregroundStyle(MinaTheme.textSecondary)
                }
                ForEach(copies ?? []) { row($0) }
                if let shortage { Text(shortage).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary) }
                if working { HStack(spacing: 10) { ProgressView(); Text("Reading the copy…").font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary) } }
                if let message { Text(message).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary) }
            } header: {
                Text("\(baby.displayName)'s log")
            } footer: {
                Text("Tap a copy to see what it has that the log doesn't. Going back only adds those entries. It doesn't undo edits or remove anything.\n\nMina keeps the last seven copies and one a week for four more weeks. They are only on this phone: if it's lost or Mina is deleted, they are gone too. For that, export a file and keep it somewhere else.")
            }
            if !others.isEmpty {
                Section {
                    ForEach(others) { row($0) }
                } header: {
                    Text("Logs no longer on this phone")
                } footer: {
                    Text("Going back to one of these adds its entries to \(baby.displayName)'s log.")
                }
            }
            if !(copies ?? []).isEmpty || !others.isEmpty {
                Section {
                    Button("Delete all automatic backups", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Entries and pictures you delete from the log stay in these copies for some weeks. This removes them now.")
                }
            }
        }
        .navigationTitle("Automatic backups")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .readableWidth()
        .minaCanvas()
        .disabled(working)
        .task { await load() }
        .alert("Put these back?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), presenting: found) { found in
            Button("Put back \(Format.count(found.count, "entry", "entries"))") { restore(found.copy) }
            Button("Cancel", role: .cancel) {}
        } message: { found in
            Text(found.question)
        }
        .confirmationDialog("Delete the automatic backups of every baby on this phone?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                do { try AutoBackup().deleteAll(); message = nil } catch { self.error = error.localizedDescription }
                Task { await load() }
            }
        } message: {
            Text("The log and any files you exported stay.")
        }
        .errorAlert($error, title: "Couldn't use the copy")
    }

    private func row(_ copy: AutoBackup.Copy) -> some View {
        Button { look(in: copy) } label: {
            LabeledContent {
                Text(Format.count(copy.entries, "entry", "entries"))
            } label: {
                Text(copy.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(MinaTheme.text)
            }
        }
    }

    @MainActor private func load() async {
        let babies = PersistenceController.shared.loadError != nil ? nil : try? await Logbook.shared.perform(babyID: baby.id) { context, _ in Set(try context.fetch(Baby.request()).compactMap(\.id)) }
        copies = baby.id.map(AutoBackup().copies(of:)) ?? []
        shortage = PersistenceController.shared.isShared(baby) ? nil : AutoBackup().shortage
        // A log that couldn't be opened is not a log that is gone.
        others = babies.map(AutoBackup().copies(notOf:)) ?? []
    }

    private func look(in copy: AutoBackup.Copy) {
        run {
            let file = try await Logbook.shared.perform(babyID: baby.id) { context, baby in try AutoBackup().missing(from: copy, in: baby, context: context) }
            let dates = file.entries.map(\.startedAt)
            guard let first = dates.min(), let last = dates.max() else {
                message = "The log already has everything in that copy."
                return
            }
            let from = first.formatted(date: .abbreviated, time: .omitted), to = last.formatted(date: .abbreviated, time: .omitted)
            found = Found(copy: copy, question: "This copy of \(file.babyName)'s log has \(Format.count(file.entries.count, "entry", "entries")) that the log doesn't, from \(from == to ? from : "\(from) to \(to)"). Entries deleted on purpose come back too.", count: file.entries.count)
        }
    }

    private func restore(_ copy: AutoBackup.Copy) {
        run {
            let result = try await Logbook.shared.perform(babyID: baby.id) { context, baby in try AutoBackup().restore(copy, to: baby, in: context) }
            message = "Put back \(Format.count(result.entries, "entry", "entries"))."
                + (result.lostPictures > 0 ? " \(Format.count(result.lostPictures, "picture")) couldn't be kept." : "")
        }
    }

    /// Files are read away from the main thread, one at a time.
    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        message = nil
        Task { @MainActor in
            do { try await work() } catch { self.error = error.localizedDescription }
            working = false
        }
    }
}
