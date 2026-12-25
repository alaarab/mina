import SwiftUI
import WidgetKit

extension IdeaCard: TimelineEntry {}

struct IdeaProvider: TimelineProvider {
    func placeholder(in context: Context) -> IdeaCard { .sample }

    func getSnapshot(in context: Context, completion: @escaping (IdeaCard) -> Void) {
        completion(context.isPreview ? .sample : load()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<IdeaCard>) -> Void) {
        let cards = load()
        // A single one is a log that isn't there or can't be read yet.
        completion(Timeline(entries: cards, policy: cards.count > 1 ? .atEnd : .after(Date.now.addingTimeInterval(WidgetTimeline.retryAfter))))
    }

    private func load() -> [IdeaCard] {
        PersistenceController.shared.openForWidget()
        return IdeaCard.load()
    }
}

struct IdeaWidgetView: View {
    let card: IdeaCard
    /// See `StatusWidgetView.size`.
    var size: WidgetFamily?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let isSmall = (size ?? family) == .systemSmall
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                // VoiceOver reads the title where her name takes its place.
                Image(systemName: "lightbulb").accessibilityLabel(title).accessibilityHidden(card.name == nil)
                // The one thing here from the log, so all there is to hide on a locked phone.
                Text(card.name ?? title).fitted().privacySensitive(card.name != nil)
            }
            .font(.mina(.caption, weight: .semibold)).foregroundStyle(MinaTheme.textSecondary)
            Text(isSmall ? card.shortText : card.text)
                .font(.mina(isSmall ? .footnote : .subheadline, weight: .medium)).foregroundStyle(MinaTheme.text)
                .fitted(lines: nil, to: 0.8)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .largestTextThatFits()
        .accessibilityElement(children: .combine)
        .widgetURL(card.isIdea ? IdeaCard.url : nil)
    }

    private var title: String { "Idea of the day" }
}

struct MinaIdeaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MinaIdea", provider: IdeaProvider()) { card in
            IdeaWidgetView(card: card)
                .containerBackground(MinaTheme.card, for: .widget)
        }
        .configurationDisplayName("Idea of the day")
        .description("A way to play or talk with her at her age.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
