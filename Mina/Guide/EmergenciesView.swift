import SwiftUI

/// Whom to call and when, opened from the top of the Guide at every age. The
/// numbers come first, and the "When to get help" lines for the age she is last.
struct EmergenciesView: View {
    let stage: GuideStage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(Emergencies.ifInDanger)
                        .font(.mina(.body)).foregroundStyle(MinaTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    EmergencyCalls(calls: Emergencies.calls, numbers: Emergencies.numbers)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .minaCard()
                ForEach(Emergencies.topics) { topic in
                    VStack(alignment: .leading, spacing: 8) {
                        EmergencyLines(topic: topic)
                        // 911 is at the top of the screen; this number is for these alone.
                        if topic.callsPoisonControl { EmergencyCalls(calls: topic.calls, numbers: topic.numbers) }
                    }
                    .minaCard()
                }
                GuideSectionContent(title: "When to get help at her age", symbol: "phone.fill", color: MinaTheme.danger, items: stage.startMonth == nil ? Guidance.callTheDoctor : Guidance.olderCallTheDoctor).minaCard()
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

/// What happened, and its lines. Each line is read by itself, so VoiceOver can
/// stop at one, and the titles are headings to skip between.
struct EmergencyLines: View {
    let topic: Emergencies.Topic

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(topic.title)
                .font(.mina(.headline)).foregroundStyle(MinaTheme.dangerText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            ForEach(topic.lines, id: \.text) { line in
                Text(line.text)
                    .font(.mina(.body)).foregroundStyle(MinaTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Numbers to tap, like the hotline under Learning & play: the phone asks before it dials.
struct EmergencyCalls: View {
    let calls: [Emergencies.Call]
    let numbers: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(calls, id: \.url) { call in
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
            Text(numbers)
                .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
