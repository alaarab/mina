import SwiftUI

/// Where the Guide's lines come from. In the Guide itself the list had grown to three of
/// its nine screens, and the disclaimer stood below it, where nobody got.
struct SourcesView: View {
    var body: some View {
        ScrollView {
            SourceLinks(sources: Guidance.sources).minaCard()
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableWidth()
        }
        .minaCanvas()
        .navigationTitle("Sources")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum GuideSources {
    static var detail: String { "\(Guidance.sources.count) pages, most from the American Academy of Pediatrics" }
}
