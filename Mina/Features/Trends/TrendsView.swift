import Charts
import CoreData
import QuickLook
import SwiftUI

/// Fourteen days of charts, a seven-day average, the growth entries, and the
/// one-page PDF those all fold into for the pediatrician. `TrendMath` turns the
/// fetched entries into a row per day; everything here just draws.

// MARK: Screen

struct TrendsView: View {
    @ObservedObject var baby: Baby
    @StoredVolumeUnit private var unit
    @FetchRequest private var entries: FetchedResults<LogEntry>
    /// Every measurement so far. She's weighed once a month or less, so the
    /// charts' two weeks usually hold none.
    @FetchRequest private var growth: FetchedResults<LogEntry>
    /// Every milestone so far, for the report: many on her list were ticked
    /// before the charts' two weeks.
    @FetchRequest private var milestones: FetchedResults<LogEntry>
    /// However long ago they were thought of.
    @FetchRequest private var questions: FetchedResults<LogEntry>
    @FetchRequest(fetchRequest: Baby.request(), animation: .default) private var babies: FetchedResults<Baby>
    @State private var reportURL: URL?
    @State private var shownReport: URL?
    @State private var asking = false
    @State private var editing: LogEntry?
    @AppStorage(LongSleep.answeredKey, store: Prefs.defaults) private var longSleepsAnswered = ""
    /// Charts grow with the text so the axis labels keep their room.
    @ScaledMetric(relativeTo: .body) private var chartHeight = 160.0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    /// Green and brown are equally light, so without their colors a day is one bar.
    private func dirtyBar(_ stat: DayStat) -> Color {
        guard withoutColor else { return bar(TextShade.dirtyBar, today: TextShade.dirtyBarToday, stat) }
        return Calendar.current.isDateInToday(stat.day) ? MinaTheme.textSecondary : MinaTheme.text
    }

