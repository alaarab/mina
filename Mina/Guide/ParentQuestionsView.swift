import SwiftUI

/// Questions parents ask, one tap from the Guide. Only the questions at first, for her age: all
/// the answers at once would be as long as the Guide.
struct ParentQuestionsView: View {
    /// Her age, or that of the stage being read.
    let months: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(ParentQuestions.at(months: months)) { question in
                    ParentQuestionCard(question: question, lines: question.lines(months: months, in: .current))
                }
                Text(Guidance.disclaimer)
                    .font(.mina(.caption)).foregroundStyle(MinaTheme.textMuted)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .readableWidth()
        }
        .minaCanvas()
        .navigationTitle(ParentQuestions.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ParentQuestionCard: View {
    let question: ParentQuestions.Question
    let lines: [String]
    @State private var isOpen = false

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.mina(.body)).foregroundStyle(MinaTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SourceLinks(sources: question.sources)
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(question.title)
                .font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .minaCard()
        .accessibilityIdentifier("question-\(question.id)")
    }
}
