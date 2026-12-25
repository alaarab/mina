import SwiftUI

/// Whom to call, on the phone of somebody who has just joined the log. It is in the Guide,
/// which a sitter has no reason to open before the night they need it.
struct EmergenciesLine: View {
    @ObservedObject var baby: Baby
    let now: Date
    /// Her name, when there is another child here.
    let name: String?

    var body: some View {
        NavigationLink { EmergenciesView(stage: baby.guideStage(on: now), ageDays: baby.ageDays(on: now), name: name) } label: {
            HStack(spacing: 8) {
                Image(systemName: "cross.case.fill").foregroundStyle(MinaTheme.dangerText).accessibilityHidden(true)
                Text(HelpRegion.current.text(Emergencies.detail)).font(.mina(.subheadline, weight: .semibold)).foregroundStyle(MinaTheme.text).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(MinaTheme.textMuted).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Emergencies")
        .accessibilityIdentifier("today-emergencies")
    }
}
