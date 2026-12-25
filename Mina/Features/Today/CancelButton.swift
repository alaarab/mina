import SwiftUI

extension View {
    /// Cancel at the top of a sheet. It closed at once, and a note typed with one thumb was
    /// gone with it. A swipe down is held back by the same `isTyped`, in every sheet.
    func cancelButton(asksIf isTyped: Bool, close: @escaping () -> Void) -> some View {
        modifier(CancelButton(isTyped: isTyped, close: close))
    }
}

private struct CancelButton: ViewModifier {
    let isTyped: Bool
    let close: () -> Void
    @State private var asks = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if isTyped { asks = true } else { close() } }
                }
            }
            .alert("Close without saving?", isPresented: $asks) {
                Button("Discard", role: .destructive, action: close)
                Button("Keep editing", role: .cancel) {}
            }
    }
}
