//
//  GameFlowTests.swift
//  NiPTests
//

import XCTest
@testable import NiP

private struct WSEvent {
    let name: String
    let args: [Any]

    var firstDict: [String: Any]? { args.first as? [String: Any] }
}

private final class TestWSClient: @unchecked Sendable {
    private let task: URLSessionWebSocketTask
    private let lock = NSLock()
    private var events: [WSEvent] = []
    private var receiveTask: Task<Void, Never>?

    init(url: URL, session: URLSession) {
        self.task = session.webSocketTask(with: url)
        self.task.resume()
        self.receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }
    }

    deinit {
        receiveTask?.cancel()
        task.cancel(with: .goingAway, reason: nil)
    }

    var eventCount: Int {
        lock.withLock { events.count }
    }

    func emit(_ event: String, _ args: Any...) async throws {
        let payload: [String: Any] = ["e": event, "d": args]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let text = String(decoding: data, as: UTF8.self)
        try await task.send(.string(text))
    }

    func eventsSnapshot(from index: Int = 0) -> [WSEvent] {
        lock.withLock {
            guard index < events.count else { return [] }
            return Array(events[index...])
        }
    }

    private func findEvent(_ name: String, from index: Int) -> (event: WSEvent, nextIndex: Int)? {
        lock.withLock {
            guard index < events.count else { return nil }
            for offset in index..<events.count where events[offset].name == name {
                return (events[offset], offset + 1)
            }
            return nil
        }
    }

    func waitForEvent(_ name: String, from index: Int = 0, timeout: TimeInterval = 12.0) async throws -> (event: WSEvent, nextIndex: Int) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let found = findEvent(name, from: index) {
                return found
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw NSError(domain: "GameFlowTests", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Timeout beim Warten auf Event '\(name)'"
        ])
    }

    private func receiveLoop() async {
        while !Task.isCancelled {
            do {
                let message = try await task.receive()
                guard case .string(let text) = message,
                      let data = text.data(using: .utf8),
                      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let name = json["e"] as? String else {
                    continue
                }
                let args = json["d"] as? [Any] ?? []
                lock.withLock {
                    events.append(WSEvent(name: name, args: args))
                }
            } catch {
                break
            }
        }
    }
}

@MainActor
final class GameFlowTests: XCTestCase {
    private var server: HostServer!
    private var baseURL: URL!
    private var session: URLSession!
    private var previousScreenSpeaksLocally: Any?

