import SwiftUI

/// Whom to call and when, opened from the top of the Guide at every age and from
/// Ask. The numbers come first, then what can have happened, each a tap from its
/// lines: they are many screens long, and she has seconds.
struct EmergenciesView: View {
    /// None before there is a birthday.
    let stage: GuideStage?
    let ageDays: Int?
    /// Whose age that is, when there is another child: "call about a fever" at two, "right away, day or night" for a newborn.
    var name: String?

    /// Where VoiceOver goes when a title in the list is tapped: scrolling alone would leave it on the list.
    @AccessibilityFocusState private var heading: String?
    private var atHerAge: String { "When to get help at \(name.map { "\($0)'s" } ?? "her") age" }

    var body: some View {
        let region = HelpRegion.current, numbers = region.numbers(poison: true), topics = Emergencies.topics(ageDays: ageDays, in: region)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    EmergencyCalls(numbers: numbers, text: region.text(Emergencies.ifInDanger))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .minaCard()
                    VStack(alignment: .leading, spacing: 0) {
                        Text("What's happening?")
                            .font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(topics, id: \.title) { topic in jump(to: topic.id, title: topic.title, hint: topic.hint, proxy) }
                        jump(to: atHerAge, title: atHerAge, hint: nil, proxy)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .minaCard()
                    ForEach(topics) { topic in
                        VStack(alignment: .leading, spacing: 8) {
                            EmergencyLines(topic: topic, focus: $heading)
                            // Its number to tap is for these alone. Where there is none, the lines say whom to call.
                            if topic.callsPoisonControl, numbers.poison == nil { EmergencyCalls(numbers: numbers) }
                        }
                        .minaCard()
                        .id(topic.id)
                    }
                    GuideSectionContent(title: atHerAge, symbol: "phone.fill", color: MinaTheme.danger, items: region.whenToGetHelp(stage), focus: $heading)
                        .minaCard()
                        .id(atHerAge)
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
        }
        .minaCanvas()
        .navigationTitle("Emergencies")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func jump(to id: String, title: String, hint: String?, _ proxy: ScrollViewProxy) -> some View {
        Button {
            proxy.scrollTo(id, anchor: .top)
            heading = id
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.mina(.body)).foregroundStyle(MinaTheme.text)
                    if let hint { Text(hint).font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold)).foregroundStyle(MinaTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// What happened, and its lines under whom to call for them. Each line is read by
/// itself, so VoiceOver can stop at one, and both titles are headings to skip between.
struct EmergencyLines: View {
    let topic: Emergencies.Topic
    /// To tap, right under the title, where nothing above it has them.
    var numbers: HelpRegion.Numbers? = nil
    var focus: AccessibilityFocusState<String?>.Binding? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(topic.title)
                .font(.mina(.headline)).foregroundStyle(MinaTheme.dangerText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .heading(topic.id, focus: focus)
            if let numbers { EmergencyCalls(numbers: numbers) }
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

extension View {
    /// Lets VoiceOver be sent to this heading, where something on the screen leads to it.
    @ViewBuilder func heading(_ id: String, focus: AccessibilityFocusState<String?>.Binding?) -> some View {
        if let focus { accessibilityFocused(focus, equals: id) } else { self }
    }
}

/// Numbers to tap, like the hotline under Learning & play: the phone asks before it
/// dials. Where there are none to offer, whom to call in words, large and first.
/// What else to know comes after them: in the largest text it fills the screen.
struct EmergencyCalls: View {
    let numbers: HelpRegion.Numbers
    var text: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let first = numbers.first { line(first, .title2, .bold) }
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
                Text(numbers.note(onPad: UIDevice.current.userInterfaceIdiom == .pad))
                    .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let text { line(text, .body, .regular) }
        }
    }

    private func line(_ text: String, _ style: Font.TextStyle, _ weight: Font.Weight) -> some View {
        Text(text)
            .font(.mina(style, weight: weight)).foregroundStyle(MinaTheme.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}
