import SwiftUI

/// How long milk keeps, opened from the Guide and from the sheets for a bottle, pumping and the stash.
struct MilkStorageView: View {
    /// Her age, or that of the stage being read.
    let months: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(MilkStorage.sections(months: months), id: \.title) { section in
                    GuideSectionContent(title: section.title, symbol: section.symbol, color: MinaTheme.bottle, items: section.lines).minaCard()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sources").font(.mina(.headline)).accessibilityAddTraits(.isHeader)
                    Text("Where they give different times, this is the shortest.")
                        .font(.mina(.footnote)).foregroundStyle(MinaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    SourceLinks(sources: MilkStorage.sources)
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
        .navigationTitle(MilkStorage.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension View {
    /// One tap from a bottle, pumping and the stash to `MilkStorageView`, in the corner of the sheet and not
    /// among its fields. Back is the sheet again, with what was typed.
    func milkStorageButton(for kind: EntryKind, birthDate: Date?) -> some View {
        modifier(MilkStorageButton(isOffered: [.bottle, .pumping, .stash].contains(kind), months: MilkStorage.months(birthDate: birthDate)))
    }
}

private struct MilkStorageButton: ViewModifier {
    let isOffered: Bool
    let months: Int
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                if isOffered {
                    ToolbarItem(placement: .primaryAction) {
                        Button { isShown = true } label: { Label(MilkStorage.title, systemImage: "questionmark.circle") }
                    }
                }
            }
            .navigationDestination(isPresented: $isShown) { MilkStorageView(months: months) }
    }
}
