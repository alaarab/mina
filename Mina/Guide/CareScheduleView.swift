import CoreData
import SwiftUI

struct CareScheduleView: View {
    @ObservedObject var baby: Baby
    private let initialMonth: Int?
    @Environment(\.managedObjectContext) private var context
    @FetchRequest private var completed: FetchedResults<LogEntry>
    @State private var editing: LogEntry?
    @State private var error: String?

    init(baby: Baby, initialMonth: Int? = nil) {
        _baby = ObservedObject(wrappedValue: baby)
        self.initialMonth = initialMonth
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw IN %@", baby, [EntryKind.vaccine.rawValue, EntryKind.checkup.rawValue])
        _completed = FetchRequest(fetchRequest: request, animation: .default)
    }

    var body: some View {
        let next = VisitQuestion.nextVisit(birthDate: baby.birthDate) { CareSchedule.done($0, among: Array(completed)) != nil }
        ScrollViewReader { proxy in
            List {
                Section {
                    Text("A planning checklist based on the American Academy of Pediatrics' schedule. The CDC's can differ, and not every vaccine is named here. Timing and needed doses vary; confirm every item with her clinician.\n\nTo take to a visit: a page with her last week and her growth is in Trends, behind the page icon at the top right.")
                        .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                    if next == nil { VisitQuestionsLink(baby: baby) }
                }
                ForEach(CareSchedule.items) { item in
                    let ticked = CareSchedule.done(item, among: Array(completed))
                    let done = ticked != nil
                    let doneOn = ticked?.text
                    Button {
                        // A second tap opens the entry rather than deleting it and whatever was noted on it.
                        if let ticked { editing = ticked.entry; return }
                        do { try Logbook.shared.tickCareItem(kind: item.kind, label: item.title, for: baby, in: context) } catch { self.error = SaveTrouble.words(for: error) }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(done ? MinaTheme.diaper : item.kind.color)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.mina(.body, weight: .semibold)).foregroundStyle(MinaTheme.text)
                                if let doneOn {
                                    Text(doneOn).font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.diaperText)
                                } else if let birthDate = baby.birthDate {
                                    Text(item.due(from: birthDate).formatted(date: .abbreviated, time: .omitted))
                                        .font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.noteText)
                                }
                                Text(item.detail).font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityValue([doneOn ?? "Not done", baby.birthDate.map { "due \(item.due(from: $0).formatted(date: .abbreviated, time: .omitted))" }, item.detail].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityHint(done ? "Opens the entry to change or remove it" : "Logs completion with today's date")
                    .accessibilityAddTraits(done ? .isSelected : [])
                    .id(item.id)
                    if item.id == next?.id { VisitQuestionsLink(baby: baby) }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .readableWidth()
            .minaCanvas()
            .navigationTitle("Visits & vaccines")
            .navigationBarTitleDisplayMode(.inline)
            .entryEditor($editing)
            // Ticked here, deleted in the editor or synced from the other phone: each changes what's left to remind about.
            .onChange(of: completed.count) { _, _ in CareSchedule.scheduleReminders(for: baby, in: context) }
            .errorAlert($error)
            .onAppear {
                if let initialMonth,
                   let item = CareSchedule.items.first(where: { ($0.months ?? 0) >= initialMonth }) {
                    proxy.scrollTo(item.id, anchor: .top)
                }
            }
        }
    }
}
