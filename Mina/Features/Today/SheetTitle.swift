import CoreData
import SwiftUI

extension Baby {
    /// "Medicine", or "Medicine for Mia" when there is another baby it could be logged for.
    func title(logging what: String, of babies: Int) -> String { babies > 1 ? "\(what) for \(displayName)" : what }
}

extension View {
    /// The title of a sheet that covers Today, where the name is. Without `baby` it
    /// is for the one Today shows, chosen the way RootView chooses it.
    func sheetTitle(_ what: String, for baby: Baby? = nil) -> some View { modifier(SheetTitle(what: what, baby: baby)) }
}

private struct SheetTitle: ViewModifier {
    let what: String
    let baby: Baby?
    @FetchRequest(fetchRequest: Baby.request()) private var babies: FetchedResults<Baby>

    func body(content: Content) -> some View {
        let baby = self.baby ?? PersistenceController.shared.preferredBaby(from: Array(babies))
        content
            .navigationTitle(baby?.title(logging: what, of: babies.count) ?? what)
            .navigationBarTitleDisplayMode(.inline)
    }
}
