import SwiftUI
import UIKit

/// On Today, above everything that can be logged, while the log this phone was
/// on couldn't be opened and another is shown for it. Only her name at the top
/// said so, and a feed for Ada went into Bea's. Not whose log is closed: that
/// is only in the file that won't open.
struct StandInNotice: View {
    @ObservedObject var baby: Baby
    @ObservedObject private var persistence = PersistenceController.shared
    @FetchRequest(fetchRequest: Baby.request()) private var babies: FetchedResults<Baby>
    @State private var stillClosed = false

    private func detail(stillClosed: Bool) -> String {
        stillClosed ? "The other log still can't be opened. Close Mina in the app switcher and open it again, and check that your phone has free storage. Don't delete Mina: entries that haven't reached iCloud are only on this phone."
            : "The log you were on couldn't be opened. Mina hasn't deleted it. What you log now goes into \(baby.displayName)'s."
    }

    var body: some View {
        if Logbook.shared.isStandIn(among: Array(babies), logOpened: persistence.loadError == nil) {
            VStack(alignment: .leading, spacing: 12) {
                StatusRow(symbol: "exclamationmark.triangle", color: MinaTheme.dangerText) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("This is \(baby.displayName)'s log").font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                        Text(detail(stillClosed: stillClosed)).font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Button { tryAgain() } label: {
                    Text("Try again").font(.mina(.headline)).frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Opens the log you were on")
            }
            .minaCard()
        }
    }

    /// Once it opens, `RootView` starts over with the one who was picked.
    private func tryAgain() {
        persistence.openMissingStores()
        stillClosed = persistence.loadError != nil
        if stillClosed { UIAccessibility.post(notification: .announcement, argument: detail(stillClosed: true)) }
    }
}
