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
    @ViewBuilder let content: (_ delete: @escaping (LogEntry) -> Void) -> Content

    @Environment(\.managedObjectContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offer: UndoOffer?
    @State private var error: String?
    @State private var errorTitle = ""

    var body: some View {
        content(delete)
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
        } catch { fail("Couldn't delete", error) }
    }

    private func undo(_ tapped: UndoOffer) {
        // A second tap while the bar slides away would log the entry twice.
        guard offer?.id == tapped.id else { return }
        show(nil)
        do { try tapped.undo() } catch {
            fail("Couldn't undo", error)
            // The entry is only in this offer now, so keep it to try again.
            show(UndoOffer(message: tapped.message, undo: tapped.undo))
        }
    }

    private func show(_ next: UndoOffer?) {
        withAnimation(reduceMotion ? nil : .snappy) { offer = next }
    }

    private func fail(_ title: String, _ reason: Error) {
        errorTitle = title
        error = reason.localizedDescription
    }
}