    private static let days = 14
    private static let measurementsShown = 5

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        // As far back as Ask and the Sunday digest read: whether the first day back after a week off is a full one goes by it.
        let start = AskContext.start()
        _entries = FetchRequest(fetchRequest: LogEntry.request(for: baby, from: start), animation: .default)
        let measurements = LogEntry.request()
        measurements.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.growth.rawValue)
        _growth = FetchRequest(fetchRequest: measurements, animation: .default)
        let ticked = LogEntry.request()
        ticked.predicate = NSPredicate(format: "baby == %@ AND kindRaw == %@", baby, EntryKind.milestone.rawValue)
        _milestones = FetchRequest(fetchRequest: ticked, animation: .default)
        _questions = FetchRequest(fetchRequest: VisitQuestion.request(for: baby, marked: [.open]), animation: .default)
    }

    var body: some View {
        // Left open overnight, yesterday would still be drawn as today. Each hour from
        // midnight, not each minute: a running nap would then remake the report every
        // minute, also under whoever is reading it.
        TimelineView(.periodic(from: Calendar.current.startOfDay(for: .now), by: 3600)) { _ in screen }
    }

    @ViewBuilder
    private var screen: some View {
        let stats = TrendMath.stats(entries: Array(entries), days: Self.days)
        // The week before today, and today so far.
        let report = ReportContent(babyName: baby.displayName, birthDate: baby.birthDate, age: baby.ageDescription(), stats: Array(stats.suffix(8)),
                                   entries: Array(entries), growth: Array(growth), milestones: Array(milestones), unit: unit, questions: Array(questions), longSleepsAnswered: longSleepsAnswered)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let charts = TrendWords.charts(stats)
                    if let nothingYet = TrendWords.nothingYet(stats) {
                        Label(nothingYet, systemImage: "chart.bar")
                            .font(.mina(.footnote))
                            .foregroundStyle(MinaTheme.textSecondary)
                            .minaCard(padding: 12)
                    }
                    weekSummary(stats)
                    // Under the tile with the average and the longest, and above the chart that draws it.
                    if let first = stats.first?.day, let sleep = LongSleep.find(in: Array(entries), birthDate: baby.birthDate, from: first, answered: longSleepsAnswered, now: .now).first {
                        LongSleepNotice(sleep: sleep, now: .now, canEdit: !PersistenceController.shared.isViewOnly(baby)) { editing = sleep.entry }
                    }
                    if charts.contains(.food) { foodChart(stats) }
                    if charts.contains(.bottle) || charts.contains(.feeds) { feedChart(stats, countsFeeds: charts.contains(.feeds)) }
                    if charts.contains(.sleep) { sleepChart(stats) }
                    if charts.contains(.diapers) { diaperChart(stats) }
                    // As these, only once some is logged: the band over an empty chart would read as falling short.
                    if Development.showsTummyTime(month: Development.checklist(birthDate: baby.birthDate).month), stats.contains(where: { $0.tummySeconds > 0 }) {
                        tummyChart(stats)
                    }
                    growthList
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableWidth(900)
            }
            .minaCanvas()
            .navigationTitle(baby.title("Trends", of: babies.count))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { asking = true } label: { Label("Ask", systemImage: "sparkles") }
                }
                ToolbarItem(placement: .primaryAction) {
                    if let reportURL {
                        // Shown first, and shared from there: it has what they wrote in their notes.
                        Button { shownReport = reportURL } label: { Label("Report for the pediatrician", systemImage: "doc.text") }
                    } else {
                        ProgressView().accessibilityLabel("Preparing the report")
                    }
                }
            }
            // Keyed on what the page says, so fixing an amount remakes it as surely as a new entry does.
            .task(id: report) { reportURL = await Report.render(report) }
            .quickLookPreview($shownReport)
            .sheet(isPresented: $asking) {
                AskView(baby: baby)
            }
            .entryEditor($editing)
        }
    }

    // MARK: Subviews

    /// The seven days before today. Today joins once it's over; until then its
    /// half-finished totals would pull every average down.
    private func weekSummary(_ stats: [DayStat]) -> some View {
        let average = DayAverages(Array(stats.dropLast().suffix(7)))
        let recent = stats.suffix(8)
        let longest = recent.map(\.longestSleep).max() ?? 0
        let tiles = TrendWords.tiles(recent, isToddler: (baby.guideStage()?.startMonth ?? 0) >= 12)
        func value(_ number: Double) -> String { average.days > 0 ? String(format: "%.1f", number) : "–" }
        /// "0.0 wet" for a family that writes down no diapers is none of hers.
        func logged(_ number: Double) -> String { number > 0 ? value(number) : "–" }
        func detail(_ text: String) -> String { average.days > 0 ? text : "no full day yet" }
        func none(_ count: (DaySummary) -> Int) -> String { recent.contains { count($0.summary) > 0 } ? "none before today" : "none logged" }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Last 7 days, per day").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
            StatTiles(columns: tiles.count) {
                if tiles.contains(.food) {
                    NavigationLink { HistoryView(baby: baby, filter: .feeds) } label: {
                        StatTile(title: "Food", value: logged(average.foods), color: MinaTheme.diaperDirtyText, detail: detail(average.foods == 0 ? none(\.foods) : "meals & snacks"))
                    }
                }
                if tiles.contains(.feeds) {
                    NavigationLink { HistoryView(baby: baby, filter: .feeds) } label: {
                        StatTile(title: "Feeds", value: logged(average.feeds), color: MinaTheme.bottleText, detail: detail(average.feeds == 0 ? none(\.feeds) : average.bottleML > 0 ? "\(unit.format(ml: average.bottleML)) by bottle" : "no bottles"))
                    }
                }
                if tiles.contains(.diapers) {
                    NavigationLink { HistoryView(baby: baby, filter: .diapers) } label: {
                        StatTile(title: "Diapers", value: logged(average.diapers), color: MinaTheme.diaperText, detail: detail(average.diapers == 0 ? none(\.diapers) : String(format: "%.1f wet · %.1f dirty", average.wet, average.dirty)))
                    }
                }
                if tiles.contains(.sleep) {
                    NavigationLink { HistoryView(baby: baby, filter: .sleep) } label: {
                        StatTile(title: "Sleep", value: average.sleepSeconds > 0 ? Format.duration(average.sleepSeconds) : "–", color: MinaTheme.sleepText, detail: longest > 0 ? "longest \(Format.duration(longest))" : "no sleep logged")
                    }
                }
            }
            if let averages = TrendWords.averages(average) {
                Text(averages).font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
            }
        }
    }

    /// Today's bar is still growing. Fainter, it doesn't read as a day she ate or slept less.
    private func bar(_ full: TextShade.Shade, today: TextShade.Shade, _ stat: DayStat) -> Color {
        Color.adaptive(Calendar.current.isDateInToday(stat.day) ? today : full)
    }

    /// What VoiceOver calls each bar; its value follows, in words.
    private func spokenDay(_ stat: DayStat) -> String {
        Spoken.bar(stat.day, isToday: Calendar.current.isDateInToday(stat.day))
    }

    /// `countsFeeds` for a baby who only nurses: how often, where there are no ounces.
    private func feedChart(_ stats: [DayStat], countsFeeds: Bool) -> some View {
        let spoken = countsFeeds ? "Feeds per day" : unit == .ounces ? "Bottle ounces per day" : "Bottle milliliters per day"
        return VStack(alignment: .leading, spacing: 8) {
            Text(countsFeeds ? "Feeds per day" : "Bottle \(unit.symbol) per day").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
                .accessibilityLabel(spoken)
            Chart(stats) { stat in
                let height = countsFeeds ? Double(stat.summary.feeds) : unit.display(ml: stat.summary.bottleML)
                let milk: String? = countsFeeds ? nil : stat.summary.bottleML > 0 ? unit.format(ml: stat.summary.bottleML) : "no bottles"
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value(countsFeeds ? "Feeds" : unit.symbol, height))
                    .foregroundStyle(countsFeeds ? bar(TextShade.nursingBar, today: TextShade.nursingBarToday, stat) : bar(TextShade.bottleBar, today: TextShade.bottleBarToday, stat))
                    .cornerRadius(4)
                    .accessibilityLabel(spokenDay(stat))
                    .accessibilityValue(stat.summary.feeds == 0 ? "no feeds logged" : Spoken.sentence([milk, Format.count(stat.summary.feeds, "feed")]))
                // The counts above the bars collide once text is large; the bars stand alone then.
                if !countsFeeds, stat.summary.feeds > 0, !dynamicTypeSize.isAccessibilitySize {
                    PointMark(x: .value("Day", stat.day, unit: .day), y: .value(unit.symbol, unit.display(ml: stat.summary.bottleML)))
                        .annotation(position: .top) { Text("\(stat.summary.feeds)").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted) }
                        .opacity(0)
                        .accessibilityHidden(true)
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(spoken), last 14 days")
            if !countsFeeds, !dynamicTypeSize.isAccessibilitySize {
                Text("Number above each bar is the feed count, nursing included.").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
            }
        }
        .minaCard()
    }

    private func foodChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Food entries per day").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Food entries", stat.summary.foods))
                    .foregroundStyle(bar(TextShade.dirtyBar, today: TextShade.dirtyBarToday, stat))
                    .cornerRadius(4)
                    .accessibilityLabel(spokenDay(stat))
                    .accessibilityValue(Format.count(stat.summary.foods, "food entry", "food entries"))
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Food entries per day, last 14 days")
            Text("Counts are logged meals and snacks, not an intake target.")
                .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
        }
        .minaCard()
    }

    private func sleepChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sleep hours per day").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Hours", stat.summary.sleepSeconds / 3600))
                    .foregroundStyle(bar(TextShade.sleepBar, today: TextShade.sleepBarToday, stat))
                    .cornerRadius(4)
                    .accessibilityLabel(spokenDay(stat))
                    .accessibilityValue(stat.summary.sleepSeconds > 0
                        ? Spoken.sentence([Format.duration(stat.summary.sleepSeconds), stat.longestSleep > 0 ? "longest stretch \(Format.duration(stat.longestSleep))" : nil])
                        : "no sleep logged")
                // A day without a finished sleep has no longest one; drawn as zero it would look like a sleepless night.
                if stat.longestSleep > 0 {
                    LineMark(x: .value("Day", stat.day, unit: .day), y: .value("Longest", stat.longestSleep / 3600))
                        .foregroundStyle(Color.adaptive(TextShade.sleepLine))
                        .interpolationMethod(.catmullRom)
                        .symbol(.circle)
                        .accessibilityHidden(true)
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sleep hours per day, last 14 days")
            Text("Bars are total sleep; the line is her longest single stretch.").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
        }
        .minaCard()
    }

    private func diaperChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Diapers per day").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Wet", stat.summary.wet))
                    .foregroundStyle(bar(TextShade.diaperBar, today: TextShade.diaperBarToday, stat))
                    .accessibilityLabel(spokenDay(stat))
                    .accessibilityValue(stat.summary.diapers == 0 ? "no diapers logged" : "\(stat.summary.wet) wet, \(stat.summary.dirty) dirty")
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Dirty", stat.summary.dirty))
                    .foregroundStyle(dirtyBar(stat))
                    .accessibilityHidden(true)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight * 0.875)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Diapers per day, last 14 days")
            HStack(spacing: 12) {
                // The dots match the bars; the words are the readable shade.
                Label { Text("Wet").foregroundStyle(MinaTheme.diaperText) } icon: { Image(systemName: "circle.fill").foregroundStyle(Color.adaptive(TextShade.diaperBar)) }
                Label { Text("Dirty").foregroundStyle(MinaTheme.diaperDirtyText) } icon: { Image(systemName: "circle.fill").foregroundStyle(withoutColor ? MinaTheme.text : Color.adaptive(TextShade.dirtyBar)) }
            }
            .font(.mina(.caption2))
            if stats.contains(where: { $0.summary.wet + $0.summary.dirty > $0.summary.diapers }) {
                Text("One that was both is in both colors, so a bar can be taller than the number of diapers.")
                    .font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .minaCard()
    }

    private func tummyChart(_ stats: [DayStat]) -> some View {
        let first = stats.first?.day ?? .now
        let last = stats.last?.day ?? .now
        let end = Calendar.current.date(byAdding: .day, value: 1, to: last) ?? last
        return VStack(alignment: .leading, spacing: 8) {
            Text("Tummy time minutes per day").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
            Chart {
                // It spans the two weeks, so they all stay on the axis when only a few days have a bar.
                RectangleMark(xStart: .value("Day", first), xEnd: .value("Day", end),
                              yStart: .value("Minutes", Double(Development.tummyTimeMinutes.lowerBound)),
                              yEnd: .value("Minutes", Double(Development.tummyTimeMinutes.upperBound)))
                    .foregroundStyle(MinaTheme.textMuted.opacity(0.18))
                    .accessibilityHidden(true)
                ForEach(stats) { stat in
                    if stat.tummySeconds > 0 {
                        BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Minutes", stat.tummySeconds / 60))
                            .foregroundStyle(bar(TextShade.diaperBar, today: TextShade.diaperBarToday, stat))
                            .cornerRadius(4)
                            .accessibilityLabel(spokenDay(stat))
                            .accessibilityValue(Spoken.text(Format.duration(stat.tummySeconds)))
                    }
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Tummy time minutes per day, last 14 days")
            Text("\(Development.aboutTummyTimeMinutes) A day without a bar has none logged, which may not mean she had none.")
                .font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
        }
        .minaCard()
    }

    private var growthList: some View {
        Group {
            if !growth.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Growth").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
                        Spacer()
                        if growth.count > Self.measurementsShown {
                            NavigationLink { HistoryView(baby: baby, filter: .health) } label: {
                                Text("See all \(growth.count)").font(.mina(.subheadline, weight: .semibold)).frame(minHeight: 44).contentShape(Rectangle())
                            }
                        }
                    }
                    let newest = LoggedWeight.newest(of: Array(growth), birthDate: baby.birthDate)
                    ForEach(Array(growth.prefix(Self.measurementsShown))) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(entry.title(unit: unit)).font(.mina(.subheadline)).accessibilityLabel(Spoken.measures(entry.title(unit: unit)))
                                Spacer()
                                Text((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted)).font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
                            }
                            let percentiles = GrowthStandards.results(for: entry, birthDate: baby.birthDate)
                            if !percentiles.isEmpty {
                                Text(percentiles.map(\.label).joined(separator: " · "))
                                    .font(.mina(.caption)).foregroundStyle(MinaTheme.accentText)
                            }
                            if let weight = WeightAdvice.line(for: entry, newest: newest, birthDate: baby.birthDate) {
                                Text(weight.text).font(.mina(.caption)).foregroundStyle(weight.isCall ? MinaTheme.dangerText : MinaTheme.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Text(GrowthStandards.about)
                        .font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
                }
                .minaCard()
            }
        }
    }
}

