import CloudKit
import CoreData
import SwiftUI

/// The first screen on a fresh install: a name, a birthday, and one button that
/// creates the baby. The partner lands here too if they open the app before the
/// share link, so the first question is whether there is an invite: a second
/// baby on that phone is the one mistake that splits the log.

struct OnboardingView: View {
    @Environment(\.managedObjectContext) private var context
    @EnvironmentObject private var sync: SyncMonitor
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("onboarding.waitingForInvite", store: Prefs.defaults) private var waiting = false
    @AppStorage(Invite.openedKey, store: Prefs.defaults) private var inviteOpenedAt = 0.0
    @StoredVolumeUnit private var unit
    @State private var name = ""
    @State private var birthDate = Calendar.current.startOfDay(for: .now)
    @State private var error: String?
    @State private var created = false
    /// Logs that are gone while their backup is here. None on a first install.
    @State private var lost: [LostLog] = []
    @State private var isPuttingBack = false
    @ScaledMetric(relativeTo: .largeTitle) private var hero = 72.0

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: hero))
                        .foregroundStyle(MinaTheme.accent)
                        .padding(.top, 40)
                        .accessibilityHidden(true)
                    VStack(spacing: 8) {
                        Text("Welcome, little one")
                            .font(.mina(.largeTitle, weight: .bold))
                        Text("Log feeds, diapers and sleep. Share once with your partner and you both see the same log on your own phones.")
                            .font(.mina(.body))
                            .foregroundStyle(MinaTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    if waiting || isJoining {
                        inviteSteps
                    } else {
                        if !lost.isEmpty { LostLogCard(logs: lost, isWorking: $isPuttingBack) }
                        Group {
                            invitePrompt
                            // The card says the same of a log it has a backup of.
                            if lost.isEmpty { usedBefore }
                            newLog
                        }
                        .disabled(isPuttingBack)
                    }
                }
                .padding(20)
                .readableWidth(560)
            }
            .minaCanvas()
            .errorAlert($error)
        }
        // Mina is new on this phone, not updated: nothing for "What's new" to open over the
        // log with, whether it is started here or arrives from the partner.
        .onAppear { Changelog.markSeen() }
        // Or the partner has just stopped sharing the only log here. Its checkup
        // reminders would come for years, and Sunday's numbers once more.
        .task {
            VisitReminders.refresh(in: context)
            WeeklyDigest.schedule(in: context)
        }
        .task { lost = await LostLog.find() }
        // Signing in to iCloud happens in Settings; notice it on the way back.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await sync.refreshAccount() } }
        }
    }

    // MARK: Joining a shared log

    private var invitePrompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "envelope.open.fill")
                    .font(.title2)
                    .foregroundStyle(MinaTheme.accent)
                    .frame(width: 44, height: 44)
                    .background(MinaTheme.cardTint, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Is your partner already using Mina?")
                        .font(.mina(.headline))
                    Text("Join their log instead of starting a second one.")
                        .font(.mina(.footnote))
                        .foregroundStyle(MinaTheme.textMuted)
                }
                Spacer(minLength: 0)
            }
            Button { waiting = true } label: {
                Text("I'm joining my partner").font(.mina(.subheadline, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
        }
        .minaCard()
    }

    private var isJoining: Bool { Invite.isOnItsWay(openedAt: inviteOpenedAt) }

    private var inviteSteps: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isJoining {
                Text("Joining your partner's log").font(.mina(.headline))
                Text("The invite is open. Keep Mina open and this phone online: the log appears here by itself, usually within a minute.")
                Text("Still nothing after a few minutes? Open the invite in Messages once more.")
            } else {
                Text("Waiting for the shared log").font(.mina(.headline))
                Text("1. On your partner's phone: open Settings in Mina, tap “Share with your partner” and send you the invite.")
                Text("2. On this phone: open the invite in Messages.")
                Text("3. Keep Mina open. The log appears here by itself, usually within a minute.")
            }
            if !lost.isEmpty { Text(LostLogWords.whileJoining) }
            Divider()
            if sync.accountStatus == .noAccount {
                Label("This phone isn't signed in to iCloud, so the shared log can't arrive. Sign in at the top of the phone's own Settings app, then open the invite again.", systemImage: "exclamationmark.icloud")
                    .foregroundStyle(MinaTheme.warningText)
            } else {
                Label(sync.statusText, systemImage: "icloud")
                    .font(.mina(.footnote))
                    .foregroundStyle(MinaTheme.textMuted)
            }
            Button { waiting = false; inviteOpenedAt = 0 } label: {
                Text("Start a new log instead").font(.mina(.subheadline, weight: .semibold)).frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
        }
        .font(.mina(.subheadline))
        .foregroundStyle(MinaTheme.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard()
    }

    // MARK: Starting one

    /// On a new phone, or after deleting Mina, this screen comes up while the
    /// log is still on its way, and looks as if it were gone. One started then
    /// is a second log, and Mina merges only with one a partner shared.
    private var usedBefore: some View {
        Text(sync.accountStatus == .noAccount
             ? "Used Mina before? This phone isn't signed in to iCloud. Sign in at the top of the phone's own Settings app, and your log comes back by itself."
             : "Used Mina before? Your log comes back from iCloud and opens by itself. Give it a few minutes before you start a new one. A log your partner shared comes back only while they share it with you.")
            .font(.mina(.subheadline))
            .foregroundStyle(MinaTheme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .minaCard()
    }

    @ViewBuilder
    private var newLog: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Baby's name", text: $name)
                .font(.mina(.title3, weight: .semibold))
                .textFieldStyle(.roundedBorder)
            DatePicker("Birthday", selection: $birthDate, in: ...Date.now, displayedComponents: .date)
                .font(.mina(.body))
            // The date starts at today. "Born today" is easier to catch than a wrong number,
            // and everything Mina expects in the first week goes by it.
            Text(ChildAge.description(birthDate: birthDate))
                .font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
        }
        .minaCard()

        Button {
            create()
        } label: {
            Text("Start \(trimmedName.isEmpty ? "the" : trimmedName + "'s") log")
                .font(.mina(.headline))
                .frame(maxWidth: .infinity)
                .fillLabel()
        }
        .buttonStyle(.borderedProminent)
        .tint(MinaTheme.accent)
        .controlSize(.large)

        VStack(alignment: .leading, spacing: 6) {
            Text("Then just say").font(.mina(.headline))
            Text("“Hey Siri, my baby ate \(SiriExamples.bottle(unit)).”").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
            Text("“Hey Siri, the baby just pooped.”").font(.mina(.subheadline)).foregroundStyle(MinaTheme.textSecondary)
            Text("“Mina” works too, whatever your baby is called.")
                .font(.mina(.footnote)).foregroundStyle(MinaTheme.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .minaCard()
    }

    // MARK: Actions

    private func create() {
        guard !created else { return }
        do {
            try Logbook.shared.createBaby(name: trimmedName.isEmpty ? "Baby" : trimmedName, birthDate: birthDate, in: context)
            created = true
            FirstBottle.start(birthDate: birthDate)
        } catch { self.error = error.localizedDescription }
    }
}
