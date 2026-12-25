import CoreData
import SwiftUI

/// The questions for the pediatrician, to hold in one hand at the visit: a tap on the
/// circle is "asked", and there is room for the answer.
struct VisitQuestionsView: View {
    @ObservedObject var baby: Baby
    @Environment(\.managedObjectContext) private var context
    @FetchRequest private var marked: FetchedResults<LogEntry>
    @State private var editing: LogEntry?
    @State private var answering: EditedEntry?
    @State private var isAsking = false
    @State private var error: String?

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        _marked = FetchRequest(fetchRequest: VisitQuestion.request(for: baby), animation: .default)
    }

    var body: some View {
        let open = marked.filter { $0.visitMark == .open }, answered = marked.filter { $0.visitMark == .answered }
        let isViewOnly = PersistenceController.shared.isViewOnly(baby)
        List {
            Section {
                if open.isEmpty {
                    Text(answered.isEmpty ? "What do you want to ask at the next visit? Any note with “\(VisitMark.open.rawValue)” switched on is listed here, and first in the report for her pediatrician." : "Nothing left to ask.")
                        .font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                }
                ForEach(open.reversed()) { row($0, isViewOnly: isViewOnly) }
                if !isViewOnly {
                    Button { isAsking = true } label: { Label("Add a question", systemImage: "plus") }
                        .font(.mina(.body)).frame(minHeight: 44)
                }
            }
            if !answered.isEmpty {
                Section("Answered") { ForEach(answered) { row($0, isViewOnly: isViewOnly) } }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .readableWidth()
        .minaCanvas()
        .navigationTitle("Questions")
        .navigationBarTitleDisplayMode(.inline)
        .entryEditor($editing)
        .sheet(item: $answering) { AnswerSheet(entry: $0.entry).minaSheet() }
        .sheet(isPresented: $isAsking) {
            NoteSheet(onSave: { try Logbook.shared.add($0, to: baby, in: context) }, mark: VisitMark.open.rawValue).minaSheet()
        }
        .errorAlert($error)
    }

    private func row(_ entry: LogEntry, isViewOnly: Bool) -> some View {
        let isOpen = entry.visitMark == .open, words = VisitQuestion.words(entry), said = VisitQuestion.parts(of: entry.note ?? "").said
        return HStack(alignment: .top, spacing: 12) {
            Button {
                do { try Logbook.shared.setAnswered(isOpen, entry, in: context) } catch { self.error = error.localizedDescription }
            } label: {
                Image(systemName: isOpen ? "circle" : "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(isOpen ? MinaTheme.note : MinaTheme.diaper)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(isViewOnly)
            .accessibilityLabel(isOpen ? "Mark as answered" : "Answered. Ask again")
            .accessibilityHint(words)
            VStack(alignment: .leading, spacing: 4) {
                Button { editing = entry } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(words).font(.mina(.body, weight: .medium)).foregroundStyle(MinaTheme.text)
                        Text([(entry.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted), entry.byline].compactMap { $0 }.joined(separator: " · "))
                            .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("Opens the note")
                if !isOpen, !(isViewOnly && said.isEmpty) {
                    Button { answering = EditedEntry(entry: entry) } label: {
                        Text(said.isEmpty ? "Write down what the doctor said" : said)
                            .font(.mina(.subheadline))
                            .foregroundStyle(said.isEmpty ? MinaTheme.accentText : MinaTheme.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .disabled(isViewOnly)
                    .accessibilityLabel(said.isEmpty ? "Write down what the doctor said" : "The doctor said: \(said)")
                }
            }
            .multilineTextAlignment(.leading)
            if let thumb = entry.photoThumb { EntryThumbnail(thumb: thumb) { entry.photo } }
        }
        // More than one button in a row of a list: each takes only its own taps.
        .buttonStyle(.borderless)
    }
}

/// Room for what the doctor said.
private struct AnswerSheet: View {
    let entry: LogEntry
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    /// When the sheet opened. The partner can write at the same time.
    @State private var before: String
    @State private var saved = false
    @State private var error: String?

    init(entry: LogEntry) {
        self.entry = entry
        let said = VisitQuestion.parts(of: entry.note ?? "").said
        _text = State(initialValue: said)
        _before = State(initialValue: said)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(VisitQuestion.words(entry)).font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    TextField("What the doctor said", text: $text, axis: .vertical)
                        .accessibilityLabel("What the doctor said")
                        .lineLimit(4...12)
                        .font(.mina(.body))
                        .minaCard()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .showsNewLines()
            .safeAreaInset(edge: .bottom) {
                SaveButton(kind: .note, title: "Save answer", action: save).disabled(text == before).background(MinaTheme.canvas)
            }
            .minaCanvas()
            .sheetTitle("Answer", for: entry.baby)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .keyboardDoneButton()
            .errorAlert($error)
        }
        .interactiveDismissDisabled(text != before)
    }

    private func save() {
        guard !saved else { return }
        do {
            try Logbook.shared.write(text, before: before, under: entry, in: context)
            saved = true
            dismiss()
            Announce.say("Saved", after: Announce.afterASheet)
        } catch { self.error = error.localizedDescription }
    }
}

// MARK: Pieces for other screens

/// The switch in the note sheet and in the editor.
struct ForTheVisitToggle: View {
    @Binding var mark: String
    /// Switched on and off again, one that was answered is answered.
    @State private var off: String

    init(mark: Binding<String>) {
        _mark = mark
        _off = State(initialValue: mark.wrappedValue == VisitMark.open.rawValue ? "" : mark.wrappedValue)
    }

    var body: some View {
        Toggle(isOn: Binding(get: { mark == VisitMark.open.rawValue }, set: { mark = $0 ? VisitMark.open.rawValue : off })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(VisitMark.open.rawValue).font(.mina(.body)).foregroundStyle(MinaTheme.text)
                Text(mark == VisitMark.answered.rawValue ? "Answered. Switch on to ask it again." : "A question for her pediatrician, first in the report")
                    .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
            }
        }
    }
}

/// Under the next visit in the Guide.
struct VisitQuestionsLink: View {
    @ObservedObject var baby: Baby
    @FetchRequest private var open: FetchedResults<LogEntry>

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        _open = FetchRequest(fetchRequest: VisitQuestion.request(for: baby, marked: [.open]), animation: .default)
    }

    var body: some View {
        NavigationLink { VisitQuestionsView(baby: baby) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(open.isEmpty ? "Questions for the pediatrician" : "\(Format.count(open.count, "question")) for the pediatrician")
                    .font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.noteText)
                if let first = open.last {
                    Text(VisitQuestion.words(first)).font(.mina(.caption)).foregroundStyle(MinaTheme.textSecondary).lineLimit(2)
                }
            }
            .frame(minHeight: 44)
        }
    }
}

/// The one quiet line on Today, on the day of a visit.
struct VisitTodayLine: View {
    let baby: Baby
    let text: String

    var body: some View {
        NavigationLink { VisitQuestionsView(baby: baby) } label: {
            HStack(spacing: 8) {
                Image(systemName: EntryKind.checkup.symbol).foregroundStyle(MinaTheme.noteText).accessibilityHidden(true)
                Text(text).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(MinaTheme.textMuted).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