    override func setUp() async throws {
        try await super.setUp()
        RoomStore.clear()
        previousScreenSpeaksLocally = UserDefaults.standard.object(forKey: "screenSpeaksLocally")
        UserDefaults.standard.set(true, forKey: "screenSpeaksLocally")

        session = URLSession(configuration: .ephemeral)
        server = HostServer(ephemeralPort: true)

        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            server.onReady = { readyPort in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: readyPort)
            }
            server.onFailure = { message in
                guard !resumed else { return }
                resumed = true
                continuation.resume(throwing: NSError(domain: "GameFlowTests", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: message
                ]))
            }
            server.start()
        }

        baseURL = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)"))
        _ = try await getJSON("api/reset")
    }

    override func tearDown() async throws {
        if let previousScreenSpeaksLocally {
            UserDefaults.standard.set(previousScreenSpeaksLocally, forKey: "screenSpeaksLocally")
        } else {
            UserDefaults.standard.removeObject(forKey: "screenSpeaksLocally")
        }
        if let server {
            await withCheckedContinuation { continuation in
                server.stop { continuation.resume() }
            }
        }
        session?.invalidateAndCancel()
        RoomStore.clear()
        try await super.tearDown()
    }

    // MARK: - Hilfsmethoden

    private func wsURL(query: String = "") -> URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.scheme = "ws"
        components.path = "/ws"
        if !query.isEmpty { components.query = query }
        return components.url!
    }

    @discardableResult
    private func getJSON(_ pathAndQuery: String) async throws -> [String: Any] {
        let url = URL(string: pathAndQuery, relativeTo: baseURL)!.absoluteURL
        let (data, _) = try await session.data(from: url)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func connectScreen() async throws -> TestWSClient {
        let client = TestWSClient(url: wsURL(), session: session)
        try await client.emit("screenConnect")
        _ = try await client.waitForEvent("updatePlayers")
        return client
    }

    private func connectPlayer(name: String, id: String) async throws -> TestWSClient {
        let client = TestWSClient(url: wsURL(), session: session)
        try await client.emit("playerJoin", ["playerName": name, "playerId": id])
        _ = try await client.waitForEvent("joinedRoom")
        return client
    }

    // MARK: - Tests

    func testFullTwoRoundAutoPlayWithHostAndWebOnlyPlayerAndScreen() async throws {
        let screen = try await connectScreen()
        let admin = TestWSClient(url: wsURL(query: "admin=1"), session: session)
        try await admin.emit("adminConnect")
        _ = try await admin.waitForEvent("adminJoined")

        let hostPlayer = try await connectPlayer(name: "*Hias", id: "host-1")
        let webPlayer = try await connectPlayer(name: "Max", id: "web-1")

        try await admin.emit("setBots", 1)

        // Runde 1 starten (2 Runden, Bereich Natur)
        var screenCursor = screen.eventCount
        var webCursor = webPlayer.eventCount
        _ = try await getJSON("api/autoplay/start?areas=Natur&rounds=2")

        let (q1Screen, nextScreen1) = try await screen.waitForEvent("questionSent", from: screenCursor)
        screenCursor = nextScreen1
        let q1Text = q1Screen.firstDict?["question"] as? String ?? ""
        XCTAssertFalse(q1Text.isEmpty)
        XCTAssertEqual(q1Screen.firstDict?["area"] as? String, "Natur")

        _ = try await webPlayer.waitForEvent("questionSent", from: webCursor)
        webCursor = webPlayer.eventCount

        // Vorlesen während .question (noch nicht alle Antworten da) -> nur Frage, keine Antworten
        _ = try await getJSON("api/speak/all")
        let (speakQ1, afterSpeakQ1) = try await screen.waitForEvent("speak", from: screenCursor)
        screenCursor = afterSpeakQ1
        let spokenQ1 = speakQ1.firstDict?["text"] as? String ?? ""
        XCTAssertTrue(spokenQ1.hasPrefix("Frage:"))
        XCTAssertFalse(spokenQ1.contains("Antwort A:"))

        // Host-Spieler (*Hias) antwortet zuerst -> Spiel darf NICHT weiterschalten, solange Max fehlt
        try await hostPlayer.emit("submitAnswer", "Eine seltene Moosart")
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertFalse(
            screen.eventsSnapshot(from: screenCursor).contains { $0.name == "votingStarted" },
            "Spiel darf nicht vor der Antwort des Web-Only-Spielers zur Abstimmung wechseln"
        )

        // Web-Only-Spieler (Max) antwortet -> Abstimmung startet
        try await webPlayer.emit("submitAnswer", "Ein Nachtfalter")
        let (voteStart1, afterVoteStart1) = try await screen.waitForEvent("votingStarted", from: screenCursor)
        screenCursor = afterVoteStart1
        let options1 = voteStart1.firstDict?["lettered"] as? [[String: Any]] ?? []
        XCTAssertGreaterThanOrEqual(options1.count, 3)
        // Spoiler-Schutz: Während der Abstimmung dürfen keine Autoren auf dem Screen stehen
        XCTAssertTrue(options1.allSatisfy { $0["name"] == nil })

        // Vorlesen während .voting -> Frage UND Antworten
        _ = try await getJSON("api/speak/all")
        let (speakV1, afterSpeakV1) = try await screen.waitForEvent("speak", from: screenCursor)
        screenCursor = afterSpeakV1
        let spokenV1 = speakV1.firstDict?["text"] as? String ?? ""
        XCTAssertTrue(spokenV1.contains("Frage:"))
        XCTAssertTrue(spokenV1.contains("Antwort A:"))

        // Host (*Hias) stimmt zuerst (nicht für seine eigene Antwort) -> darf NICHT vor Max' Stimme auflösen
        let hostOption1 = try XCTUnwrap(options1.first { ($0["text"] as? String) != "Eine seltene Moosart" })
        let letterForHost = try XCTUnwrap(hostOption1["letter"] as? String)
        try await hostPlayer.emit("submitVote", letterForHost)
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertFalse(
            screen.eventsSnapshot(from: screenCursor).contains { $0.name == "revealAnswers" },
            "Spiel darf nicht vor der Stimme des Web-Only-Spielers auflösen"
        )

        // Max wählt eine Option, die nicht seine eigene Antwort ist
        let maxOption = try XCTUnwrap(options1.first { ($0["text"] as? String) != "Ein Nachtfalter" } ?? options1.first)
        let maxLetter = try XCTUnwrap(maxOption["letter"] as? String)
        try await webPlayer.emit("submitVote", maxLetter)

        let (reveal1, afterReveal1) = try await screen.waitForEvent("revealAnswers", from: screenCursor)
        screenCursor = afterReveal1
        let revealedList1 = reveal1.firstDict?["lettered"] as? [[String: Any]] ?? []
        XCTAssertEqual(revealedList1.count, options1.count)
        let realIndex1 = reveal1.firstDict?["realIndex"] as? Int ?? -1
        XCTAssertGreaterThanOrEqual(realIndex1, 0)

        _ = try await screen.waitForEvent("scoreReveal", from: screenCursor)
        _ = try await screen.waitForEvent("history", from: screenCursor)
        screenCursor = screen.eventCount

        // Spät verbundener Screen während .results darf KEIN votingStarted mehr bekommen
        let lateScreen = try await connectScreen()
        _ = try await lateScreen.waitForEvent("revealAnswers")
        XCTAssertFalse(
            lateScreen.eventsSnapshot().contains { $0.name == "votingStarted" },
            "Reconnect-Screen in .results darf kein veraltetes votingStarted erhalten"
        )

        // Max schließt das Ergebnis-Overlay ("ackResults") -> darf noch NICHT starten,
        // solange *Hias noch nicht bestätigt hat.
        try await webPlayer.emit("ackResults")
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertFalse(
            screen.eventsSnapshot(from: screenCursor).contains { $0.name == "questionSent" },
            "Runde 2 darf erst starten, wenn alle (auch *Hias) bestätigt haben"
        )

        // Jetzt bestätigt auch *Hias -> Runde 2 startet automatisch
        try await hostPlayer.emit("ackResults")
        let (q2Screen, nextScreen2) = try await screen.waitForEvent("questionSent", from: screenCursor, timeout: 6.0)
        screenCursor = nextScreen2
        let q2Text = q2Screen.firstDict?["question"] as? String ?? ""
        XCTAssertFalse(q2Text.isEmpty)
        XCTAssertNotEqual(q2Text, q1Text)

        // Runde 2 schnell durchspielen -> muss sauber zu gameEnded führen
        try await hostPlayer.emit("submitAnswer", "Ein Bergsee")
        try await webPlayer.emit("submitAnswer", "Eine Flechte")
        let (voteStart2, afterVoteStart2) = try await screen.waitForEvent("votingStarted", from: screenCursor)
        screenCursor = afterVoteStart2
        let options2 = voteStart2.firstDict?["lettered"] as? [[String: Any]] ?? []
        let hostOption2 = try XCTUnwrap(options2.first { ($0["text"] as? String) != "Ein Bergsee" })
        let hostLetter2 = try XCTUnwrap(hostOption2["letter"] as? String)
        try await hostPlayer.emit("submitVote", hostLetter2)
        let maxOption2 = try XCTUnwrap(options2.first { ($0["text"] as? String) != "Eine Flechte" } ?? options2.first)
        try await webPlayer.emit("submitVote", try XCTUnwrap(maxOption2["letter"] as? String))

        _ = try await screen.waitForEvent("revealAnswers", from: screenCursor)
        screenCursor = screen.eventCount
        try await webPlayer.emit("ackResults")
        try await hostPlayer.emit("ackResults")

        _ = try await screen.waitForEvent("gameOver", from: screenCursor, timeout: 6.0)
    }

    func testSprachenAndActivityDoNotLeakSecretQuestionViaReadAloud() async throws {
        let screen = try await connectScreen()
        let admin = TestWSClient(url: wsURL(query: "admin=1"), session: session)
        try await admin.emit("adminConnect")
        _ = try await admin.waitForEvent("adminJoined")
        _ = try await connectPlayer(name: "Max", id: "web-1")

        // 1) SPRACHEN-Runde: Vorlesen (/api/speak/all) ist blockiert; Sprach-Button (/api/speak) liefert Audio-URL
        _ = try await getJSON("api/autoplay/start?areas=SPRACHEN&rounds=1")
        var cursor = screen.eventCount
        _ = try await screen.waitForEvent("questionSent", from: 0)
        cursor = screen.eventCount

        let sprachenAll = try await getJSON("api/speak/all")
        XCTAssertEqual(sprachenAll["blocked"] as? String, "sprachen")

        _ = try await getJSON("api/speak?lang=ja-JP")
        let (speakLang, _) = try await screen.waitForEvent("speak", from: cursor)
        XCTAssertEqual(speakLang.firstDict?["language"] as? String, "ja-JP")
        XCTAssertEqual(speakLang.firstDict?["local"] as? Bool, true)
        let spokenGermanText = speakLang.firstDict?["text"] as? String ?? ""
        XCTAssertFalse(spokenGermanText.isEmpty, "SPRACHEN-Runde soll den deutschen Originalsatz mit Zielsprachen-Stimme vorlesen")

        // 2) ACTIVITY-Runde: /api/speak/all darf den geheimen Begriff in .question nicht vorlesen
        _ = try await getJSON("api/reset")
        let screen2 = try await connectScreen()
        _ = try await connectPlayer(name: "Max", id: "web-2")
        _ = try await getJSON("api/autoplay/start?areas=ACTIVITY&rounds=1")
        _ = try await screen2.waitForEvent("questionSent")
        let beforeSpeak = screen2.eventCount
        _ = try await getJSON("api/speak/all")
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertFalse(
            screen2.eventsSnapshot(from: beforeSpeak).contains { $0.name == "speak" },
            "In ACTIVITY darf während .question kein geheimer Begriff vorgelesen werden"
        )
    }

    func testActivityRoundDoesNotSkipVotingForWatchingHumanPlayer() async throws {
        let screen = try await connectScreen()
        let admin = TestWSClient(url: wsURL(query: "admin=1"), session: session)
        try await admin.emit("adminConnect")
        _ = try await admin.waitForEvent("adminJoined")

        let hostPlayer = try await connectPlayer(name: "*Hias", id: "host-act")
        let webPlayer = try await connectPlayer(name: "Max", id: "web-act")
        try await admin.emit("setBots", 1)

        var screenCursor = screen.eventCount
        _ = try await getJSON("api/autoplay/start?areas=ACTIVITY&rounds=1")

        let (qEvent, nextCursor) = try await screen.waitForEvent("questionSent", from: screenCursor)
        screenCursor = nextCursor
        let activeDict = try XCTUnwrap(qEvent.firstDict?["activityPlayer"] as? [String: Any])
        let activeName = try XCTUnwrap(activeDict["name"] as? String)
        let watcher = (activeName == "*Hias") ? webPlayer : hostPlayer

        // Nur der zuschauende Mensch (+ Bot) antwortet
        try await watcher.emit("submitAnswer", "Eine kreative Antwort")

        let (voteStart, afterVoteStart) = try await screen.waitForEvent("votingStarted", from: screenCursor)
        screenCursor = afterVoteStart
        let options = voteStart.firstDict?["lettered"] as? [[String: Any]] ?? []
        XCTAssertGreaterThanOrEqual(options.count, 2)

        // Vorlesen während .voting in ACTIVITY darf nur die Optionen vorlesen, NICHT "Frage: <Begriff>"
        _ = try await getJSON("api/speak/all")
        let (speakVoting, afterSpeakVoting) = try await screen.waitForEvent("speak", from: screenCursor)
        screenCursor = afterSpeakVoting
        let spokenVoting = speakVoting.firstDict?["text"] as? String ?? ""
        XCTAssertTrue(spokenVoting.contains("Antwort A:"))
        XCTAssertFalse(spokenVoting.contains("Frage:"), "In ACTIVITY darf vor der Auflösung der geheime Begriff nicht als Frage vorgelesen werden")

        // Lange genug warten, damit der Bot abstimmt (1.0–2.5s):
        // Abstimmung darf trotzdem NICHT beendet sein, bevor der zuschauende Mensch abstimmt!
        try await Task.sleep(nanoseconds: 2_800_000_000)
        XCTAssertFalse(
            screen.eventsSnapshot(from: screenCursor).contains { $0.name == "revealAnswers" },
            "Abstimmung darf in ACTIVITY nach Bot-Stimme nicht für zuschauende Spieler übersprungen werden"
        )

        let pick = try XCTUnwrap(options.first { ($0["text"] as? String) != "Eine kreative Antwort" } ?? options.first)
        try await watcher.emit("submitVote", try XCTUnwrap(pick["letter"] as? String))

        _ = try await screen.waitForEvent("revealAnswers", from: screenCursor)
    }

    func testAutoPlayWithOnlyBotWaitsUntilHumanPlayerJoins() async throws {
        let screen = try await connectScreen()
        let admin = TestWSClient(url: wsURL(query: "admin=1"), session: session)
        try await admin.emit("adminConnect")
        _ = try await admin.waitForEvent("adminJoined")

        try await admin.emit("setBots", 1)
        let cursor = screen.eventCount
        _ = try await getJSON("api/autoplay/start?areas=Natur&rounds=1")

        // Ohne menschlichen Spieler darf die Automatik mit nur Bots nicht loslaufen
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertFalse(
            screen.eventsSnapshot(from: cursor).contains { $0.name == "questionSent" },
            "Automatik darf ohne menschlichen Spieler nicht mit Bots allein starten"
        )

        // Sobald ein menschlicher Spieler (z. B. der Admin verspätet) beitritt, startet Runde 1
        _ = try await connectPlayer(name: "*Hias", id: "host-late")
        _ = try await screen.waitForEvent("questionSent", from: cursor)
    }

    func testSpeakAllAndDiagnosticsResultsWorkWithoutConnectedScreen() async throws {
        let admin = TestWSClient(url: wsURL(query: "admin=1"), session: session)
        try await admin.emit("adminConnect")
        _ = try await admin.waitForEvent("adminJoined")

        let player = try await connectPlayer(name: "Max", id: "web-noscreen")
        try await admin.emit("setBots", 1)
        _ = try await getJSON("api/autoplay/start?areas=Natur&rounds=1")

        // Warten, bis die Frage läuft
        try await Task.sleep(nanoseconds: 300_000_000)
        let speakQuestion = try await getJSON("api/speak/all")
        XCTAssertEqual(speakQuestion["local"] as? Bool, true)
        XCTAssertEqual(speakQuestion["host"] as? Bool, true)

        try await player.emit("submitAnswer", "Eine Antwort ohne Screen")
        let (voteStart, _) = try await player.waitForEvent("votingStarted")
        let options = voteStart.firstDict?["lettered"] as? [[String: Any]] ?? []
        let pick = try XCTUnwrap(options.first { ($0["text"] as? String) != "Eine Antwort ohne Screen" } ?? options.first)
        try await player.emit("submitVote", try XCTUnwrap(pick["letter"] as? String))

        _ = try await player.waitForEvent("revealAnswers")
        let diag = try await getJSON("api/diagnostics")
        XCTAssertEqual(diag["phase"] as? String, "results")
        XCTAssertNotNil(diag["results"] as? [String: Any], "Ergebnisse müssen in /api/diagnostics auch ohne Screen verfügbar sein")
    }

    func testAutoPlayKeepRoundEnablesAutoAdvanceWithoutResettingActiveRound() async throws {
        let player = try await connectPlayer(name: "*Hias", id: "host-keep")
        let cursor = player.eventCount
        _ = try await getJSON("api/autoplay/start?areas=Natur&rounds=2&keepRound=1")

        let (q1, _) = try await player.waitForEvent("questionSent", from: cursor)
        XCTAssertNotNil(q1.firstDict?["question"])

        // Zweiter Aufruf mit keepRound=1 während laufender Runde darf sie nicht zurücksetzen
        _ = try await getJSON("api/autoplay/start?areas=Natur&rounds=2&keepRound=1")
        let state = try await getJSON("api/autoplay")
        XCTAssertEqual(state["enabled"] as? Bool, true)
        XCTAssertEqual(state["phase"] as? String, "question")
    }

    func testRenamePlayerDuringRoundUpdatesAnswersVotesAndResults() async throws {
        let screen = try await connectScreen()
        let admin = TestWSClient(url: wsURL(query: "admin=1"), session: session)
        try await admin.emit("adminConnect")
        _ = try await admin.waitForEvent("adminJoined")

        let player = try await connectPlayer(name: "Alt", id: "rename-1")
        try await admin.emit("setBots", 1)
        var screenCursor = screen.eventCount
        _ = try await getJSON("api/autoplay/start?areas=Natur&rounds=1")

        _ = try await screen.waitForEvent("questionSent", from: screenCursor)
        screenCursor = screen.eventCount

        // Spieler antwortet als "Alt" und wird danach auf "Neu" umbenannt
        try await player.emit("submitAnswer", "Eine umbenannte Antwort")
        let (voteStart, afterVoteStart) = try await screen.waitForEvent("votingStarted", from: screenCursor)
        screenCursor = afterVoteStart

        let playerCursor = player.eventCount
        _ = try await getJSON("api/player/setname?name=Alt&new=Neu")
        let (renamed, _) = try await player.waitForEvent("nameChanged", from: playerCursor)
        XCTAssertEqual(renamed.args.first as? String, "Neu")

        let options = voteStart.firstDict?["lettered"] as? [[String: Any]] ?? []
        let pick = try XCTUnwrap(options.first { ($0["text"] as? String) != "Eine umbenannte Antwort" } ?? options.first)
        try await player.emit("submitVote", try XCTUnwrap(pick["letter"] as? String))

        let (reveal, _) = try await screen.waitForEvent("revealAnswers", from: screenCursor)
        let lettered = reveal.firstDict?["lettered"] as? [[String: Any]] ?? []
        let ownRow = lettered.first { ($0["text"] as? String) == "Eine umbenannte Antwort" }
        XCTAssertEqual(ownRow?["name"] as? String, "Neu", "Antwort-Autor in shuffled/revealAnswers muss auf 'Neu' aktualisiert sein")
        XCTAssertFalse(lettered.contains { ($0["name"] as? String) == "Alt" })
    }

    func testBrowserIndexIncludesMobileThemeAndServesScript() async throws {
        let (indexData, _) = try await session.data(from: baseURL)
        let html = String(decoding: indexData, as: UTF8.self)
        XCTAssertTrue(html.contains("/mobile-theme.js"), "Browser-Spielseite muss MobileTheme laden")

        let themeURL = URL(string: "mobile-theme.js", relativeTo: baseURL)!.absoluteURL
        let (themeData, response) = try await session.data(from: themeURL)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let script = String(decoding: themeData, as: UTF8.self)
        XCTAssertTrue(script.contains("nip-ios-theme"))
    }

    func testDynamicQRCodeReturnsValidPNG() async throws {
        let qrURL = URL(string: "NiP_QR.png", relativeTo: baseURL)!.absoluteURL
        let (data, response) = try await session.data(from: qrURL)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 200)
        XCTAssertEqual(http.value(forHTTPHeaderField: "Content-Type"), "image/png")
        XCTAssertGreaterThan(data.count, 100)
        XCTAssertEqual([UInt8](data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
    }

    func testActivityIsSkippedWhenFewerThanThreePlayers() async throws {
        let screen = try await connectScreen()
        _ = try await connectPlayer(name: "*Hias", id: "h-2p")
        _ = try await connectPlayer(name: "Max", id: "w-2p")

        let cursor = screen.eventCount
        _ = try await getJSON("api/autoplay/start?areas=ACTIVITY&rounds=1")

        let (qEvent, _) = try await screen.waitForEvent("questionSent", from: cursor)
        let area = qEvent.firstDict?["area"] as? String ?? ""
        XCTAssertFalse(area.lowercased().contains("activity"), "ACTIVITY darf bei nur 2 Spielern nicht gestartet werden")
        XCTAssertTrue(qEvent.firstDict?["activityPlayer"] is NSNull || qEvent.firstDict?["activityPlayer"] == nil)
    }
}
