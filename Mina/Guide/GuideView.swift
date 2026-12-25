import CoreData
import SwiftUI

/// What to expect at her age, and her baby book. It opens on the stage she is
/// in now but lets you read ahead or back; the milestones in each stage are
/// checkboxes. Ticking one logs it with today's date, and tapping it again
/// opens that entry, for the real date, a photo, or to take it back.

// MARK: Screen

struct GuideView: View {
    @ObservedObject var baby: Baby
    @Environment(\.managedObjectContext) private var context
    @StoredVolumeUnit private var unit
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedStageID: String?
    @State private var editing: LogEntry?
    @State private var error: String?
    @FetchRequest private var milestones: FetchedResults<LogEntry>
    @FetchRequest private var visits: FetchedResults<LogEntry>
    @FetchRequest private var questions: FetchedResults<LogEntry>
    @FetchRequest(fetchRequest: Baby.request(), animation: .default) private var babies: FetchedResults<Baby>

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.milestone.rawValue)
        _milestones = FetchRequest(fetchRequest: request, animation: .default)
        let visits = LogEntry.request()
        visits.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.checkup.rawValue)
        _visits = FetchRequest(fetchRequest: visits, animation: .default)
        _questions = FetchRequest(fetchRequest: VisitQuestion.request(for: baby, marked: [.open]), animation: .default)
    }

    private var currentStage: GuideStage {
        baby.guideStage() ?? Guidance.stages[0]
    }
    private var stage: GuideStage {
        Guidance.stages.first { $0.id == selectedStageID } ?? currentStage
    }

    var body: some View {
        // Left open overnight, she would still be yesterday's age: in the first week
        // that asks for one wet diaper less than Today does. Each hour from midnight.
        TimelineView(.periodic(from: Calendar.current.startOfDay(for: .now), by: 3600)) { _ in screen }
    }

    private var screen: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    stagePicker
                    NavigationLink { EmergenciesView(stage: currentStage, ageDays: baby.ageDays(), name: babies.count > 1 ? baby.displayName : nil) } label: {
                        GuideLinkCard(title: "Emergencies", detail: HelpRegion.current.text(Emergencies.detail), symbol: "cross.case.fill", color: MinaTheme.danger)
                    }
                    .buttonStyle(.plain)
                    headlineCard
                    NavigationLink { DevelopmentView(baby: baby) } label: {
                        GuideLinkCard(title: "Learning & play", detail: "Ways to help, milestones and the research", symbol: "sparkles", color: MinaTheme.accent)
                    }
                    .buttonStyle(.plain)
                    // Here and not on that screen: as a link in one, Mina hung as soon as it opened.
                    NavigationLink { MomentsView(baby: baby) } label: {
                        GuideLinkCard(title: "Moments", detail: "What she has done and her photos, with how old she was", symbol: "photo.fill", color: MinaTheme.warning)
                    }
                    .buttonStyle(.plain)
                    if !ParentQuestions.at(months: questionMonths).isEmpty {
                        NavigationLink { ParentQuestionsView(months: questionMonths) } label: {
                            GuideLinkCard(title: ParentQuestions.title, detail: ParentQuestions.detail(months: questionMonths), symbol: "questionmark.circle.fill", color: MinaTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                    NavigationLink { CareScheduleView(baby: baby, initialMonth: stage.startMonth) } label: {
                        GuideLinkCard(title: "Visits & vaccines", detail: visitCard, symbol: "calendar.badge.clock", color: MinaTheme.note)
                    }
                    .buttonStyle(.plain)
                    if MilkStorage.isInGuide(months: stage.startMonth ?? 0) {
                        NavigationLink { MilkStorageView(months: stage.startMonth ?? 0) } label: {
                            GuideLinkCard(title: MilkStorage.title, detail: MilkStorage.detail(months: stage.startMonth ?? 0), symbol: "clock.fill", color: MinaTheme.bottle)
                        }
                        .buttonStyle(.plain)
                    }
                    GuideSection(title: "Feeding", symbol: EntryKind.bottle.symbol, color: MinaTheme.bottle, items: stage.feeding)
                    if stage.safeSleep == .aboveSolids { safeSleep }
                    if stage.startMonth == 6 || stage.startMonth == 9 {
                        GuideSection(title: "Starting solids", symbol: EntryKind.solid.symbol, color: EntryKind.solid.color, items: Guidance.solids)
                    }
                    if !Guidance.notYet(stage).isEmpty {
                        GuideSection(title: "Not for her yet", symbol: "hand.raised.fill", color: MinaTheme.warning, items: Guidance.notYet(stage))
                    }
                    GuideSection(title: "Diapers", symbol: EntryKind.diaper.symbol, color: MinaTheme.diaper, items: stage.diapers)
                    GuideSection(title: "Sleep", symbol: EntryKind.sleep.symbol, color: MinaTheme.sleep, items: stage.sleep)
                    if stage.safeSleep == .underSleep { safeSleep }
                    GuideSection(title: "Growth", symbol: "chart.line.uptrend.xyaxis", color: MinaTheme.accent, items: stage.growth)
                    if !stage.milestones.isEmpty { milestoneSection }
                    GuideSection(title: "Checkups", symbol: "stethoscope", color: MinaTheme.note, items: stage.checkups)
                    GuideSection(title: "Worth a call", symbol: "exclamationmark.bubble.fill", color: MinaTheme.warning, items: stage.watchFor)
                    GuideSection(title: "When to get help", symbol: "phone.fill", color: MinaTheme.danger, items: HelpRegion.current.whenToGetHelp(stage))
                    GuideSection(title: "Everyday", symbol: "house.fill", color: MinaTheme.textSecondary, items: stage.startMonth == nil ? Guidance.everyday : Guidance.olderEveryday)
                    NavigationLink { SourcesView() } label: {
                        GuideLinkCard(title: "Sources", detail: GuideSources.detail, symbol: "text.book.closed.fill", color: MinaTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    Text(Guidance.disclaimer)
                        .font(.mina(.caption))
                        .foregroundStyle(MinaTheme.textMuted)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableWidth()
            }
            .minaCanvas()
            .navigationTitle(baby.title("Guide", of: babies.count))
            .entryEditor($editing)
            .errorAlert($error)
        }
    }

    /// Her own age, or where the stage being read begins.
    private var questionMonths: Int {
        stage.id == currentStage.id ? MilkStorage.months(birthDate: baby.birthDate) : stage.startMonth ?? stage.ageDays.lowerBound / 30
    }

    private var safeSleep: some View {
        GuideSection(title: "Safe sleep", symbol: "bed.double.fill", color: MinaTheme.sleep, items: Guidance.safeSleep)
    }

    private var visitCard: String {
        let next = VisitQuestion.nextVisit(birthDate: baby.birthDate) { CareSchedule.done($0, among: Array(visits)) != nil }
        return VisitQuestion.card(next: next, birthDate: baby.birthDate, questions: questions.count)
    }

    // MARK: Subviews

    /// Each milestone is a checkbox; ticking it logs the date, so the guide doubles as her baby book.
    /// Only the first tap ticks: a second one that unticked would delete the date, note and photo from both phones.
    private var milestoneSection: some View {
        let done = Tick.all(.milestone, among: Array(milestones))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "star.fill").font(.subheadline.weight(.semibold)).foregroundStyle(MinaTheme.warning).accessibilityHidden(true)
                Text("What she's learning").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("tap when she does it").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
            }
            Text("Dated memories, not a developmental screening test. Discuss concerns or lost skills with her clinician.")
                .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
            ForEach(Array(stage.milestones.enumerated()), id: \.offset) { _, item in
                let tick = done[item]
                MilestoneRow(title: item, tick: tick, advice: SwaddleAdvice.line(under: item, isTicked: tick != nil, birthDate: baby.birthDate)) {
                    if let tick { editing = tick.entry; return }
                    do { try Logbook.shared.tickMilestone(item, for: baby, in: context) } catch { self.error = SaveTrouble.words(for: error) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard()
    }

    private var stagePicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Guidance.stages) { candidate in
                        let isCurrent = candidate.id == currentStage.id
                        let isSelected = candidate.id == stage.id
                        GuidePill(title: candidate.title, isCurrent: isCurrent, isSelected: isSelected) {
                            withAnimation(reduceMotion ? nil : .snappy) { selectedStageID = candidate.id }
                        }
                        .accessibilityIdentifier("guide-stage-\(candidate.id)")
                        .id(candidate.id)
                    }
                }
            }
            .accessibilityIdentifier("guide-stage-picker")
            .onAppear { proxy.scrollTo(currentStage.id, anchor: .center) }
            .onChange(of: currentStage.id) { _, id in
                selectedStageID = nil
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    private var headlineCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            let title = Text(stage.title).font(.mina(.title2, weight: .bold)).accessibilityAddTraits(.isHeader)
            let tag: Text? = stage.id == currentStage.id
                ? Text(baby.ageDescription()).font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.accentText)
                : (baby.ageDays().map { $0 < stage.ageDays.lowerBound } ?? false)
                    ? Text("coming up").font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.textMuted)
                    : nil
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { title; tag }
            } else {
                HStack(alignment: .firstTextBaseline) { title; Spacer(); tag }
            }
            Text(stage.headline)
                .font(.mina(.body))
                .foregroundStyle(MinaTheme.textSecondary)
            Divider()
            // Four chips across; two rows of two once text is large.
            let chips: [(String, String, Color)] = {
                var values: [(String, String, Color)] = []
                if stage.expectation.feedsPerDay != nil { values.append(("Feeds", stage.expectation.feedsText(), MinaTheme.bottleText)) }
                if stage.expectation.mlPerFeed != nil { values.append(("Per feed", stage.expectation.perFeedText(unit: unit), MinaTheme.bottleText)) }
                if let wet = stage.wetDiapers(ageDays: stage.id == currentStage.id ? baby.ageDays() : nil) { values.append(("Wet", "\(wet)+ wet a day", MinaTheme.diaperText)) }
                if stage.expectation.sleepHours != nil { values.append(("Sleep", stage.expectation.sleepText() + " a day", MinaTheme.sleepText)) }
                return values
            }()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: dynamicTypeSize.isAccessibilitySize ? 2 : max(1, chips.count)), alignment: .leading, spacing: 10) {
                ForEach(chips, id: \.0) { chip in
                    ExpectChip(label: chip.0, value: chip.1, color: chip.2)
                }
            }
        }
        .minaCard()
    }
}

