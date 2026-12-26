import CoreData
import SwiftUI

/// Everything ever logged, searchable and filterable, grouped by day. The
/// filter and the search text go into the fetch itself rather than filtering in
/// memory, the fetch is batched, and the list grows a page at a time, so years
/// of entries open and scroll without ever being loaded all at once.

// MARK: Filter

enum HistoryFilter: String, CaseIterable, Identifiable {
    case all, feeds, diapers, sleep, health, notes

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "All"
        case .feeds: return "Feeds"
        case .diapers: return "Diapers"
        case .sleep: return "Sleep"
        case .health: return "Health"
        case .notes: return "Notes"
        }
    }
    var kinds: [EntryKind]? {
        switch self {
        case .all: return nil
        case .feeds: return [.bottle, .nursing, .pumping, .stash, .solid]
        case .diapers: return [.diaper]
        case .sleep: return [.sleep, .tummyTime, .bath]
        case .health: return [.growth, .medicine, .temperature, .vaccine, .checkup]
        case .notes: return [.note, .milestone]
        }
    }

    static func predicate(baby: Baby, filter: HistoryFilter, query: String) -> NSPredicate {
        var parts = [NSPredicate(format: "baby == %@", baby)]
        if let kinds = filter.kinds { parts.append(NSPredicate(format: "kindRaw IN %@", kinds.map(\.rawValue))) }
        return NSCompoundPredicate(andPredicateWithSubpredicates: parts + words(query))
    }

    /// One for each word, and an entry has to match them all. Shortcuts searches by these too.
    static func words(_ query: String) -> [NSPredicate] {
        HistorySearch.terms(query).map { term -> NSPredicate in
            var text = ["note", "label", "loggedBy"].map { NSPredicate(format: "%K CONTAINS[cd] %@", $0, term.text) }
            if !term.kinds.isEmpty { text.append(NSPredicate(format: "kindRaw IN %@", term.kinds.map(\.rawValue))) }
            if term.names("added") { text.append(NSPredicate(format: "kindRaw == %@ AND amountML > 0", EntryKind.stash.rawValue)) }
            if term.names("used") { text.append(NSPredicate(format: "kindRaw == %@ AND amountML < 0", EntryKind.stash.rawValue)) }
            if term.names("adjustment") { text.append(NSPredicate(format: "kindRaw == %@ AND amountML == 0", EntryKind.stash.rawValue)) }
            if !term.diapers.isEmpty { text.append(NSPredicate(format: "diaperRaw IN %@", term.diapers.map(\.rawValue))) }
            if !term.sides.isEmpty { text.append(NSPredicate(format: "sideRaw IN %@", term.sides.map(\.rawValue))) }
            text += term.medicine.flatMap { name in ["note", "label"].map { NSPredicate(format: "%K CONTAINS[cd] %@", $0, name) } }
            if term.photo { text.append(NSPredicate(format: "photoThumb != nil")) }
            return NSCompoundPredicate(orPredicateWithSubpredicates: text)
        }
    }

    /// One friendly line with the obvious next step. After a search it says where
    /// that looked: History opened from the Feeds tile has no medicine in it, and
    /// with two babies the dose can be in the other one's log. `name` is whose log
    /// this is, when there is another. Nothing found is not nothing given: the
    /// dose can be under a name Mina doesn't know, or not be logged.
    func emptyText(query: String, name: String?) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            let place = name.map { " in \($0)'s log" } ?? ""
            let nothing = "Nothing\(self == .all ? "" : " under \(title)")\(place) matches “\(trimmed)”."
            if HistorySearch.terms(query).contains(where: \.isMedicine) {
                return nothing + " That doesn't mean she had none" + (self == .all ? ": it may be under another name, or not logged. Ask whoever else looks after her."
                    : ". Tap All to search everything.")
            }
            return nothing + (self == .all ? " It may be logged in other words, or not at all. Try a word from a note, a medicine name, or who logged it." : " Tap All to search everything.")
        }
        switch self {
        case .all: return "Nothing logged yet. Everything you log shows up here, newest first."
        case .feeds: return "No feeds yet. Log a bottle or start the nursing timer from Today."
        case .diapers: return "No diapers yet. Tap Diaper on Today after the next change."
        case .sleep: return "No sleep, tummy time or baths yet. Tap Sleep on Today when she goes down."
        case .health: return "No weights, medicine or temperatures yet. They're under the plus button on Today."
        case .notes: return "No notes yet. Tap Note on Today for anything worth remembering, with a photo if you like."
        }
    }
}

// MARK: Screen

struct HistoryView: View {
    @ObservedObject var baby: Baby
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FetchRequest(fetchRequest: Baby.request(), animation: .default) private var babies: FetchedResults<Baby>
    @State private var filter: HistoryFilter
    @State private var query = DebugLaunch.argument("-history-query") ?? ""

