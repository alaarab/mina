import CoreData
import SwiftUI

/// How she learns and grows, by checkup age: ways to help, what most children
/// do by then, and what the research found. Opens on the age coming up.
/// Ticking a milestone logs it, the same as in the Guide.
struct DevelopmentView: View {
    @ObservedObject var baby: Baby
    @Environment(\.managedObjectContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StoredVolumeUnit private var unit
    @State private var selectedMonth: Int?
    @State private var editing: LogEntry?
    @State private var loggingTummyTime = false
    @State private var saved = 0
    @State private var error: String?
    @FetchRequest private var entries: FetchedResults<LogEntry>

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw IN %@", baby, [EntryKind.milestone.rawValue, EntryKind.tummyTime.rawValue])
        _entries = FetchRequest(fetchRequest: request, animation: .default)
    }

    private var current: Development.Checklist { Development.checklist(birthDate: baby.birthDate) }
    private var checklist: Development.Checklist {
        Development.checklists.first { $0.month == selectedMonth } ?? current
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                agePicker
                ideas
                milestones
                NavigationLink { MomentsView(baby: baby) } label: {
                    GuideLinkCard(title: "Moments", detail: "What she has done and her photos, with how old she was", symbol: "photo.fill", color: MinaTheme.warning)
                }
                .buttonStyle(.plain)
                Text("What the research says").font(.mina(.title3, weight: .bold)).foregroundStyle(MinaTheme.text)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Development.notes(month: checklist.month)) { ResearchNote(note: HelpRegion.current.note($0)) }
                Text(Guidance.disclaimer)
                    .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .readableWidth()
        }
        .minaCanvas()
        .navigationTitle("Learning & play")
        .navigationBarTitleDisplayMode(.inline)
        .entryEditor($editing)
        .sheet(isPresented: $loggingTummyTime) {
            ExtraSheet(kind: .tummyTime, unit: unit) { draft in
                let entry = try Logbook.shared.add(draft, to: baby, in: context)
                saved &+= 1
                Announce.say(Spoken.logged(entry, unit: unit), after: Announce.afterASheet)
            }
            .minaSheet()
        }
        .sensoryFeedback(.success, trigger: saved)
        .errorAlert($error)
    }

    // MARK: Subviews

    private var agePicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Development.checklists) { candidate in
                        GuidePill(title: "By \(candidate.age)", isCurrent: candidate.month == current.month, isSelected: candidate.month == checklist.month) {
                            withAnimation(reduceMotion ? nil : .snappy) { selectedMonth = candidate.month }
                        }
                        .accessibilityIdentifier("development-\(candidate.month)")
                        .id(candidate.month)
                    }
                }
            }
            .onAppear { proxy.scrollTo(checklist.month, anchor: .center) }
        }
    }

    private var ideas: some View {
        VStack(alignment: .leading, spacing: 12) {
            GuideSectionContent(title: "Ways to help", symbol: "sparkles", color: MinaTheme.accent, items: checklist.ideas)
            if checklist.month == current.month, Development.showsTummyTime(month: checklist.month) {
                Divider()
                // Left open overnight, yesterday's minutes would still be today's.
                TimelineView(.everyMinute) { timeline in
                    let logged = tummyTime(on: timeline.date)
                    StatusRow(symbol: EntryKind.tummyTime.symbol, color: EntryKind.tummyTime.color) {
                        Text(logged)
                            .font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.text)
                            .accessibilityLabel("Tummy time logged: \(Spoken.text(logged))")
                    } trailing: {
                        Button { loggingTummyTime = true } label: {
                            Text("Log tummy time").font(.mina(.subheadline, weight: .semibold)).fillLabel()
                                .frame(minHeight: 30)
                        }
                        .buttonStyle(.borderedProminent).tint(EntryKind.tummyTime.color)
                    }
                }
            }
        }
        .minaCard()
    }

    private func tummyTime(on now: Date) -> String {
        let today = entries.filter { entry in entry.kind == .tummyTime && entry.startedAt.map { Calendar.current.isDate($0, inSameDayAs: now) } == true }
        guard !today.isEmpty else { return "None yet today" }
        return "\(Format.duration(today.reduce(0) { $0 + ($1.duration() ?? 0) })) today"
    }

    private var milestones: some View {
        let done = Tick.all(.milestone, among: Array(entries))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "star.fill").font(.subheadline.weight(.semibold)).foregroundStyle(MinaTheme.warning).accessibilityHidden(true)
                Text("What most children do by \(checklist.age)").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
            }
            Text("\(Development.aboutMilestones) Tap one when she does it.")
                .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
            ForEach(checklist.milestones, id: \.area) { group in
                AreaTitle(area: group.area).padding(.top, 4)
                ForEach(group.items, id: \.self) { item in
                    let label = checklist.label(item)
                    let tick = done[label]
                    MilestoneRow(title: item.prefix(1).uppercased() + item.dropFirst(), tick: tick,
                                 advice: SwaddleAdvice.line(under: label, isTicked: tick != nil, birthDate: baby.birthDate)) {
                        if let tick { editing = tick.entry; return }
                        do { try Logbook.shared.tickMilestone(label, for: baby, in: context) } catch { self.error = SaveTrouble.words(for: error) }
                    }
                }
            }
            Divider()
            Text(Development.ifNotYet)
                .font(.mina(.subheadline)).foregroundStyle(MinaTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            SourceLinks(sources: [Development.milestoneSource, Development.milestonePaper])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard()
    }
}

// MARK: Pieces

/// The symbols differ in width by half, and the titles have to line up.
private struct AreaTitle: View {
    let area: Development.Area
    @ScaledMetric(relativeTo: .subheadline) private var symbolWidth = 22.0
    @ScaledMetric(relativeTo: .subheadline) private var gap = 6.0

    var body: some View {
        HStack(spacing: gap) {
            Image(systemName: area.symbol).frame(width: symbolWidth).accessibilityHidden(true)
            Text(area.title).accessibilityAddTraits(.isHeader)
        }
        .font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.text)
    }
}

private struct ResearchNote: View {
    let note: Development.Note
    @State private var isOpen = false

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: 12) {
                part("What they found", note.found)
                part("How sure is this?", note.howSure)
                part("Try this", note.tryThis)
                ForEach(note.calls, id: \.url) { call in
                    if let url = URL(string: call.url) {
                        Link(destination: url) {
                            Label(call.title, systemImage: call.url.hasPrefix("sms") ? "message.fill" : "phone.fill")
                                .font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    }
                }
                SourceLinks(sources: note.sources)
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title).font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                    .multilineTextAlignment(.leading)
                Text(note.evidence.rawValue).font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .minaCard()
        .accessibilityIdentifier("research-\(note.id)")
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.textMuted)
            Text(text).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The whole 44 points of a row open it, not only the line of text.
struct SourceLinks: View {
    let sources: [(title: String, url: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sources, id: \.url) { source in
                if let url = URL(string: source.url) {
                    Link(destination: url) {
                        Text(source.title)
                            .font(.mina(.subheadline))
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
    }
}
