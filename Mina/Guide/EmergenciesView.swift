import SwiftUI

/// Whom to call and when, opened from the top of the Guide at every age. The
/// numbers come first, and the "When to get help" lines for the age she is last.
struct EmergenciesView: View {
    let stage: GuideStage
    let ageDays: Int?

    var body: some View {
        let region = HelpRegion.current, numbers = region.numbers(poison: true)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EmergencyCalls(numbers: numbers, text: region.text(Emergencies.ifInDanger))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .minaCard()
                ForEach(Emergencies.topics(ageDays: ageDays, in: region)) { topic in
                    VStack(alignment: .leading, spacing: 8) {
                        EmergencyLines(topic: topic)
                        // Its number to tap is for these alone. Where there is none, the lines say whom to call.
                        if topic.callsPoisonControl, numbers.poison == nil { EmergencyCalls(numbers: numbers) }
                    }
                    .minaCard()
                }
                GuideSectionContent(title: "When to get help at her age", symbol: "phone.fill", color: MinaTheme.danger, items: region.whenToGetHelp(stage)).minaCard()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sources").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
                    SourceLinks(sources: Emergencies.Source.allCases.map { (title: $0.title, url: $0.url) })
                }
                .minaCard()
                Text(Guidance.disclaimer)
                    .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .readableWidth()
        }
        .minaCanvas()
        .navigationTitle("Emergencies")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What happened, and its lines under whom to call for them. Each line is read by
/// itself, so VoiceOver can stop at one, and both titles are headings to skip between.
struct EmergencyLines: View {
    let topic: Emergencies.Topic

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(topic.title)
                .font(.mina(.headline)).foregroundStyle(MinaTheme.dangerText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let summary = topic.summary { text(summary) }
            ForEach(topic.groups, id: \.step) { group in
                Text(group.title)
                    .font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 4)
                ForEach(group.lines, id: \.text) { text($0) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func text(_ line: Emergencies.Line) -> some View {
        Text(line.text)
            .font(.mina(.body)).foregroundStyle(MinaTheme.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Numbers to tap, like the hotline under Learning & play: the phone asks before it
/// dials. Where there are none to offer, whom to call in words, large and first.
struct EmergencyCalls: View {
    let numbers: HelpRegion.Numbers
    var text: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let first = numbers.first { line(first, .title2, .bold) }
            if let text { line(text, .body, .regular) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(numbers.calls, id: \.url) { call in
                    if let url = URL(string: call.url) {
                        Link(destination: url) {
                            Label(call.title, systemImage: "phone.fill")
                                .font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    }
                }
                if let poison = numbers.poison { line(poison, .headline, .semibold).padding(.bottom, 8) }
                Text(numbers.note)
                    .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func line(_ text: String, _ style: Font.TextStyle, _ weight: Font.Weight) -> some View {
        Text(text)
            .font(.mina(style, weight: weight)).foregroundStyle(MinaTheme.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}
