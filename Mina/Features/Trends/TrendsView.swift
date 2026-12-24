import Charts
import CoreData
import SwiftUI

/// Fourteen days of charts, a seven-day average, the growth entries, and the
/// one-page PDF those all fold into for the pediatrician. `TrendMath` turns the
/// fetched entries into a row per day; everything here just draws.

// MARK: Screen

struct TrendsView: View {
    @ObservedObject var baby: Baby
    @StoredVolumeUnit private var unit
    @FetchRequest private var entries: FetchedResults<LogEntry>
    @State private var reportURL: URL?
    @State private var asking = false
    /// Charts grow with the text so the axis labels keep their room.
    @ScaledMetric(relativeTo: .body) private var chartHeight = 160.0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let days = 14

    init(baby: Baby) {
        _baby = ObservedObject(wrappedValue: baby)
        let start = Calendar.current.date(byAdding: .day, value: -Self.days, to: Calendar.current.startOfDay(for: .now)) ?? .now
        _entries = FetchRequest(fetchRequest: LogEntry.request(for: baby, from: start), animation: .default)
    }

    var body: some View {
        let stats = TrendMath.stats(entries: Array(entries), days: Self.days)
        let week = Array(stats.suffix(7))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let logged = stats.filter { $0.summary.feeds + $0.summary.foods + $0.summary.diapers > 0 || $0.summary.sleepSeconds > 0 }.count
                    if logged < 7 {
                        Label(logged == 0 ? "Trends fill in as you log. Come back after a few days."
                              : "Trends fill in as the week goes. \(Format.count(logged, "day")) logged so far.", systemImage: "chart.bar")
                            .font(.mina(.footnote))
                            .foregroundStyle(MinaTheme.textSecondary)
                            .minaCard(padding: 12)
                    }
                    weekSummary(stats)
                    if stats.contains(where: { $0.summary.foods > 0 }) || (baby.guideStage()?.startMonth ?? 0) >= 6 {
                        foodChart(stats)
                    }
                    feedChart(stats)
                    sleepChart(stats)
                    diaperChart(stats)
                    growthList
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableWidth(900)
            }
            .minaCanvas()
            .navigationTitle("Trends")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { asking = true } label: { Label("Ask", systemImage: "sparkles") }
                }
                ToolbarItem(placement: .primaryAction) {
                    if let reportURL {
                        ShareLink(item: reportURL, subject: Text("\(baby.displayName)'s week")) {
                            Label("Share report", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        ProgressView()
                    }
                }
            }
            .task(id: "\(entries.count)-\(baby.birthDate?.timeIntervalSince1970 ?? 0)-\(unit.rawValue)") { reportURL = await Report.render(baby: baby, stats: week, entries: Array(entries), unit: unit) }
            .sheet(isPresented: $asking) {
                AskView(baby: baby, stats: stats, recent: entries.prefix(12).map { "\(($0.startedAt ?? .now).formatted(.dateTime.weekday(.abbreviated).hour().minute())): \($0.title(unit: unit))" }, unit: unit)
            }
        }
    }

    // MARK: Subviews

    /// The seven days before today. Today joins once it's over; until then its
    /// half-finished totals would pull every average down.
    private func weekSummary(_ stats: [DayStat]) -> some View {
        let average = DayAverages(Array(stats.dropLast().suffix(7)))
        let recent = stats.suffix(8)
        let longest = recent.map(\.longestSleep).max() ?? 0
        let showsFood = recent.contains(where: { $0.summary.foods > 0 }) || (baby.guideStage()?.startMonth ?? 0) >= 6
        func value(_ number: Double) -> String { average.days > 0 ? String(format: "%.1f", number) : "–" }
        func detail(_ text: String) -> String { average.days > 0 ? text : "no full day yet" }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Last 7 days, per day").font(.mina(.headline))
            StatTiles(columns: showsFood ? 4 : 3) {
                if showsFood {
                    NavigationLink { HistoryView(baby: baby, filter: .feeds) } label: {
                        StatTile(title: "Food", value: value(average.foods), color: EntryKind.solid.color, detail: "meals & snacks logged", expect: nil)
                    }
                }
                NavigationLink { HistoryView(baby: baby, filter: .feeds) } label: {
                    StatTile(title: "Feeds", value: value(average.feeds), color: MinaTheme.bottle, detail: detail(average.bottleML > 0 ? "\(unit.format(ml: average.bottleML)) by bottle" : "no bottles"), expect: nil)
                }
                NavigationLink { HistoryView(baby: baby, filter: .diapers) } label: {
                    StatTile(title: "Diapers", value: value(average.diapers), color: MinaTheme.diaper, detail: detail(String(format: "%.1f wet · %.1f dirty", average.wet, average.dirty)), expect: nil)
                }
                NavigationLink { HistoryView(baby: baby, filter: .sleep) } label: {
                    StatTile(title: "Sleep", value: average.sleepSeconds > 0 ? Format.duration(average.sleepSeconds) : "–", color: MinaTheme.sleep, detail: longest > 0 ? "longest \(Format.duration(longest))" : "no sleep logged", expect: nil)
                }
            }
            Text(average.days == 0 ? "Averages start after the first full day of logging."
                 : "Averaged over \(Format.count(average.days, "full day")) of logging. Today counts once it's over.")
                .font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
        }
    }

    private func feedChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bottle \(unit.symbol) per day").font(.mina(.headline))
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value(unit.symbol, unit.display(ml: stat.summary.bottleML)))
                    .foregroundStyle(MinaTheme.bottle)
                    .cornerRadius(4)
                // The counts above the bars collide once text is large; the bars stand alone then.
                if stat.summary.feeds > 0, !dynamicTypeSize.isAccessibilitySize {
                    PointMark(x: .value("Day", stat.day, unit: .day), y: .value(unit.symbol, unit.display(ml: stat.summary.bottleML)))
                        .annotation(position: .top) { Text("\(stat.summary.feeds)").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted) }
                        .opacity(0)
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityLabel("Bottle \(unit.symbol) per day, last 14 days")
            if !dynamicTypeSize.isAccessibilitySize {
                Text("Number above each bar is the feed count, nursing included.").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
            }
        }
        .minaCard()
    }

    private func foodChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Food entries per day").font(.mina(.headline))
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Food entries", stat.summary.foods))
                    .foregroundStyle(EntryKind.solid.color)
                    .cornerRadius(4)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityLabel("Food entries per day, last 14 days")
            Text("Counts are logged meals and snacks, not an intake target.")
                .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
        }
        .minaCard()
    }

    private func sleepChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sleep hours per day").font(.mina(.headline))
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Hours", stat.summary.sleepSeconds / 3600))
                    .foregroundStyle(MinaTheme.sleep.opacity(0.45))
                    .cornerRadius(4)
                LineMark(x: .value("Day", stat.day, unit: .day), y: .value("Longest", stat.longestSleep / 3600))
                    .foregroundStyle(MinaTheme.sleep)
                    .interpolationMethod(.catmullRom)
                    .symbol(.circle)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight)
            .accessibilityLabel("Sleep hours per day, last 14 days")
            Text("Bars are total sleep; the line is her longest single stretch.").font(.mina(.caption2)).foregroundStyle(MinaTheme.textMuted)
        }
        .minaCard()
    }

    private func diaperChart(_ stats: [DayStat]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Diapers per day").font(.mina(.headline))
            Chart(stats) { stat in
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Wet", stat.summary.wet))
                    .foregroundStyle(MinaTheme.diaper)
                BarMark(x: .value("Day", stat.day, unit: .day), y: .value("Dirty", stat.summary.dirty))
                    .foregroundStyle(MinaTheme.diaperDirty)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: chartHeight * 0.875)
            .accessibilityLabel("Diapers per day, last 14 days")
            HStack(spacing: 12) {
                Label("Wet", systemImage: "circle.fill").foregroundStyle(MinaTheme.diaper)
                Label("Dirty", systemImage: "circle.fill").foregroundStyle(MinaTheme.diaperDirty)
            }
            .font(.mina(.caption2))
        }
        .minaCard()
    }

    private var growthList: some View {
        let growth = entries.filter { $0.kind == .growth }
        return Group {
            if !growth.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Growth").font(.mina(.headline))
                    ForEach(growth) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(entry.title(unit: unit)).font(.mina(.subheadline))
                                Spacer()
                                Text((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted)).font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
                            }
                            let percentiles = GrowthStandards.results(for: entry, birthDate: baby.birthDate)
                            if !percentiles.isEmpty {
                                Text(percentiles.map(\.label).joined(separator: " · "))
                                    .font(.mina(.caption)).foregroundStyle(MinaTheme.accent)
                            }
                        }
                    }
                    Text("WHO girls' standards; percentiles are a screening reference, not a diagnosis.")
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
    static func render(baby: Baby, stats: [DayStat], entries: [LogEntry], unit: VolumeUnit) async -> URL? {
        let view = ReportPage(babyName: baby.displayName, birthDate: baby.birthDate, age: baby.ageDescription(), stats: stats, entries: entries, unit: unit)
            .frame(width: 612)
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = .init(width: 612, height: nil)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(baby.displayName)-week.pdf")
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
    let babyName: String
    let birthDate: Date?
    let age: String
    let stats: [DayStat]
    let entries: [LogEntry]
    let unit: VolumeUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(babyName), \(age)").font(.system(size: 22, weight: .bold, design: .rounded))
            Text("Log for \(stats.first.map { $0.day.formatted(date: .abbreviated, time: .omitted) } ?? "") to \(stats.last.map { $0.day.formatted(date: .abbreviated, time: .omitted) } ?? "")")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    ForEach(["Day", "Feeds", "Food", "Bottle", "Nursing", "Wet", "Dirty", "Sleep", "Longest"], id: \.self) { Text($0).font(.system(size: 11, weight: .semibold)) }
                }
                Divider()
                ForEach(stats) { stat in
                    GridRow {
                        Text(stat.day.formatted(.dateTime.weekday(.abbreviated).day()))
                        Text("\(stat.summary.feeds)")
                        Text("\(stat.summary.foods)")
                        Text(unit.format(ml: stat.summary.bottleML))
                        Text(stat.summary.nursingSeconds > 0 ? Format.duration(stat.summary.nursingSeconds) : "–")
                        Text("\(stat.summary.wet)")
                        Text("\(stat.summary.dirty)")
                        Text(Format.duration(stat.summary.sleepSeconds))
                        Text(Format.duration(stat.longestSleep))
                    }
                    .font(.system(size: 11))
                }
            }
            let growth = entries.filter { $0.kind == .growth }
            if !growth.isEmpty {
                Text("Growth").font(.system(size: 14, weight: .semibold))
                ForEach(growth) { entry in
                    let percentile = GrowthStandards.results(for: entry, birthDate: birthDate).map(\.label).joined(separator: " · ")
                    Text("\((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted)): \(entry.title(unit: unit))\(percentile.isEmpty ? "" : " · \(percentile)")").font(.system(size: 11))
                }
                Text("Percentiles use WHO girls' standards and are not a diagnosis.").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            let foods = entries.filter { $0.kind == .solid }
            if !foods.isEmpty {
                Text("Foods and allergens").font(.system(size: 14, weight: .semibold))
                ForEach(foods.prefix(20)) { entry in
                    Text("\((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .shortened)): \(entry.title(unit: unit))").font(.system(size: 11))
                }
            }
            let medicine = entries.filter { $0.kind == .medicine || $0.kind == .temperature }
            if !medicine.isEmpty {
                Text("Medicine and temperature").font(.system(size: 14, weight: .semibold))
                ForEach(medicine.prefix(20)) { entry in
                    Text("\((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .shortened)): \(entry.title(unit: unit))").font(.system(size: 11))
                }
            }
            let notes = entries.filter { $0.kind == .note || $0.kind == .milestone }
            if !notes.isEmpty {
                Text("Notes and milestones").font(.system(size: 14, weight: .semibold))
                ForEach(notes.prefix(15)) { entry in
                    Text("\((entry.startedAt ?? .now).formatted(date: .abbreviated, time: .omitted)): \(entry.title(unit: unit))").font(.system(size: 11))
                }
            }
            Text("Made with Mina").font(.system(size: 9)).foregroundStyle(.secondary)
        }
        .padding(36)
        .background(Color.white)
        .foregroundStyle(.black)
    }
}
