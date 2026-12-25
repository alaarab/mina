import SwiftUI
import UIKit

/// On the first screen when a log is gone and its backup isn't: what there is,
/// and one tap to have it back. Starting a new log or joining a partner's stays
/// right below.
struct LostLogCard: View {
    let logs: [LostLog]
    @Binding var isWorking: Bool

    @EnvironmentObject private var sync: SyncMonitor
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasAnswered = false
    @State private var hasWaited = false
    /// Not to be put back. Only asked with more than one.
    @State private var skipped: Set<UUID>
    @State private var problem: String?

    init(logs: [LostLog], isWorking: Binding<Bool>) {
        self.logs = logs
        _isWorking = isWorking
        _skipped = State(initialValue: LostLog.olderOfTheSameName(logs))
    }

    private var step: LostLog.Step { .init(isSignedOut: sync.accountStatus == .noAccount, hasAnswered: hasAnswered, hasWaited: hasWaited) }
    private var chosen: [LostLog] { logs.filter { !skipped.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(LostLogWords.title(logs))
                .font(.mina(.headline)).foregroundStyle(MinaTheme.text)
                .accessibilityAddTraits(.isHeader)
            if logs.count == 1 {
                Text(LostLogWords.detail(logs[0]))
            } else {
                ForEach(logs) { log in
                    Toggle(isOn: isChosen(log)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(log.name).foregroundStyle(MinaTheme.text)
                            Text(LostLogWords.detail(log)).font(.mina(.footnote))
                        }
                    }
                }
                .disabled(isWorking)
            }
            if isWorking || step == .checking {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(isWorking ? "Putting it back…" : LostLogWords.explanation(step, hasShifts: chosen.contains(where: \.hasShifts)))
                }
                .accessibilityElement(children: .combine)
            } else {
                Text(LostLogWords.explanation(step, hasShifts: chosen.contains(where: \.hasShifts)))
                if step != .signIn {
                    Button { putBack() } label: {
                        Text(LostLogWords.button(chosen.isEmpty ? logs : chosen)).font(.mina(.headline)).frame(maxWidth: .infinity).fillLabel()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MinaTheme.accent)
                    .controlSize(.large)
                    .disabled(chosen.isEmpty)
                }
            }
        }
        .font(.mina(.subheadline))
        .foregroundStyle(MinaTheme.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard()
        .errorAlert($problem, title: "Couldn't put the log back")
        .task(id: LostLog.imports(sync.steps)) {
            hasAnswered = false
            guard LostLog.isDone(LostLog.imports(sync.steps)) else { return }
            try? await Task.sleep(for: LostLog.quiet)
            hasAnswered = !Task.isCancelled
        }
        // From the start again after signing in, or back from another app: iCloud
        // got no time to answer in the meantime.
        .task(id: Wait(account: sync.accountStatus.rawValue, isActive: scenePhase == .active)) {
            hasWaited = false
            guard scenePhase == .active else { return }
            try? await Task.sleep(for: LostLog.patience)
            hasWaited = !Task.isCancelled
        }
    }

    private struct Wait: Equatable {
        let account: Int
        let isActive: Bool
    }

    private func isChosen(_ log: LostLog) -> Binding<Bool> {
        Binding(get: { !skipped.contains(log.id) }, set: { if $0 { skipped.remove(log.id) } else { skipped.insert(log.id) } })
    }

    private func putBack() {
        let logs = chosen
        guard !isWorking, !logs.isEmpty else { return }
        isWorking = true
        Task { @MainActor in
            do {
                let notice = try await LostLog.putBack(logs)
                PutBackNotice.shared.text = notice
                if notice == nil { UIAccessibility.post(notification: .announcement, argument: logs.count == 1 ? "\(logs[0].name)'s log is back" : "\(logs.count) logs are back") }
            } catch {
                problem = LostLogWords.failure(error)
            }
            isWorking = false
        }
    }
}
