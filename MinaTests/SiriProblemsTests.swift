import XCTest
@testable import Mina

/// What Siri says when she can't log or doesn't know for whom.
final class SiriProblemsTests: XCTestCase {
    /// Siri asked "Which baby?" and was no longer listening.
    func testAsksWhichChildAndWaitsForTheAnswer() async throws {
        let ada = BabyEntity(id: UUID(), name: "Ada"), ben = BabyEntity(id: UUID(), name: "Ben")
        var asked: [[String]] = []
        func resolve(_ chosen: BabyEntity? = nil, selected: UUID? = nil, among babies: [BabyEntity]) async throws -> UUID? {
            try await BabyChoice.resolve(chosen, among: babies, selected: selected, shown: nil, logOpened: true) { asked.append($0.map(\.name)); return ben.id }
        }
        let answered = try await resolve(among: [ada, ben])
        XCTAssertEqual(answered, ben.id)
        XCTAssertEqual(asked, [["Ada", "Ben"]])
        let named = try await resolve(ada, among: [ada, ben]), picked = try await resolve(selected: ada.id, among: [ada, ben]), only = try await resolve(among: [ada])
        XCTAssertEqual([named, picked, only], [ada.id, ada.id, nil])
        XCTAssertEqual(asked.count, 1, "nobody is asked what Mina knows")
    }

    func testAProblemIsSaidShortAndSaysWhatToDo() {
        func words(_ error: Error) -> String { SpokenProblem.instead(of: error).localizedDescription }
        XCTAssertEqual(words(LogbookError.notSetUp), "There's no log on this phone. Open Mina to start one or to get yours back.")
        XCTAssertTrue(words(LogbookError.viewOnly).hasPrefix("Not saved: you can only view this log."))
        let all: [Error] = [LogbookError.notSetUp, LogbookError.viewOnly, LogbookError.logGone, LogNotOpenError(), TooLongError(minutes: 1200)]
        for error in all {
            XCTAssertLessThanOrEqual(words(error).split(separator: " ").count, 25, "\(words(error)) takes more than ten seconds")
        }
        XCTAssertTrue(SpokenProblem.instead(of: LogNotOpenError()) is LogNotOpenError)
    }
}
