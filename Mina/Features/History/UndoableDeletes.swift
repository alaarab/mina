import CoreData
import SwiftUI

/// A list whose deletes can be taken back, with the same bar as Today. A swipe
/// or a long press deletes at once, and in these lists the entry can be weeks
/// old, so nobody would remember enough to type it in again.
///
/// It goes around the part of a screen that is rebuilt on every search, filter
/// or month, so none of those take the offer away.
struct UndoableDeletes<Content: View>: View {
    let baby: Baby
    /// Nil for a parent who may only view the log: a delete offered there never works.
    @ViewBuilder let content: (_ delete: ((LogEntry) -> Void)?) -> Content

    @Environment(\.managedObjectContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offer: UndoOffer?
    @State private var error: String?
    @State private var errorTitle = ""

    var body: some View {
        content(PersistenceController.shared.isViewOnly(baby) ? nil : delete)
            .safeAreaInset(edge: .bottom) {
                if let offer {
                    UndoBar(offer: offer, onUndo: { undo(offer) }, onExpire: { show(nil) })
                }
            }
            .errorAlert($error, title: errorTitle)
    }

    private func delete(_ entry: LogEntry) {
        let deleted = DeletedEntry(entry)
        do {
            try Logbook.shared.delete(entry, in: context)
            show(UndoOffer(message: "\(deleted.draft.kind.title) deleted") {
                try Logbook.shared.restore(deleted, to: baby, in: context)
            })
        } catch { fail("Couldn't delete", error.localizedDescription) }
    }

    private func undo(_ tapped: UndoOffer) {
        // A second tap while the bar slides away would log the entry twice.
        guard offer?.id == tapped.id else { return }
        let failure = tapped.run()
        show(failure?.again)
        if let failure { return fail("Couldn't undo", failure.reason) }
        Announce.say("Undone", after: Announce.afterATap)
    }

    private func show(_ next: UndoOffer?) {
        withAnimation(reduceMotion ? nil : .snappy) { offer = next }
    }

    private func fail(_ title: String, _ reason: String) {
        errorTitle = title
        error = reason
    }
}
