import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// Every entry sets the vaccine reminders and Sunday's numbers again, under the
/// same names. Removed first, a new one could go with the old: iOS removes in its
/// own time. On a simulator this asks iOS itself.
@MainActor
final class RemindersSetAgainTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var digestWasOn = true
    /// The app that hosts the tests would set them too, by its own log.
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let center = UNUserNotificationCenter.current()
    private var names: [String] { VisitReminders.identifiers(for: baby) + [WeeklyDigest.identifier] }

    override func setUp() async throws {
        digestWasOn = WeeklyDigest.isOn
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: Date.now.addingTimeInterval(-20 * 86_400), in: context)
        (CareSchedule.remindersOn, WeeklyDigest.isOn) = (true, true)
    }

    override func tearDown() async throws {
        center.removePendingNotificationRequests(withIdentifiers: names)
        Prefs.defaults.removeObject(forKey: CareSchedule.remindersKey)
        WeeklyDigest.isOn = digestWasOn
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (baby, logbook) = (nil, nil)
    }

    private func pending() async -> Set<String> {
        Set(await center.pendingNotificationRequests().map(\.identifier)).intersection(names)
    }

    func testWhatIsSetAgainIsNeverRemoved() {
        let requests = CareSchedule.reminders(for: baby, in: context)
        XCTAssertEqual(requests.map(\.identifier), VisitReminders.identifiers(for: baby).suffix(requests.count))
        XCTAssertGreaterThan(requests.count, 10)
        XCTAssertTrue(Set(UNUserNotificationCenter.toRemove(names, setting: requests)).isDisjoint(with: requests.map(\.identifier)))
        XCTAssertEqual(UNUserNotificationCenter.toRemove(names, setting: []), names)
    }

    func testEveryVaccineIsStillThereAfterTenEntries() async throws {
        let probe = UNNotificationRequest(identifier: "probe", content: UNMutableNotificationContent(), trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false))
        do { try await center.add(probe) } catch { throw XCTSkip("no notifications here: \(error)") }
        center.removePendingNotificationRequests(withIdentifiers: ["probe"])

        for hours in 1...10 {
            try logbook.add(EntryDraft(kind: .bottle, startedAt: Date.now.addingTimeInterval(-Double(hours) * 3600)), to: baby, in: context)
            CareSchedule.scheduleReminders(for: baby, in: context)
            WeeklyDigest.schedule(in: context)
        }
        let all = Set(CareSchedule.reminders(for: baby, in: context).map(\.identifier) + [WeeklyDigest.identifier])
        // iOS takes them in its own time as well.
        var found = await pending()
        for _ in 0..<50 where found != all {
            try await Task.sleep(nanoseconds: 100_000_000)
            found = await pending()
        }
        XCTAssertEqual(found, all)

        let visit = try XCTUnwrap(CareSchedule.items.first { $0.id == "vaccines-2m" })
        try logbook.tickCareItem(kind: visit.kind, label: visit.title, for: baby, in: context)
        CareSchedule.scheduleReminders(for: baby, in: context)
        let gone = CareSchedule.identifier(visit, baby: baby)
        for _ in 0..<50 where found.contains(gone) {
            try await Task.sleep(nanoseconds: 100_000_000)
            found = await pending()
        }
        XCTAssertEqual(found, all.subtracting([gone]), "ticked off, and only that one")
    }
}