    init(baby: Baby, filter: HistoryFilter = .all) {
        _baby = ObservedObject(wrappedValue: baby)
        _filter = State(initialValue: DebugLaunch.argument("-history-filter").flatMap(HistoryFilter.init(rawValue:)) ?? filter)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Centered in one row when there is room (iPad); a scrolling strip on a phone.
            ViewThatFits(in: .horizontal) {
                filterChips.frame(maxWidth: .infinity)
                ScrollView(.horizontal, showsIndicators: false) { filterChips }
            }
            .background(MinaTheme.canvas)
            UndoableDeletes(baby: baby) { delete in
                HistoryList(baby: baby, name: babies.count > 1 ? baby.displayName : nil, filter: filter, query: query, onDelete: delete)
                    .id("\(filter.rawValue)|\(query)")
                    .readableWidth()
            }
        }
        .minaCanvas()
        .navigationTitle(baby.title("History", of: babies.count))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search notes, medicine, who logged it…")
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            ForEach(HistoryFilter.allCases) { candidate in
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { filter = candidate }
                } label: {
                    Text(candidate.title)
                        .font(.mina(.subheadline, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(filter == candidate ? MinaTheme.accent : MinaTheme.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(filter == candidate ? .clear : MinaTheme.border, lineWidth: 1))
                        .foregroundStyle(filter == candidate ? MinaTheme.onFill : MinaTheme.text)
                        // The chip stays slim; the tap area reaches 44 points.
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(filter == candidate ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
    }
}

// MARK: List

private struct HistoryList: View {
    @ObservedObject var baby: Baby
    let name: String?
    let filter: HistoryFilter
    let query: String
    let onDelete: ((LogEntry) -> Void)?

    @Environment(\.managedObjectContext) private var context
    @StoredVolumeUnit private var unit
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @StateObject private var lookups = TodayLookups()
    @State private var editing: LogEntry?
    /// How many entries the list has reached. Finding the days reads every
    /// entry it is given, so handing it the whole log would load the whole log.
    @State private var shown = Self.page
    private static let page = 300

    init(baby: Baby, name: String?, filter: HistoryFilter, query: String, onDelete: ((LogEntry) -> Void)?) {
        _baby = ObservedObject(wrappedValue: baby)
        self.name = name
        self.filter = filter
        self.query = query
        self.onDelete = onDelete
        let request = LogEntry.request()
        request.predicate = HistoryFilter.predicate(baby: baby, filter: filter, query: query)
        request.fetchBatchSize = 60
        _entries = FetchRequest(fetchRequest: request, animation: .default)
    }

    var body: some View {
        // Left open overnight, yesterday would still be under "Today".
        TimelineView(.everyMinute) { timeline in list(now: timeline.date) }
            .entryEditor($editing)
    }

    private func list(now: Date) -> some View {
        // Index ranges, not arrays: the section headers must not undo the
        // batched fetch by pulling every entry into memory.
        let groups = DayGrouping.dayRuns(entries.prefix(shown))
        let repeated = Logbook.repeatedIDs(entries.prefix(shown).compactMap(\.id))
        let facts = lookups.facts(for: baby, now: now, in: context)
        return List {
            if entries.isEmpty {
                Text(filter.emptyText(query: query, name: name))
                    .font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(groups, id: \.day) { group in
                Section {
                    // By entry, not by its place in the list: when the partner logs
                    // something, an open photo or swipe would pass to the entry above.
                    ForEach(entries[group.range], id: \.objectID) { entry in
                        VStack(alignment: .leading, spacing: 0) {
                            EntryRow(entry: entry, unit: unit, facts: facts)
                            if let id = entry.id, repeated.contains(id) {
                                Label("Did you log this twice?", systemImage: "questionmark.circle")
                                    .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                                    .padding([.horizontal, .bottom], 12)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 8))
                        .listRowBackground(MinaTheme.card)
                        .onTapGesture { editing = entry }
                        .accessibilityAction { editing = entry }
                        .swipeActions(edge: .trailing) {
                            if let onDelete {
                                Button(role: .destructive) { onDelete(entry) } label: { Label("Delete", systemImage: "trash") }
                                Button { editing = entry } label: { Label("Edit", systemImage: "pencil") }.tint(MinaTheme.accent)
                            }
                        }
                    }
                } header: {
                    Text(MonthGrid.title(of: group.day, now: now))
                        .font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.textSecondary).textCase(nil)
                }
            }
            if shown < entries.count {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Loading older entries")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .id(shown)
                    .onAppear { shown += Self.page }
            }
        }
        .listStyle(.insetGrouped)
        .animation(nil, value: entries.count)
        .scrollDismissesKeyboard(.immediately)
        .scrollContentBackground(.hidden)
        .background(MinaTheme.canvas)
    }
}
