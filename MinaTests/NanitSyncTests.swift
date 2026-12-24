import CoreData
import XCTest
@testable import Mina

/// The camera's naps on their way into the log, with made-up answers in place
/// of Nanit's (`NanitServer`).
@MainActor
final class NanitSyncTests: XCTestCase {
    private var logbook: Logbook!
    private var ada: Baby!
    private var before: [String: Any] = [:]
    private var picked: UUID?
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date.now

    override func setUp() async throws {
        picked = Prefs.selectedBabyID
        before = Prefs.defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("nanit.") }
        before.keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
        NanitServer.reset()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        ada = try logbook.createBaby(name: "Ada", birthDate: now.addingTimeInterval(-30 * 86_400), in: context)
        Prefs.selectedBabyID = ada.id
    }

    override func tearDown() async throws {
        camera().unlink()
        before.forEach { Prefs.defaults.set($0.value, forKey: $0.key) }
        Prefs.selectedBabyID = picked
        NanitServer.reset()
        ada = nil
        logbook = nil
    }

    // MARK: Helpers

    /// Mina as it starts: what is linked comes from the settings and the Keychain.
    private func camera(isOn: Bool = true) -> NanitSync { NanitSync(client: NanitServer.client(), logbook: logbook, isOn: isOn) }

    private func link(_ camera: NanitSync, signedInMinutesAgo minutes: Double = 0) async {
        camera.link(tokens: NanitTokens(accessToken: "access-1", refreshToken: "refresh-1", issuedAt: now.addingTimeInterval(-minutes * 60)),
                    baby: NanitBaby(uid: "crib", name: "Ada", cameraUID: nil))
        await settle(camera)
    }

    /// Linking syncs by itself.
    private func settle(_ camera: NanitSync) async {
        for _ in 0..<200 {
            try? await Task.sleep(nanoseconds: 5_000_000)
            if !camera.syncing { return }
        }
        XCTFail("still syncing")
    }

    private func ago(_ minutes: Double) -> Date { Date(timeIntervalSince1970: (now.timeIntervalSince1970 - minutes * 60).rounded()) }
    private func says(_ events: [(id: Int, type: String, time: Date)]) { NanitServer.answers["/babies/crib/messages"] = .init(body: NanitServer.feed(events)) }
    private func naps(_ baby: Baby) -> [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    // MARK: What works

    func testANapIsLoggedOnceAndEndsWhenSheWakes() async throws {
        let camera = camera()
        says([(1, "ASLEEP", ago(60))])
        await link(camera)
        XCTAssertNil(camera.lastError)
        XCTAssertEqual(naps(ada).map(\.startedAt), [ago(60)])
        XCTAssertNil(naps(ada).first?.endedAt)
        says([(1, "ASLEEP", ago(60)), (2, "SOUND", ago(20)), (3, "AWAKE", ago(10))])
        for _ in 0..<2 { await camera.sync() }
        XCTAssertEqual(naps(ada).map(\.endedAt), [ago(10)])
    }

    /// The token lasts an hour, and the last one was from the evening.
    func testATokenThatRanOutOvernightIsRenewed() async throws {
        NanitServer.answers["/tokens/refresh"] = .init(body: #"{"access_token":"access-2","refresh_token":"refresh-2"}"#)
        says([(1, "ASLEEP", ago(60)), (2, "AWAKE", ago(10))])
        await link(camera(), signedInMinutesAgo: 9 * 60)
        XCTAssertEqual(NanitServer.asked.map { $0.value(forHTTPHeaderField: "Authorization") }, [nil, "access-2"])
        XCTAssertEqual(camera().tokens?.refreshToken, "refresh-2", "the next launch goes on with it")
        XCTAssertEqual(naps(ada).count, 1)
    }

    func testAServerThatIsDownOrAnswersSomethingElseChangesNothing() async throws {
        let camera = camera()
        for (status, body, words) in [(503, "<html>down</html>", "Nanit replied with 503: <html>down</html>"), (200, "[]", "Nanit replied with 200"),
                                      (401, "{}", "Nanit signed this phone out. Connect again in Settings.")] {
            NanitServer.answers["/babies/crib/messages"] = .init(status: status, body: body)
            await link(camera)
            XCTAssertEqual(camera.lastError?.hasPrefix(words), true, camera.lastError ?? "")
        }
        NanitServer.answers = [:]
        await camera.sync()
        XCTAssertNotNil(camera.lastError)
        XCTAssertEqual(naps(ada), [])
        XCTAssertTrue(camera.isLinked, "it goes on by itself when Nanit is back")
    }

    // MARK: Switched off

    /// It was on in builds before 1.0.0. iOS keeps the background refresh one
    /// of those asked for, and starts it in the build that replaced it.
    func testACameraLinkedInAnEarlierBuildIsLeftAloneWhereTheFeatureIsOff() async throws {
        says([(1, "ASLEEP", ago(60))])
        await link(camera())
        NanitServer.asked = []
        says([(1, "ASLEEP", ago(60)), (2, "AWAKE", ago(50)), (3, "ASLEEP", ago(20))])
        let shipped = camera(isOn: false)
        await shipped.sync()
        XCTAssertEqual(NanitServer.asked, [], "docs/privacy.html: switched off in the App Store version")
        XCTAssertEqual(naps(ada).count, 1)
    }

    // MARK: Disconnecting

    /// There is no Disconnect to tap there, and the Keychain outlives the app.
    func testWhatAnEarlierBuildKeptGoesWhereTheFeatureIsOff() async throws {
        await link(camera())
        let personal = camera()
        personal.forgetWhereOff()
        XCTAssertTrue(personal.isLinked, "it is in use here")
        camera(isOn: false).forgetWhereOff()
        let next = camera()
        XCTAssertNil(next.tokens)
        XCTAssertNil(next.baby)
        XCTAssertEqual(Prefs.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("nanit.") }, [])
    }

    /// Nanit takes its time, and the parent taps Disconnect meanwhile.
    func testDisconnectingDuringASyncLeavesNothingBehind() async throws {
        for path in ["/tokens/refresh", "/babies/crib/messages"] {
            let camera = camera()
            NanitServer.answers["/tokens/refresh"] = .init(body: #"{"access_token":"access-2","refresh_token":"refresh-2"}"#)
            says([(1, "ASLEEP", ago(60))])
            NanitServer.answers[path]?.meanwhile = { MainActor.assumeIsolated { camera.unlink() } }
            await link(camera, signedInMinutesAgo: 60)
            XCTAssertNil(camera.tokens, "\(path): still signed in")
            XCTAssertEqual(naps(ada), [], path)
            XCTAssertEqual(Prefs.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("nanit.") }, [], path)
            XCTAssertNil(camera.lastError)
        }
    }

    // MARK: Whose nap

    /// The camera is over Ada's crib. Bea is the one Today shows this morning.
    func testANapGoesToTheTwinTheCameraWasConnectedFor() async throws {
        says([])
        await link(camera())
        let bea = try logbook.createBaby(name: "Bea", birthDate: now, in: context)
        Prefs.selectedBabyID = bea.id
        says([(1, "ASLEEP", ago(60)), (2, "AWAKE", ago(10))])
        await camera().sync()
        XCTAssertEqual([naps(ada).count, naps(bea).count], [1, 0])
        // Her log was merged into the partner's since.
        let shared = try logbook.createBaby(name: "Ada", birthDate: now, in: context)
        try logbook.merge(ada, into: shared, in: context)
        says([(3, "ASLEEP", ago(5))])
        await camera().sync()
        XCTAssertEqual([naps(shared).count, naps(bea).count], [2, 0])
        // And is no longer on this phone.
        context.delete(shared)
        try context.save()
        says([(4, "ASLEEP", ago(1))])
        let camera = camera()
        await camera.sync()
        XCTAssertEqual(naps(bea), [])
        XCTAssertNotNil(camera.lastError)
    }

    /// Connected by a build that didn't note whose crib it is over.
    func testACameraFromAnEarlierBuildStaysWithTheBabyShownFirst() async throws {
        says([])
        await link(camera())
        Prefs.defaults.removeObject(forKey: "nanit.logBaby")
        await camera().sync()
        let bea = try logbook.createBaby(name: "Bea", birthDate: now, in: context)
        Prefs.selectedBabyID = bea.id
        says([(1, "ASLEEP", ago(60))])
        await camera().sync()
        XCTAssertEqual([naps(ada).count, naps(bea).count], [1, 0])
    }

    // MARK: Once each

    func testConnectingAgainDoesNotLogTheSameNapsAgain() async throws {
        let camera = camera()
        says([(1, "ASLEEP", ago(300)), (2, "AWAKE", ago(240)), (3, "ASLEEP", ago(60))])
        await link(camera)
        try logbook.delete(try XCTUnwrap(naps(ada).first { $0.startedAt == ago(300) }), in: context)
        camera.unlink()
        says([(1, "ASLEEP", ago(300)), (2, "AWAKE", ago(240)), (3, "ASLEEP", ago(60)), (4, "AWAKE", ago(10))])
        await link(camera)
        XCTAssertEqual(naps(ada).compactMap(\.startedAt).sorted(), [ago(300), ago(60)])
        XCTAssertEqual(naps(ada).compactMap(\.endedAt).sorted(), [ago(240), ago(10)])
    }

    /// Both parents connected the camera, and iCloud has brought the other's entry.
    func testANapThePartnersPhoneGotFromTheCameraIsNotLoggedAgain() async throws {
        var draft = EntryDraft(kind: .sleep, startedAt: ago(60))
        draft.label = "nanit:1"
        try logbook.add(draft, to: ada, in: context).deviceID = "dads-phone"
        says([(1, "ASLEEP", ago(60)), (2, "AWAKE", ago(10))])
        await link(camera())
        XCTAssertEqual(naps(ada).map(\.endedAt), [ago(10)])
    }

    // MARK: A changed answer

    /// Milliseconds in place of seconds: naps in the year 58,000.
    func testANapThatHasNotHappenedYetIsNotLogged() async throws {
        let start = ago(60).timeIntervalSince1970 * 1000
        says([(1, "ASLEEP", Date(timeIntervalSince1970: start)), (2, "AWAKE", Date(timeIntervalSince1970: start + 3_000_000))])
        await link(camera())
        XCTAssertEqual(naps(ada), [])
        says([(3, "ASLEEP", ago(30)), (4, "AWAKE", now.addingTimeInterval(86_400))])
        await camera().sync()
        XCTAssertEqual(naps(ada).map(\.startedAt), [ago(30)])
        XCTAssertNil(naps(ada).first?.endedAt)
    }

    /// The email and password would go along to wherever it points.
    func testIsNotSentOnToAnotherServer() throws {
        let session = URLSession(configuration: .ephemeral)
        let login = URLRequest(url: try XCTUnwrap(URL(string: "https://api.nanit.com/login")))
        let task = session.dataTask(with: login)
        defer { task.cancel() }
        func follows(_ address: String) throws -> Bool {
            let next = URLRequest(url: try XCTUnwrap(URL(string: address)))
            let response = try XCTUnwrap(HTTPURLResponse(url: try XCTUnwrap(login.url), statusCode: 308, httpVersion: nil, headerFields: ["Location": address]))
            var followed: URLRequest?
            NanitRedirects().urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: next) { followed = $0 }
            return followed != nil
        }
        XCTAssertTrue(try follows("https://api.nanit.com/v2/login"))
        for elsewhere in ["https://nanit.example.com/login", "https://api.nanit.com.example.com/login", "http://api.nanit.com/login", "https://api.nanit.com:8443/login"] {
            XCTAssertFalse(try follows(elsewhere), elsewhere)
        }
    }

    func testWhatSigningInSaysHoldsNothingSecret() async throws {
        let client = NanitServer.client()
        func answer(_ status: Int, _ body: String, code: String? = nil) async -> String {
            NanitServer.answers["/login"] = .init(status: status, body: body)
            do {
                return "\(try await client.login(email: "mom@example.com", password: "hunter2 and more", mfaToken: code.map { _ in "mfa-1" }, code: code))"
            } catch { return error.localizedDescription }
        }
        var said = await answer(401, "{}")
        XCTAssertEqual(said, "Nanit didn't accept that email and password.")
        said = await answer(482, #"{"mfa_token":"mfa-1"}"#)
        XCTAssertEqual(said, #"needsCode(mfaToken: "mfa-1")"#)
        said = await answer(401, "{}", code: "0000")
        XCTAssertEqual(said, "That code wasn't accepted. Check the newest email from Nanit.")
        for body in ["<html>hunter2</html>", #"{"password":"hunter2 and more","access_token":"abc"}"#, ""] {
            said = await answer(500, body)
            XCTAssertTrue(said.hasPrefix("Nanit replied with 500: unrecognised reply"), said)
            XCTAssertFalse(said.contains("hunter2") || said.contains("abc"), said)
        }
        XCTAssertEqual(Set(NanitServer.asked.compactMap { $0.url?.absoluteString }), ["https://api.nanit.com/login"])
    }
}

// MARK: - Made-up answers

/// Nanit's answers, made up. Nothing here reaches the network: the session
/// hands every request to this class, and one it has no answer for fails.
final class NanitServer: URLProtocol {
    struct Answer {
        var status = 200
        var body = "{}"
        /// Runs before the answer goes out, while Mina is waiting for it.
        var meanwhile: () -> Void = {}
    }

    /// By path, such as "/babies/ada/messages".
    static var answers: [String: Answer] = [:]
    static var asked: [URLRequest] = []

    static func client() -> NanitClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NanitServer.self]
        return NanitClient(session: URLSession(configuration: configuration))
    }

    static func reset() { (answers, asked) = ([:], []) }

    /// Asleep and awake again, the way the camera's feed lists them.
    static func feed(_ events: [(id: Int, type: String, time: Date)]) -> String {
        "{\"messages\":[" + events.map { "{\"id\":\($0.id),\"type\":\"\($0.type)\",\"time\":\($0.time.timeIntervalSince1970)}" }.joined(separator: ",") + "]}"
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        DispatchQueue.main.async { [self] in
            Self.asked.append(request)
            guard let url = request.url, let answer = Self.answers[url.path] else {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
                return
            }
            answer.meanwhile()
            let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
