import CoreData
import XCTest
@testable import Mina

/// Two parents look at Trends and the report together, and with twins neither
/// may leave open which one it is.
final class TrendsTitleTests: XCTestCase {
    func testWithTwoBabiesItSaysWhoseItIs() throws {
        let persistence = PersistenceController(inMemory: true)
        let context = persistence.container.viewContext, now = Date.now
        let mia = try Logbook(persistence: persistence).createBaby(name: "Mia", birthDate: now.addingTimeInterval(-90 * 86_400), in: context)
        XCTAssertEqual(mia.title("Trends", of: 2), "Mia's trends")
        XCTAssertEqual(mia.title("Trends", of: 1), "Trends")
        let report = ReportContent(babyName: mia.displayName, birthDate: mia.birthDate, age: "3 months old", stats: TrendMath.stats(entries: [], days: 8, now: now), entries: [],
                                   growth: [], milestones: [], unit: .ounces)
        XCTAssertEqual(report.title, "Mia, 3 months old")
        XCTAssertEqual(report.fileName, "Mia-week.pdf")
    }
}