// MARK: Pieces

private struct ExpectChip: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.mina(.caption2, weight: .semibold)).foregroundStyle(color)
            Text(value).font(.mina(.caption, weight: .medium)).foregroundStyle(MinaTheme.text)
                .lineLimit(3).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Spoken.sentence([label, value]))
    }
}

private struct GuideSection: View {
    let title: String
    let symbol: String
    let color: Color
    let items: [String]

    var body: some View {
        GuideSectionContent(title: title, symbol: symbol, color: color, items: items).minaCard()
    }
}

/// A titled list of tips, for a card that may hold more than the list.
struct GuideSectionContent: View {
    let title: String
    let symbol: String
    let color: Color
    let items: [String]
    var focus: AccessibilityFocusState<String?>.Binding? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color).accessibilityHidden(true)
                Text(title).font(.mina(.headline)).accessibilityAddTraits(.isHeader).heading(title, focus: focus)
            }
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(color.opacity(0.7)).frame(width: 6, height: 6).padding(.top, 7).accessibilityHidden(true)
                    Text(item)
                        .font(.mina(.subheadline))
                        .foregroundStyle(MinaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A card in the Guide that opens another screen.
private struct GuideLinkCard: View {
    let title: String
    let detail: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                Text(detail).font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(MinaTheme.textMuted).accessibilityHidden(true)
        }
        .minaCard()
    }
}