// MARK: Report

/// A one-page PDF for the pediatrician, rendered from a SwiftUI view.
enum Report {
    @MainActor
    static func render(_ content: ReportContent) async -> URL? {
        let renderer = ImageRenderer(content: ReportPage(content: content).frame(width: 612))
        renderer.proposedSize = .init(width: 612, height: nil)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(content.fileName)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        renderer.render { size, draw in
            var page = CGRect(x: 0, y: 0, width: 612, height: max(792, size.height + 40))
            context.beginPage(mediaBox: &page)
            context.translateBy(x: 0, y: page.height - size.height - 20)
            draw(context)
            context.endPage()
        }
        context.closePDF()
        return url
    }
}

private struct ReportPage: View {
    let content: ReportContent

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(content.title).font(.system(size: 22, weight: .bold, design: .rounded))
            Text(content.period).font(.system(size: 12)).foregroundStyle(.secondary)
            if let questions = content.questions { list(questions) }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                row(ReportContent.columns).font(.system(size: 11, weight: .semibold))
                Divider()
                ForEach(Array(content.rows.enumerated()), id: \.offset) { _, cells in
                    row(cells).font(.system(size: 11))
                }
                if let average = content.average {
                    Divider()
                    row(average).font(.system(size: 11, weight: .semibold))
                }
            }
            if let footnote = content.footnote { small(footnote) }
            ForEach(content.sections, id: \.title) { list($0) }
            small("Made with Mina")
        }
        .padding(36)
        .background(Color.white)
        .foregroundStyle(.black)
    }

    @ViewBuilder
    private func list(_ section: ReportContent.Section) -> some View {
        Text(section.title).font(.system(size: 14, weight: .semibold))
        ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
            Text(line).font(.system(size: 11))
        }
        if let footnote = section.footnote { small(footnote) }
    }

    private func row(_ cells: [String]) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in Text(cell) }
        }
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 9)).foregroundStyle(.secondary)
    }
}