/// One age in a row of them. The dot marks the one she is in now.
struct GuidePill: View {
    let title: String
    let isCurrent: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isCurrent { Circle().fill(isSelected ? MinaTheme.onFill : MinaTheme.accent).frame(width: 6, height: 6).accessibilityHidden(true) }
                Text(title)
            }
            .font(.mina(.subheadline, weight: .semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? MinaTheme.accent : MinaTheme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? .clear : MinaTheme.border, lineWidth: 1))
            .foregroundStyle(isSelected ? MinaTheme.onFill : MinaTheme.text)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isCurrent ? "\(title), her stage now" : title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A milestone as a checkbox, with the date once she has done it.
struct MilestoneRow: View {
    let title: String
    let tick: Tick?
    /// What changes for her now that she does it.
    var advice: String?
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row
            if let advice {
                Label(advice, systemImage: "hand.raised.fill")
                    .font(.mina(.footnote)).foregroundStyle(MinaTheme.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // When it is ticked, and not each time the list is opened.
        .onChange(of: advice) { _, new in
            if let new { Announce.say(new, after: Announce.afterATap) }
        }
    }

    private var row: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: tick == nil ? "circle" : "checkmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(tick == nil ? MinaTheme.textMuted : MinaTheme.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.mina(.subheadline))
                        .foregroundStyle(MinaTheme.textSecondary)
                        .strikethrough(tick != nil, color: MinaTheme.textMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let tick {
                        Text(tick.text)
                            .font(.mina(.caption2, weight: .semibold)).foregroundStyle(MinaTheme.textMuted)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // No `accessibilityElement` here: that puts another element in the
        // button's place, without its action.
        .accessibilityLabel(title)
        .accessibilityValue(tick.map { "done, \($0.text)" } ?? "not yet")
        .accessibilityHint(tick == nil ? "Logs it with today's date" : "Opens the entry to change or remove it")
        .accessibilityAddTraits(tick == nil ? [] : .isSelected)
    }
}
