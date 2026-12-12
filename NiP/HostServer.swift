//
//  HostServer.swift
//  NiP
//
//  Lokaler Spielserver für die Spielleitung: liefert die gebündelten
//  Web-Dateien aus, spricht WebSocket mit den Clients und hält den Spielzustand.
//

import Foundation
import Network
import UIKit

final class HostServer {
    struct Player {
        let id: String
        var name: String
        var color: String
        var points: Int = 0
        var isBot: Bool = false
        var offline: Bool = false
        /// Bleibt über Reconnects hinweg gleich (aus dem Client).
        var key: String = ""
    }

    private enum Phase: String {
        case lobby, question, voting, results
    }

    struct Answer {
        var names: [String]
        var text: String

        var name: String { names.first ?? "" }

        init(name: String, text: String) {
            self.names = [name]
            self.text = text
        }

        init(names: [String], text: String) {
            self.names = names
            self.text = text
        }
    }

    private static let palette = [
        "#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#00C7BE",
        "#30B0C7", "#32ADE6", "#5856D6", "#AF52DE", "#FF2D55"
    ]

    let queue = DispatchQueue(label: "de.gerald.NiP.host")

    init(ephemeralPort: Bool = false) {
        if ephemeralPort {
            self.preferredPort = nil
        }
    }

    private var listener: NWListener?
    private var heartbeat: DispatchSourceTimer?
    /// Letzter Port, damit Spieler nach einem Neustart weiterkommen.
    private var preferredPort: UInt16? = {
        let stored = UserDefaults.standard.integer(forKey: "lastHostPort")
        return stored > 0 ? UInt16(stored) : nil
    }()
    private var didFallbackFromPreferred = false
    /// Bonjour kann fehlen (Simulator, verweigerte Netzwerkfreigabe).
    /// Dann hostet der Server trotzdem – nur ohne automatische Auffindbarkeit.
    private var bonjourEnabled = true
    var onBonjourUnavailable: (() -> Void)?
    private var clients: [ObjectIdentifier: Client] = [:]
    private var removalWork: [String: DispatchWorkItem] = [:]
    private var players: [String: Player] = [:]
    private var adminID: String?

    // Runden-Zustand
    private var currentQuestion = ""
    private var currentArea = ""
    private var roundActive = false
    private var answers: [Answer] = []
    private var submitted: [String] = []
    private var realAnswer = ""
    private var shuffled: [Answer]?
    private var answersFinalized = false
    private var votes: [String: String] = [:]
    private var pointsByName: [String: Int] = [:]
    private var votingActive = false
    private var pointsCommitted = false
    private var phase: Phase = .lobby

    // Automatik-Modus
    private var autoEnabled = false
    private var autoRound = 0
    private var autoRounds = 0
    private var autoAreas: [String] = []
    private var autoUsed: Set<String> = []
    private var autoTimer: DispatchWorkItem?
    /// Spieler, die in dieser Runde die echte Antwort getippt haben.
    private var realGuesses: Set<String> = []
    /// Spieler, die das Ergebnis noch nicht bestätigt haben.
    private var ackPending: Set<String> = []
    /// Clients der Beamer-Ansicht (bekommen die Vorlese-Befehle).
    private var screenClientIDs: Set<String> = []
    /// Zuletzt erzeugte Vorlese-Audios (ID → Daten + MIME).
    private var speechAudio: [String: (data: Data, mime: String)] = [:]
    /// SPRACHEN-Runde: Punkte je Schwierigkeitsgrad der zuletzt gehörten Sprache.
    private static let sprachenPoints: [String: Int] = [
        "de-DE": 0,   // Deutsch – keine Punkte
        "en-US": 1,
        "hu-HU": 2,
        "el-GR": 4,
        "ja-JP": 5
    ]

    /// Alle aktiven Mitspieler (ohne Admin-Socket), auf deren Antwort/Stimme/Bestätigung
    /// die Automatik wartet. Spielt die Spielleitung (`*Name`) mit, zählt sie ganz normal mit;
    /// falls jemand hängt, kann die Leitung jederzeit über „Weiter“ schieben.
    private func gatingPlayers() -> [Player] {
        players.values.filter { !$0.offline && $0.id != adminID }
    }

    /// Alle Gating-Spieler, die in dieser Runde tatsächlich antworten oder abstimmen müssen
    /// (schließt den aktiven Activity-Spieler aus).
    private func expectedRoundPlayers() -> [Player] {
        let activeID = activityPlayer?["socketId"]
        return gatingPlayers().filter { $0.id != activeID }
    }

    static func areAllExpectedCompleted(expectedNames: [String], completedNames: Set<String>) -> Bool {
        guard !expectedNames.isEmpty else { return false }
        return expectedNames.allSatisfy { completedNames.contains($0) }
    }

    private func allExpectedSubmitted() -> Bool {
        Self.areAllExpectedCompleted(
            expectedNames: expectedRoundPlayers().map(\.name),
            completedNames: Set(submitted)
        )
    }

    private func allExpectedVoted() -> Bool {
        Self.areAllExpectedCompleted(
            expectedNames: expectedRoundPlayers().map(\.name),
            completedNames: Set(votes.keys)
        )
    }

    /// Spieler, die in der aktuellen Phase noch fehlen (Antwort oder Stimme).
    private func pendingPlayerNames() -> [String] {
        let activeID = activityPlayer?["socketId"]
        let activeID2 = activityPlayer?["socketId"]
        let relevant = gatingPlayers().filter {
            !$0.isBot && $0.id != activeID2
        }
        switch phase {
        case .question:
            return relevant.filter { !submitted.contains($0.name) }.map(\.name)
        case .voting:
            return relevant.filter { votes[$0.name] == nil }.map(\.name)
        case .results:
            return Array(ackPending).sorted()
        default:
            return []
        }
    }

    /// Punkte der zuletzt vorgelesenen Sprache (0 = noch nichts gehört).
    private var sprachenStagePoints = 0

    /// Gewählte Stufe der aktuellen SPRACHEN-Runde (bleibt ab der ersten
    /// Antwort fest, damit die Gruppe sich auf eine Stufe einigt).
    private var sprachenStageLanguage: String?

    /// Screen liest Text selbst (Standard) statt Audio vom Host zu bekommen.
    private var screenSpeaksLocally: Bool {
        UserDefaults.standard.object(forKey: "screenSpeaksLocally") as? Bool ?? true
    }

    /// Endstand nach „Spiel beenden" (für alle Geräte).
    private var finalStandings: [[String: Any]] = []
    private var finalBestLie: [String: Any] = [:]
    private var gameFinished = false

    /// Historie der letzten Runden (Frage + Sieger).
    private var roundHistory: [[String: Any]] = []
    /// Startzeit der aktuellen Phase (für den „keine Antwort"-Hinweis).
    private var phaseStartedAt = Date()
    /// Lautstärke der Sieger-Melodien am Screen (0…1).
    private var musicVolume: Double = 0.7

    /// Qualität der auf dem Screen installierten Stimmen (Sprachcode → 0/1/2).
    private(set) var screenVoiceQuality: [String: Int] = [:]

    /// Vorab erzeugte Sprachdateien: Schlüssel "sprache|text".
    private var speechCache: [String: (data: Data, mime: String)] = [:]
    private var speechOrder: [String] = []
    /// Beste Antwort der Activity-Runde (nur Anzeige, keine Punkte).
    private var bestAnswerLetter: String?

    /// Letztes Ergebnis für Screen-Clients, die später dazukommen.
    private var lastResults: [String: Any]?
    /// Spieler, die die KI-Verfeinerung nutzen dürfen.
    private var aiUsers: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "nip.aiUsers") ?? [])
    private var usedTerms: [String] = []
    private var activityPlayer: [String: String]?
    private var activityCandidates: [String] = []
    /// Reihenfolge für Activity: jeder einmal, dann neu mischen.
    private var activityQueue: [String] = []
    private var lastActivityName: String?

    private(set) var port: UInt16 = 0

    var onReady: ((UInt16) -> Void)?
    var onFailure: ((String) -> Void)?
    var onPlayersChanged: (() -> Void)?

    // MARK: - Start/Stop

    func start() {
        queue.async { self.startLocked() }
    }

    func stop(completion: (() -> Void)? = nil) {
        queue.async {
            self.heartbeat?.cancel()
            self.heartbeat = nil
            self.listener?.cancel()
            self.listener = nil
            for client in self.clients.values { client.connection.cancel() }
            self.clients.removeAll()
            self.players.removeAll()
            self.adminID = nil
            self.port = 0
            completion?()
        }
    }

    private func startLocked() {
        guard listener == nil else { return }
        // Bei jedem Start neu versuchen – vielleicht wurde die Freigabe
        // inzwischen erteilt.
        bonjourEnabled = true

        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        parameters.allowLocalEndpointReuse = true

        do {
            // Fester Port, damit die Adresse im QR-Code und im TXT-Record steht.
            let endpoint = preferredPort.flatMap { NWEndpoint.Port(rawValue: $0) } ?? .any
            let listener = try NWListener(using: parameters, on: endpoint)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, listener === self.listener else { return }
                switch state {
                case .ready:
                    if let port = listener.port?.rawValue {
                        self.port = port
                        UserDefaults.standard.set(Int(port), forKey: "lastHostPort")
                        if self.bonjourEnabled {
                            listener.service = NWListener.Service(
                                name: "NiP-\(HostServer.deviceName)",
                                type: "_nip._tcp",
                                domain: nil,
                                txtRecord: HostServer.serviceTXTRecord(port: port))
                        }
                        DispatchQueue.main.async { self.onReady?(port) }
                    }
                case .failed(let error):
                    let nsError = error as NSError
                    self.listener = nil
                    self.port = 0

                    // Bonjour nicht verfügbar (-65563 ServiceNotRunning):
                    // ohne Ankündigung weiterlaufen, damit das Spiel per
                    // Adresse/QR trotzdem funktioniert.
                    if self.bonjourEnabled, nsError.code == -65563 {
                        self.bonjourEnabled = false
                        DispatchQueue.main.async { self.onBonjourUnavailable?() }
                        self.startLocked()
                        return
                    }

                    DispatchQueue.main.async { self.onFailure?(error.localizedDescription) }

                case .cancelled:
                    self.listener = nil
                    self.port = 0
                default:
                    break
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }

            // Zuerst zuweisen, dann starten: sonst verwirft der Guard im
            // State-Handler das erste .ready-Event (listener === self.listener).
            self.listener = listener
            listener.start(queue: queue)
            self.restoreLocked()
            self.startHeartbeat()
        } catch {
            DispatchQueue.main.async { self.onFailure?(error.localizedDescription) }
        }
    }

    private static func serviceTXTRecord(port: UInt16) -> Data? {
        guard let ip = NetworkInfo.lanAddress() else { return nil }
        var record = NWTXTRecord()
        record["url"] = "http://\(ip):\(port)"
        record["name"] = HostServer.displayName
        #if targetEnvironment(simulator)
        record["device"] = "Simulator"
        #else
        record["device"] = UIDevice.current.model
        #endif
        return record.data
    }

    /// Die Web-Oberfläche zeigt „Verbunden“ erst nach einem `ping`.
    private func startHeartbeat() {
        heartbeat?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 5)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            for client in self.clients.values where client.isWebSocket {
                self.send(event: "ping", payload: [], to: client)
            }
        }
        timer.resume()
        heartbeat = timer
    }

    /// iOS 16+ liefert bei UIDevice.name nur noch "iPhone"/"iPad".
    /// Deshalb der eigene, in den Einstellungen hinterlegte Name.
    private static var deviceName: String {
        let stored = UserDefaults.standard.string(forKey: "hostDisplayName")?
            .trimmingCharacters(in: .whitespaces)
        let name = (stored?.isEmpty == false ? stored! : UIDevice.current.model)
        let cleaned = name.replacingOccurrences(of: " ", with: "-")
        return cleaned.isEmpty ? "iPad" : cleaned
    }

    private static var displayName: String {
        let stored = UserDefaults.standard.string(forKey: "hostDisplayName")?
            .trimmingCharacters(in: .whitespaces)
        return (stored?.isEmpty == false ? stored! : UIDevice.current.model)
    }

    // MARK: - Verbindungen

    private final class Client {
        let id: String
        let connection: NWConnection
        var isWebSocket = false
        var buffer: [UInt8] = []

        init(id: String, connection: NWConnection) {
            self.id = id
            self.connection = connection
        }
    }

    private func accept(_ connection: NWConnection) {
        let client = Client(id: UUID().uuidString, connection: connection)
        clients[ObjectIdentifier(connection)] = client

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.drop(client)
            default: break
            }
        }

        connection.start(queue: queue)
        receive(on: client)
    }

    private func receive(on client: Client) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self] data, _, isComplete, error in
            guard let self else { return }

            if let data, !data.isEmpty {
                client.buffer.append(contentsOf: data)
                self.process(client)
            }

            if isComplete || error != nil {
                self.drop(client)
            } else {
                self.receive(on: client)
            }
        }
    }

    private func drop(_ client: Client) {
        clients[ObjectIdentifier(client.connection)] = nil
        screenClientIDs.remove(client.id)
        client.connection.cancel()

        if var player = players[client.id] {
            player.offline = true
            players[client.id] = player
            ackPending.remove(player.name)
            scheduleAdvanceIfEveryoneReady()
            if adminID == client.id { adminID = nil }
            scheduleRemoval(name: player.name)
            broadcastPlayers()
            broadcastSubmitted()
            persist()
            DispatchQueue.main.async { self.onPlayersChanged?() }
        }
    }

    // MARK: - HTTP / WebSocket

    private func process(_ client: Client) {
        if client.isWebSocket {
            for frame in WebSocketFraming.drain(buffer: &client.buffer) {
                switch frame {
                case .text(let text):
                    handle(message: text, from: client)
                case .ping(let data):
                    client.connection.send(content: WebSocketFraming.pong(data), completion: .idempotent)
                case .close:
                    drop(client)
                default:
                    break
                }
            }
            return
        }

        guard let headerRange = Self.headerEnd(in: client.buffer) else { return }
        let headerBytes = Array(client.buffer[0..<headerRange.lowerBound])
        client.buffer.removeFirst(headerRange.upperBound)

        let lines = String(decoding: headerBytes, as: UTF8.self).components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return }
        let parts = requestLine.components(separatedBy: " ")
        guard parts.count >= 2 else { return }

        let method = parts[0]
        let target = parts[1]
        let path = target.components(separatedBy: "?").first ?? target

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[String(line[line.startIndex..<colon]).lowercased()] =
                String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }

        if headers["upgrade"]?.lowercased() == "websocket" {
            let isAdmin = target.contains("admin=1")
            upgradeToWebSocket(client, key: headers["sec-websocket-key"] ?? "", isAdmin: isAdmin)
            return
        }

        guard method == "GET" else {
            respond(client, status: "405 Method Not Allowed", body: Data(), contentType: "text/plain")
            return
        }

        serve(path: path, query: Self.query(from: target), to: client)
    }

    private func upgradeToWebSocket(_ client: Client, key: String, isAdmin: Bool = false) {
        let accept = WebSocketFraming.acceptKey(for: key)
        let response = "HTTP/1.1 101 Switching Protocols\r\n"
            + "Upgrade: websocket\r\n"
            + "Connection: Upgrade\r\n"
            + "Sec-WebSocket-Accept: \(accept)\r\n\r\n"
        client.connection.send(content: Data(response.utf8), completion: .idempotent)
        client.isWebSocket = true

        // Admin-Seite meldet sich schon über die WS-URL an – so bleibt die
        // Rolle auch nach einem Reconnect erhalten.
        if isAdmin {
            adminID = client.id
            send(event: "adminJoined", payload: [], to: client)
            sendAdminList(to: client)
            send(event: "updateSubmitted", payload: [submittedPayload()], to: client)
            broadcastPlayers()
        }

        process(client)
    }

    private static func query(from target: String) -> [String: String] {
        guard let questionMark = target.firstIndex(of: "?") else { return [:] }
        let raw = target[target.index(after: questionMark)...]
        var result: [String: String] = [:]
        for pair in raw.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard let key = parts.first else { continue }
            let value = parts.count > 1 ? String(parts[1]) : ""
            result[String(key)] = value.removingPercentEncoding ?? value
        }
        return result
    }

    private func serve(path: String, query: [String: String], to client: Client) {
        let file: String
        switch path {
        case "/", "/index.html": file = "index.html"
        case "/socket.io/socket.io.js": file = "ws-client.js"
        default: file = String(path.dropFirst())
        }

        if file == "api/version" {
            let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
            let body = "{\"version\":\"\(short) (\(build)) · Web \(assetVersion)\"}"
            respond(client, status: "200 OK", body: Data(body.utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/terms/areas" {
            let body = (try? JSONSerialization.data(withJSONObject: TermPool.areas)) ?? Data("[]".utf8)
            respond(client, status: "200 OK", body: body, contentType: "application/json")
            return
        }

        if file == "api/ai/users" {
            let body = (try? JSONSerialization.data(withJSONObject: Array(aiUsers))) ?? Data("[]".utf8)
            respond(client, status: "200 OK", body: body, contentType: "application/json")
            return
        }

        if file == "api/ai/user" {
            let name = query["name"] ?? ""
            let allow = (query["allow"] ?? "1") == "1"
            guard !name.isEmpty else {
                respond(client, status: "400 Bad Request", body: Data("{}".utf8),
                        contentType: "application/json")
                return
            }
            if allow { aiUsers.insert(name) } else { aiUsers.remove(name) }
            UserDefaults.standard.set(Array(aiUsers), forKey: "nip.aiUsers")
            notifyAIStatus(for: name)
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/speak" {
            let languageCode = query["lang"] ?? "de-DE"
            let text = spokenText(for: currentQuestion, code: languageCode)
            let language = SpeechService.languages.first { $0.code == languageCode }
                ?? SpeechService.languages[0]

            if isSprachenRound, let points = Self.sprachenPoints[language.code] {
                // Solange noch keine Antwort vorliegt, darf die Stufe gewechselt
                // werden; danach gilt die vereinbarte Stufe für die Runde.
                if answers.isEmpty && submitted.isEmpty {
                    sprachenStagePoints = points
                    sprachenStageLanguage = language.code
                }
            }

            // Screen spricht lokal (sofort, ohne Cloud) – kein Audio-Streaming.
            let screens = screenClientIDs.count
            respond(client, status: "200 OK",
                    body: Data("{\"queued\":true,\"screens\":\(screens),\"host\":\(screens == 0)}".utf8),
                    contentType: "application/json")

            guard !text.isEmpty else { return }

            // Ohne verbundenen Screen spricht das Host-Gerät selbst mit der Zielsprachen-Stimme.
            if screens == 0 {
                lastSpeakDebug = "host \(language.code) (kein Screen)"
                DispatchQueue.main.async {
                    SpeechService.shared.speakSystemOnly(text, language: language)
                }
                return
            }

            broadcastToScreens(event: "speakStop", payload: [[String: Any]()])

            // Vorproduziertes Paket? Dann sofort (ohne Erzeugung) abspielen.
            if let bundled = bundledSpeechPath(text, language.code) {
                lastSpeakDebug = "bundle \(bundled)"
                broadcastToScreens(event: "speak", payload: [[
                    "text": "",
                    "language": language.code,
                    "url": "/" + bundled
                ]])
                return
            }

            lastSpeakDebug = "live \(language.code) (kein Paket)"
            broadcastToScreens(event: "speak", payload: [[
                "text": text,
                "language": language.code,
                "local": true
            ]])
            return
        }

        if file == "api/player/setname" {
            let oldName = query["name"] ?? ""
            let newName = (query["new"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !oldName.isEmpty, !newName.isEmpty else {
                respond(client, status: "400 Bad Request", body: Data("{}".utf8),
                        contentType: "application/json")
                return
            }
            renamePlayer(from: oldName, to: String(newName.prefix(10)))
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/player/rename" {
            let name = query["name"] ?? ""
            guard !name.isEmpty else {
                respond(client, status: "400 Bad Request", body: Data("{}".utf8),
                        contentType: "application/json")
                return
            }
            if let entry = players.first(where: { $0.value.name == name }) {
                if let target = clients.values.first(where: { $0.id == entry.key }) {
                    send(event: "renameRequired", payload: [[String: Any]()], to: target)
                }
                players[entry.key] = nil
                pointsByName[name] = nil
                ackPending.remove(name)
                scheduleRemoval(name: name)
                broadcastPlayers()
                broadcastSubmitted()
                broadcast(event: "pointsUpdate", payload: [pointsByName])
                persist()
            }
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/cleanup" {
            let removeIDs = players.filter { $0.value.offline || $0.value.isBot }.map(\.key)
            for id in removeIDs {
                if let player = players[id] {
                    ackPending.remove(player.name)
                    pointsByName[player.name] = nil
                    scheduleRemoval(name: player.name)
                }
                players[id] = nil
            }
            broadcastPlayers()
            broadcastSubmitted()
            autoUsed.removeAll()
            persist()
            respond(client, status: "200 OK",
                    body: Data("{\"removed\":\(removeIDs.count)}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/abort" {
            abortRound()
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/finish" {
            finishGame()
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/musicvolume" {
            let value = min(1, max(0, Double(query["value"] ?? "0.7") ?? 0.7))
            musicVolume = value
            UserDefaults.standard.set(value, forKey: "nip.musicVolume")
            broadcast(event: "musicVolume", payload: [["value": value]])
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/screenvoices" {
            if let map = query["map"], !map.isEmpty {
                var parsed: [String: Int] = [:]
                for pair in map.split(separator: ",") {
                    let parts = pair.split(separator: ":")
                    if parts.count == 2, let value = Int(parts[1]) {
                        parsed[String(parts[0])] = value
                    }
                }
                let result = parsed
                queue.async { [weak self] in self?.screenVoiceQuality = result }
            }
            respond(client, status: "200 OK", body: Data("{}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/tts/test" {
            Task { [weak self] in
                let started = Date()
                let data = await GeminiSpeech.shared.fetchAudio("Hallo, das ist ein Test.")
                guard let self else { return }
                self.queue.async {
                    let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
                    var json: String
                    if let data {
                        json = "{\"ok\":true,\"bytes\":\(data.count),\"seconds\":\(seconds)}"
                    } else {
                        let reason = GeminiSpeech.shared.lastError ?? "unbekannt"
                        json = "{\"ok\":false,\"error\":\(Self.jsonString(reason)),\"seconds\":\(seconds)}"
                    }
                    self.respond(client, status: "200 OK", body: Data(json.utf8),
                                 contentType: "application/json")
                }
            }
            return
        }

        if file == "api/speak/all" {
            // Stop-Anforderung: Wiedergabe am Screen und am Host abbrechen.
            if (query["stop"] ?? "0") == "1" {
                broadcastToScreens(event: "speakStop", payload: [[String: Any]()])
                DispatchQueue.main.async { SpeechService.shared.stop() }
                respond(client, status: "200 OK", body: Data("{\"stopped\":true}".utf8),
                        contentType: "application/json")
                return
            }

            // In SPRACHEN-Runden wird der Satz niemals über „Vorlesen" gelesen.
            if isSprachenRound {
                respond(client, status: "200 OK",
                        body: Data("{\"blocked\":\"sprachen\"}".utf8),
                        contentType: "application/json")
                return
            }

            let languageCode = query["lang"] ?? "de-DE"
            let language = SpeechService.languages.first { $0.code == languageCode }
                ?? SpeechService.languages[0]
            let chunks = SpeechService.chunks(of: readAllText())
            guard !chunks.isEmpty else {
                respond(client, status: "200 OK", body: Data("{}".utf8),
                        contentType: "application/json")
                return
            }

            // Ohne verbundenen Screen spricht der Host direkt selbst.
            if screenClientIDs.isEmpty {
                let fullText = readAllText()
                lastSpeakDebug = "host \(languageCode) (kein Screen)"
                respond(client, status: "200 OK",
                        body: Data("{\"local\":true,\"host\":true}".utf8),
                        contentType: "application/json")
                DispatchQueue.main.async {
                    SpeechService.shared.speak(fullText, language: language)
                }
                return
            }

            // Screen liest direkt am Gerät: Text schicken, kein Audio-Streaming.
            if screenSpeaksLocally {
                let fullText = readAllText()
                respond(client, status: "200 OK",
                        body: Data("{\"local\":true}".utf8),
                        contentType: "application/json")
                broadcastToScreens(event: "speak", payload: [[
                    "text": fullText,
                    "language": languageCode,
                    "local": true
                ]])
                return
            }

            // Sofort antworten – die Sätze werden anschließend gestreamt.
            respond(client, status: "200 OK",
                    body: Data("{\"streaming\":true,\"total\":\(chunks.count)}".utf8),
                    contentType: "application/json")

            Task { [weak self] in
                guard let self else { return }
                // Nach einem Fehlschlag nicht für jedes Stück erneut warten.
                var remoteAllowed = true
                for (index, chunk) in chunks.enumerated() {
                    let result = await SpeechService.shared.audioForChunk(chunk, language: language,
                                                                         allowRemote: remoteAllowed)
                    if result.fallback { remoteAllowed = false }
                    self.queue.async {
                        guard let data = result.data else {
                            self.broadcastToScreens(event: "speakChunk", payload: [[
                                "index": index,
                                "total": chunks.count,
                                "error": true,
                                "reason": result.reason ?? "keine Audiodaten"
                            ]])
                            return
                        }
                        let speechID = UUID().uuidString
                        self.speechAudio[speechID] = (data, result.mime)
                        self.speechOrder.append(speechID)
                        while self.speechOrder.count > 8 {
                            let old = self.speechOrder.removeFirst()
                            self.speechAudio[old] = nil
                        }
                        self.broadcastToScreens(event: "speakChunk", payload: [[
                            "index": index,
                            "total": chunks.count,
                            "url": "/api/speech/" + speechID,
                            "fallback": result.fallback,
                            "reason": result.reason ?? ""
                        ]])
                    }
                }
                self.queue.async {
                    self.broadcastToScreens(event: "speakDone", payload: [["total": chunks.count]])
                }
            }
            return
        }

        if file.hasPrefix("api/speech/") {
            let speechID = String(file.dropFirst("api/speech/".count))
            guard let entry = speechAudio[speechID] else {
                respond(client, status: "404 Not Found", body: Data(), contentType: "text/plain")
                return
            }
            respond(client, status: "200 OK", body: entry.data, contentType: entry.mime)
            return
        }

        if file == "api/nextquestion" {
            sendFreshQuestion()
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/answer" {
            let payload: [String: Any] = [
                "question": currentQuestion,
                "answer": realAnswer,
                "hasAnswer": !realAnswer.isEmpty
            ]
            let body = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
            respond(client, status: "200 OK", body: body, contentType: "application/json")
            return
        }

        if file == "api/session" {
            let body = Data("{\"session\":\"\(sessionID)\"}".utf8)
            respond(client, status: "200 OK", body: body, contentType: "application/json")
            return
        }

        if file == "api/advance" {
            advanceAny()
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/reset" {
            fullReset()
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/bots" {
            let count = max(0, min(8, Int(query["count"] ?? "") ?? 0))
            ensureBots(count)
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/player/points" {
            let name = query["name"] ?? ""
            let delta = Int(query["delta"] ?? "") ?? 0
            adjustPoints(name: name, delta: delta)
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/player/remove" {
            removePlayer(named: query["name"] ?? "")
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/autoplay" {
            let body = (try? JSONSerialization.data(withJSONObject: autoplayState())) ?? Data("{}".utf8)
            respond(client, status: "200 OK", body: body, contentType: "application/json")
            return
        }

        if file == "api/autoplay/start" {
            let areas = (query["areas"] ?? "").split(separator: ",").map(String.init)
            // 0 = freies Spiel ohne Ende
            let rounds = max(0, min(50, Int(query["rounds"] ?? "") ?? 5))
            let keepRound = (query["keepRound"] ?? "0") == "1"
            startAutoPlay(areas: areas, rounds: rounds, keepCurrentRound: keepRound)
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/autoplay/advance" {
            autoAdvance()
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/autoplay/stop" {
            stopAutoPlay()
            respond(client, status: "200 OK", body: Data("{\"ok\":true}".utf8),
                    contentType: "application/json")
            return
        }

        if file == "api/diagnostics" {
            let body = (try? JSONSerialization.data(withJSONObject: diagnostics())) ?? Data("{}".utf8)
            respond(client, status: "200 OK", body: body, contentType: "application/json")
            return
        }

        if file == "api/players" {
            let body = (try? JSONSerialization.data(withJSONObject: statusList())) ?? Data("[]".utf8)
            respond(client, status: "200 OK", body: body, contentType: "application/json")
            return
        }

        if file == "NiP_QR.png" || file == "qr-code.png" || file == "api/qr.png" {
            let host = NetworkInfo.lanAddress() ?? "127.0.0.1"
            let url = "http://\(host):\(port)"
            if let png = QRCodeView.qrPNGData(for: url) {
                respond(client, status: "200 OK", body: png, contentType: "image/png")
                return
            }
        }

        if file == "mobile-theme.js" {
            respond(client, status: "200 OK",
                    body: Data(MobileTheme.scriptSource.utf8),
                    contentType: "text/javascript; charset=utf-8")
            return
        }

        if file == "state" {
            respond(client, status: "200 OK", body: Data("{}".utf8),
                    contentType: "application/json")
            return
        }

        guard let data = WebAssets.data(for: file) else {
            respond(client, status: "404 Not Found", body: Data("Not found".utf8),
                    contentType: "text/plain")
            return
        }

        if file.hasSuffix("html") || file.hasSuffix("htm") {
            if var html = String(data: data, encoding: .utf8) {
                if file == "index.html" {
                    let tag = "<script src=\"/mobile-theme.js?v=\(assetVersion)\"></script>"
                    html = html.replacingOccurrences(of: "</body>", with: tag + "\n</body>")
                }
                respondHTML(client, html: cacheBusted(html), contentType: WebAssets.mimeType(for: file))
                return
            }
        }

        respond(client, status: "200 OK", body: data, contentType: WebAssets.mimeType(for: file))
    }

    /// Version der mitgelieferten Web-Dateien (Änderungszeit der letzten Datei).
    /// Wird an alle Skript-URLs gehängt, damit Browser keine alte Version cachen.
    private lazy var assetVersion: String = {
        let names = ["app-core.js", "app-ui.js", "app-admin.js", "app-game.js",
                     "app-bootstrap.js", "ws-client.js", "screen.js", "terms.js"]
        var newest = Date.distantPast
        for name in names {
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            if let url = Bundle.main.url(forResource: base, withExtension: ext),
               let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                newest = max(newest, date)
            }
        }
        return String(Int(newest.timeIntervalSince1970))
    }()

    /// Hängt ?v=<assetVersion> an lokale Skripte/Styles in HTML-Seiten.
    private func cacheBusted(_ html: String) -> String {
        let pattern = "(src|href)=\"/([^\"?]+\\.(?:js|css))(?:\\?[^\"]*)?\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return html }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        return regex.stringByReplacingMatches(
            in: html,
            range: range,
            withTemplate: "$1=\"/$2?v=\(assetVersion)\""
        )
    }

    /// HTML-Antwort: räumt zusätzlich den Browser-Cache (Clear-Site-Data),
    /// damit nie eine alte Web-Version aus dem Cache geladen wird.
    private func respondHTML(_ client: Client, html: String, contentType: String) {
        let body = Data(html.utf8)
        var header = "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Cache-Control: no-store, no-cache, must-revalidate, max-age=0\r\n"
        header += "Pragma: no-cache\r\n"
        header += "Expires: 0\r\n"
        header += "Clear-Site-Data: \"cache\"\r\n"
        header += "Connection: close\r\n\r\n"

        var payload = Data(header.utf8)
        payload.append(body)
        client.connection.send(content: payload, completion: .contentProcessed { _ in
            client.connection.cancel()
        })
    }

    private func respond(_ client: Client, status: String, body: Data, contentType: String) {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Cache-Control: no-store, no-cache, must-revalidate, max-age=0\r\n"
        header += "Pragma: no-cache\r\n"
        header += "Expires: 0\r\n"
        header += "Connection: close\r\n\r\n"

        var payload = Data(header.utf8)
        payload.append(body)
        client.connection.send(content: payload, completion: .contentProcessed { _ in
            client.connection.cancel()
        })
    }

    private static func headerEnd(in buffer: [UInt8]) -> Range<Int>? {
        guard buffer.count >= 4 else { return nil }
        for index in 0...(buffer.count - 4) where
            buffer[index] == 13 && buffer[index + 1] == 10 &&
            buffer[index + 2] == 13 && buffer[index + 3] == 10 {
            return index..<(index + 4)
        }
        return nil
    }

    // MARK: - Protokoll

    private func handle(message: String, from client: Client) {
        guard let data = message.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = object["e"] as? String else { return }

        let args = object["d"] as? [Any] ?? []
        let payload = args.first

        switch event {
        case "playerJoin":
            let dict = payload as? [String: Any]
            join(name: (dict?["playerName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                 key: dict?["playerId"] as? String ?? "",
                 client: client)

        case "adminConnect":
            adminID = client.id
            send(event: "adminJoined", payload: [], to: client)
            sendAdminList(to: client)
            broadcastPlayers()
            send(event: "updateSubmitted", payload: [submittedPayload()], to: client)

        case "screenConnect":
            screenClientIDs.insert(client.id)
            send(event: "updatePlayers", payload: [playerList()], to: client)
            send(event: "updateSubmitted", payload: [submittedPayload()], to: client)
            send(event: "pointsUpdate", payload: [pointsByName], to: client)
            if !currentQuestion.isEmpty {
                send(event: "questionSent", payload: [questionPayload()], to: client)
            }
            if votingActive {
                send(event: "votingStarted", payload: [votingStartedPayload()], to: client)
                send(event: "votingUpdate", payload: [votingUpdatePayload()], to: client)
            }
            if phase == .results, let lastResults {
                send(event: "revealAnswers", payload: [lastResults], to: client)
            }

        case "sendQuestion":
            guard client.id == adminID else { return }
            sendQuestion(payload)

        case "submitAnswer":
            guard client.id != adminID, let text = payload as? String else { return }
            submitAnswer(text, from: client)

        case "submitRealAnswer":
            guard client.id == adminID, let text = payload as? String else { return }
            realAnswer = text.trimmingCharacters(in: .whitespacesAndNewlines)
            pointsCommitted = false

            // Hat schon jemand exakt diese Antwort getippt? Dann ist das ein
            // Treffer und die Doppel-Option verschwindet (nur vor der Abstimmung).
            if !votingActive {
                let target = Self.normalized(realAnswer)
                if let match = answers.first(where: { Self.normalized($0.text) == target }) {
                    answers.removeAll { $0.name == match.name }
                    submitted.removeAll { $0 == match.name }
                    awardRealGuess(name: match.name)
                }
            }

            rebuildShuffled()
            broadcast(event: "updateSubmitted", payload: [submittedPayload()])
            persist()

        case "startVoting":
            guard client.id == adminID else { return }
            startVoting()

        case "submitVote":
            guard client.id != adminID, let letter = payload as? String else { return }
            submitVote(letter, from: client)

        case "presentResults":
            guard client.id == adminID else { return }
            presentResults()

        case "endVoting":
            guard client.id == adminID else { return }
            votingActive = false
            broadcast(event: "votingEnded", payload: [[String: Any]()])

        case "newRound":
            guard client.id == adminID else { return }
            resetRoundState()
            broadcast(event: "adminReset", payload: [[String: Any]()])

        case "adminReset":
            guard client.id == adminID else { return }
            resetRoundState()
            votes.removeAll()
            pointsByName.removeAll()
            for key in players.keys { players[key]?.points = 0 }
            broadcast(event: "pointsUpdate", payload: [pointsByName])
            broadcast(event: "adminReset", payload: [[String: Any]()])
            persist()

        case "setBots":
            guard client.id == adminID else { return }
            ensureBots((payload as? Int) ?? Int((payload as? NSNumber)?.intValue ?? 0))

        case "setPlayerPoints":
            guard client.id == adminID,
                  let dict = payload as? [String: Any],
                  let playerID = dict["playerId"] as? String,
                  let value = (dict["points"] as? NSNumber)?.intValue,
                  var player = players[playerID] else { return }
            player.points = max(0, value)
            players[playerID] = player
            pointsByName[player.name] = player.points
            broadcast(event: "pointsUpdate", payload: [pointsByName])
            persist()

        case "resetPoints":
            guard client.id == adminID else { return }
            pointsByName.removeAll()
            pointsCommitted = false
            for key in players.keys { players[key]?.points = 0 }
            broadcast(event: "pointsUpdate", payload: [pointsByName])

        case "termUsed":
            if let dict = payload as? [String: Any], let term = dict["term"] as? String {
                usedTerms.append(term)
            }

        case "ping":
            send(event: "ping", payload: [], to: client)

        case "pong":
            break

        case "activityDone":
            guard isActiveActivityPlayer(client) else { return }
            let activeID = activityPlayer?["socketId"] ?? ""
            let expectedNames = players.values
                .filter { !$0.offline && $0.id != adminID && $0.id != activeID }
                .map(\.name)
            // Erst weiterschalten, wenn wirklich alle anderen geantwortet haben.
            guard votingOptionCount >= minimumAnswersForVoting,
                  Self.areAllExpectedCompleted(expectedNames: expectedNames, completedNames: Set(submitted)) else {
                sendActivityStatus()
                return
            }
            advanceAny()

        case "bestAnswer":
            guard isActiveActivityPlayer(client), let letter = payload as? String else { return }
            let chosen = letter.uppercased()
            bestAnswerLetter = chosen
            let author = currentAnswerList().enumerated().first {
                String(UnicodeScalar(UInt8(65 + $0.offset))) == chosen
            }?.element.name ?? ""
            broadcast(event: "bestAnswerChosen",
                      payload: [["letter": chosen, "name": author]])

        case "aiSuggest":
            guard let keywords = payload as? String,
                  let player = players[client.id],
                  aiUsers.contains(player.name),
                  !currentQuestion.isEmpty else { return }
            requestAISuggestion(keywords: keywords, question: currentQuestion, area: currentArea, for: client)

        case "ackResults":
            if let player = players[client.id] {
                ackPending.remove(player.name)
                scheduleAdvanceIfEveryoneReady()
            }

        default:
            break
        }
    }

    // MARK: - Spieler

    private func join(name rawName: String, key: String, client: Client) {
        // Namen sind auf 10 Zeichen begrenzt.
        let name = String(rawName.prefix(10))
        guard !name.isEmpty else {
            send(event: "error", payload: ["Bitte einen Namen eingeben!"], to: client)
            return
        }

        // Gleicher Name von einem anderen Gerät: ablehnen, solange der
        // andere online ist. Reconnect über die Kennung bleibt erlaubt.
        if !key.isEmpty, players.values.contains(where: { $0.key == key }) == false,
           let taken = players.values.first(where: { $0.name == name }), !taken.offline {
            send(event: "error",
                 payload: ["Der Name „\(name)“ ist schon vergeben. Bitte wähle einen anderen."],
                 to: client)
            return
        }

        // Reconnect: gleiche Kennung (oder gleicher Name) übernimmt Punkte,
        // Farbe und laufende Antworten.
        var carriedPoints = pointsByName[name] ?? 0
        var carriedColor: String?
        let match = key.isEmpty
            ? players.first(where: { $0.value.name == name })
            : players.first(where: { $0.value.key == key }) ?? players.first(where: { $0.value.name == name })

        if let existing = match {
            carriedPoints = existing.value.points
            carriedColor = existing.value.color
            players[existing.key] = nil
            removalWork[existing.value.name]?.cancel()
            removalWork[existing.value.name] = nil
        }

        let used = Set(players.values.map(\.color))
        let color = carriedColor ?? Self.palette.first { !used.contains($0) } ?? Self.palette[0]

        players[client.id] = Player(id: client.id, name: name, color: color,
                                    points: carriedPoints, key: key.isEmpty ? name : key)

        pointsByName[name] = carriedPoints

        send(event: "joinedRoom", payload: [["isHost": false]], to: client)
        send(event: "clientId", payload: [client.id], to: client)
        send(event: "aiStatus", payload: [["allowed": aiUsers.contains(players[client.id]?.name ?? "")]], to: client)
        sendSnapshot(to: client)

        broadcastPlayers()
        broadcastSubmitted()
        persist()
        DispatchQueue.main.async { self.onPlayersChanged?() }

        // Wartete die Automatik auf den ersten menschlichen Spieler, jetzt Runde 1 starten.
        if autoEnabled, phase == .lobby, !roundActive, hasOnlineHumanPlayer {
            autoNextRound()
        }
    }

    /// Schickt einem (wieder) verbundenen Client den kompletten Spielstand.
    private func sendSnapshot(to client: Client) {
        send(event: "updatePlayers", payload: [playerList()], to: client)
        send(event: "updateSubmitted", payload: [submittedPayload()], to: client)
        send(event: "pointsUpdate", payload: [pointsByName], to: client)

        guard phase != .lobby, roundActive else { return }
        send(event: "questionSent", payload: [questionPayload()], to: client)

        if phase == .voting {
            send(event: "votingStarted", payload: [votingStartedPayload()], to: client)
        }

        if phase == .results {
            let list = currentAnswerList()
            let realIndex = list.firstIndex { $0.name == "Echte Definition" } ?? -1
            send(event: "revealAnswers",
                 payload: [["lettered": lettered(from: list), "realIndex": realIndex]],
                 to: client)
        }
    }

    private func scheduleRemoval(name: String) {
        removalWork[name]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard let entry = self.players.first(where: { $0.value.name == name && $0.value.offline })
            else { return }
            self.players[entry.key] = nil
            self.submitted.removeAll { $0 == name }
            self.votes[name] = nil
            self.removalWork[name] = nil
            self.broadcastPlayers()
            self.broadcastSubmitted()
            DispatchQueue.main.async { self.onPlayersChanged?() }
        }
        removalWork[name] = work
        queue.asyncAfter(deadline: .now() + 1800, execute: work)
    }

    /// Benennt einen Spieler um (durch die Spielleitung), inklusive Punkte,
    /// Stimmen, Antworten und laufender Statusdaten.
    private func renamePlayer(from oldName: String, to newName: String) {
        let target = String(newName.prefix(10))
        guard !target.isEmpty, target != oldName else { return }
        guard !players.values.contains(where: { $0.name == target }) else { return }
        guard let entry = players.first(where: { $0.value.name == oldName }) else { return }

        var player = entry.value
        player.name = target
        players[entry.key] = player

        if let points = pointsByName.removeValue(forKey: oldName) { pointsByName[target] = points }
        if let index = submitted.firstIndex(of: oldName) { submitted[index] = target }
        if let vote = votes.removeValue(forKey: oldName) { votes[target] = vote }
        if realGuesses.remove(oldName) != nil { realGuesses.insert(target) }
        for index in answers.indices {
            if let nameIndex = answers[index].names.firstIndex(of: oldName) {
                answers[index].names[nameIndex] = target
            }
        }
        if var list = shuffled {
            for index in list.indices {
                if let nameIndex = list[index].names.firstIndex(of: oldName) {
                    list[index].names[nameIndex] = target
                }
            }
            shuffled = list
        }
        if ackPending.remove(oldName) != nil { ackPending.insert(target) }
        if activityPlayer?["name"] == oldName { activityPlayer?["name"] = target }
        activityCandidates = activityCandidates.map { $0 == oldName ? target : $0 }
        activityQueue = activityQueue.map { $0 == oldName ? target : $0 }
        if lastActivityName == oldName { lastActivityName = target }
        if aiUsers.remove(oldName) != nil {
            aiUsers.insert(target)
            UserDefaults.standard.set(Array(aiUsers), forKey: "nip.aiUsers")
        }
        if var results = lastResults, phase == .results {
            let list = currentAnswerList()
            results["lettered"] = lettered(from: list)
            results["realGuesses"] = Array(realGuesses)
            lastResults = results
            broadcast(event: "revealAnswers", payload: [results])
        }
        removalWork[oldName]?.cancel()
        removalWork[oldName] = nil

        // Client informieren, damit er den neuen Namen speichert.
        if let targetClient = clients.values.first(where: { $0.id == entry.key }) {
            send(event: "nameChanged", payload: [target], to: targetClient)
        }

        broadcastPlayers()
        broadcastSubmitted()
        broadcast(event: "pointsUpdate", payload: [pointsByName])
        if phase == .voting {
            broadcast(event: "votingUpdate", payload: [votingUpdatePayload()])
        }
        sendLettereAnswers(to: adminClient())
        DispatchQueue.main.async { self.onPlayersChanged?() }
        persist()
    }

    private func playersExcludingAdmin() -> [Player] {
        players.values.filter { $0.id != adminID }
    }

    /// Kennzeichnet eine Sitzung – bleibt über Neustarts gleich und ändert sich
    /// nur beim Komplett-Reset.
    private var sessionID: String = {
        let key = "nip.session.id"
        if let stored = UserDefaults.standard.string(forKey: key) { return stored }
        let fresh = UUID().uuidString
        UserDefaults.standard.set(fresh, forKey: key)
        return fresh
    }()

    /// Alles auf null: Spieler, Punkte, Runde, Automatik und Persistenz.
    private func fullReset() {
        autoEnabled = false
        autoTimer?.cancel()
        autoTimer = nil
        autoRound = 0
        autoRounds = 0
        autoAreas = []
        autoUsed = []
        ackPending = []
        autoTimer = nil

        roundActive = false
        currentQuestion = ""
        currentArea = ""
        answers = []
        submitted = []
        realAnswer = ""
        shuffled = nil
        answersFinalized = false
        votes = [:]
        pointsByName = [:]
        votingActive = false
        pointsCommitted = false
        realGuesses = []
        phase = .lobby
        activityPlayer = nil
        activityCandidates = []
        activityQueue = []
        lastActivityName = nil
        usedTerms = []

        removalWork.values.forEach { $0.cancel() }
        removalWork.removeAll()
        players.removeAll()

        aiUsers.removeAll()
        UserDefaults.standard.removeObject(forKey: "nip.aiUsers")

        let freshSession = UUID().uuidString
        UserDefaults.standard.set(freshSession, forKey: "nip.session.id")
        sessionID = freshSession

        RoomStore.clear()

        broadcast(event: "fullReset", payload: [[String: Any]()])
        DispatchQueue.main.async { self.onPlayersChanged?() }
    }

    private func notifyAIStatus(for name: String) {
        guard let player = players.values.first(where: { $0.name == name }),
              let target = clients.values.first(where: { $0.id == player.id }) else { return }
        send(event: "aiStatus", payload: [["allowed": aiUsers.contains(name)]], to: target)
    }

    /// Sendet nur an Clients der Beamer-Ansicht.
    private func broadcastToScreens(event: String, payload: [Any]) {
        for client in clients.values where client.isWebSocket && screenClientIDs.contains(client.id) {
            send(event: event, payload: payload, to: client)
        }
    }

    private(set) var lastSpeakDebug = "—"

    /// FNV-1a-Hash (identisch zum Generator-Skript für die Offline-Sprachpakete).
    private func speechHash(_ text: String) -> String {
        var hash: UInt32 = 0x811C9DC5
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 0x01000193
        }
        return String(format: "%08x", hash)
    }

    /// Vorproduziertes Audio aus dem App-Bundle (`spr-<hash>-<sprache>.mp3`).
    /// In SPRACHEN-Runden wird der deutsche Satz bewusst NICHT übersetzt,
    /// sondern mit der Stimme/Aussprache der gewählten Sprache vorgelesen.
    private func spokenText(for text: String, code: String) -> String {
        text
    }

    private func bundledSpeechPath(_ text: String, _ code: String) -> String? {
        let name = "spr-\(speechHash(text))-\(code).mp3"
        return WebAssets.url(for: name) == nil ? nil : name
    }

    private func speechKey(_ text: String, _ code: String) -> String {
        code + "|" + text
    }

    /// Vorab-Erzeugung aller Sprachen für die aktuelle Frage (Systemstimme, schnell).
    private func warmSpeechCache(for text: String) {
        guard !text.isEmpty else { return }
        let languageList = SpeechService.languages.filter { $0.isAvailable }
        Task { [weak self] in
            for language in languageList {
                let result = await SpeechService.shared.audioForChunk(text, language: language,
                                                                    allowRemote: false)
                guard let self, let data = result.data else { continue }
                self.queue.async {
                    self.speechCache[self.speechKey(text, language.code)] = (data, result.mime)
                }
            }
        }
    }

    /// Spielt die aktuelle Frage in einer Sprache ab – cache-first, sonst erzeugen.
    private func speakCurrentQuestion(on code: String) {
        let text = currentQuestion
        guard !text.isEmpty else { return }
        let language = SpeechService.languages.first { $0.code == code }
            ?? SpeechService.languages[0]
        let key = speechKey(text, language.code)

        if let entry = speechCache[key] {
            deliverSpeech(entry, language: language.code)
            return
        }

        Task { [weak self] in
            let result = await SpeechService.shared.audioForChunk(text, language: language,
                                                                allowRemote: false)
            guard let self, let data = result.data else { return }
            let entry: (data: Data, mime: String) = (data, result.mime)
            self.queue.async {
                self.speechCache[key] = entry
                self.deliverSpeech(entry, language: language.code)
            }
        }
    }

    private func deliverSpeech(_ entry: (data: Data, mime: String), language: String) {
        let speechID = UUID().uuidString
        speechAudio[speechID] = entry
        speechOrder.append(speechID)
        while speechOrder.count > 8 {
            let old = speechOrder.removeFirst()
            speechAudio[old] = nil
        }
        broadcast(event: "speak", payload: [[
            "text": "",
            "language": language,
            "url": "/api/speech/" + speechID
        ]])
    }

    /// JSON-sicheres String-Literal.
    private static func jsonString(_ value: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [value])) ?? Data("[]".utf8)
        var text = String(data: data, encoding: .utf8) ?? "[]"
        text.removeFirst()
        text.removeLast()
        return text
    }

    /// Text für die Screen-Vorlesefunktion: Frage + alle Antworten mit Buchstaben.
    /// Sind von allen Spielern Antworten eingegangen?
    private var allAnswersSubmitted: Bool {
        let activeID = activityPlayer?["socketId"] as? String
        let relevant = players.values.filter {
            !$0.offline && $0.id != adminID && $0.id != activeID
        }
        guard !relevant.isEmpty else { return false }
        return relevant.allSatisfy { submitted.contains($0.name) }
    }

    /// Text fürs Vorlesen. Antworten erst, wenn die Abstimmung/Auflösung läuft
    /// oder alle geantwortet haben – vorher nur die Frage.
    /// In ACTIVITY-Runden ist `currentQuestion` der geheime Begriff:
    /// - `.question`: gar nichts vorlesen
    /// - `.voting`: nur die Antwortoptionen (`Antwort A: …`), NICHT `Frage: <Begriff>`
    /// - `.results`: alles (Begriff + Antworten)
    private func readAllText(includeAnswers: Bool? = nil) -> String {
        guard !currentQuestion.isEmpty else { return "" }
        let isActivity = currentArea.lowercased().contains("activity")
        if includeAnswers == nil, isActivity, phase == .question {
            return ""
        }
        let withAnswers = includeAnswers ?? (phase == .voting || phase == .results || allAnswersSubmitted)
        func sentence(_ value: String) -> String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let last = trimmed.last, ".?!".contains(last) { return trimmed }
            return trimmed + "."
        }
        var text = (isActivity && phase != .results)
            ? ""
            : ("Frage: " + sentence(currentQuestion) + " ")
        guard withAnswers else { return text }
        let list = currentAnswerList()
        for (index, answer) in list.enumerated() {
            let letter = String(UnicodeScalar(UInt8(65 + index)))
            text += "Antwort " + letter + ": " + sentence(answer.text) + " "
        }
        return text
    }

    /// Ab wie vielen Antworten eine Abstimmung sinnvoll ist.
    /// Bei ACTIVITY zählt der Begriff selbst als echte Option.
    private var minimumAnswersForVoting: Int {
        currentArea.lowercased().contains("activity") ? 1 : 2
    }

    /// Anzahl der Optionen für die Abstimmung (Lügen + echte Antwort).
    private var votingOptionCount: Int {
        answers.count + (realAnswer.isEmpty ? 0 : 1)
    }

    /// Schickt dem Deutenden den aktuellen Antwort-Fortschritt.
    private func sendActivityStatus() {
        guard currentArea.lowercased().contains("activity"),
              let active = activityPlayer,
              let activeID = active["socketId"],
              let target = clients.values.first(where: { $0.id == activeID }) else { return }
        let total = players.values.filter { !$0.offline && $0.id != activeID }.count
        let done = submitted.filter { $0 != (active["name"] ?? "") }.count
        send(event: "activityStatus",
             payload: [["submitted": done, "total": total]],
             to: target)
    }

    private func isActiveActivityPlayer(_ client: Client) -> Bool {
        guard currentArea.lowercased().contains("activity"),
              let active = activityPlayer,
              let activeID = active["socketId"] else { return false }
        return activeID == client.id
    }

    private func requestAISuggestion(keywords: String, question: String, area: String, for client: Client) {
        let avoid = realAnswer
        Task { [weak self] in
            let suggestion = await BotBrain.shared.suggestion(for: question, keywords: keywords,
                                                             area: area, avoidAnswer: avoid)
            guard let self else { return }
            self.queue.async {
                guard let suggestion else {
                    self.send(event: "aiSuggestionError",
                              payload: ["Keine KI verfügbar (DeepSeek-Key fehlt, Apple Intelligence nicht aktiv)."],
                              to: client)
                    return
                }
                self.send(event: "aiSuggestion", payload: [suggestion], to: client)
            }
        }
    }

    /// ACTIVITY ergibt erst ab 3 Mitspielern (inkl. Bots) Sinn, weil der Deutende
    /// selbst nicht miträt/abstimmt. Bei weniger als 3 Spielern wird ACTIVITY übersprungen.
    private func effectiveAreas(from requested: [String]) -> [String] {
        let base = requested.isEmpty ? TermPool.areas : requested
        guard gatingPlayers().count < 3 else { return base }
        let filtered = base.filter { !$0.lowercased().contains("activity") }
        if !filtered.isEmpty { return filtered }
        let fallback = TermPool.areas.filter { !$0.lowercased().contains("activity") }
        return fallback.isEmpty ? base : fallback
    }

    /// Startet sofort eine neue Runde mit frischer Frage – auch ohne Automatik.
    private func sendFreshQuestion() {
        resetRoundState()
        activityPlayer = nil
        activityCandidates = []
        activityQueue = []

        let areas = effectiveAreas(from: autoAreas)
        guard let term = TermPool.random(in: areas, excluding: autoUsed) else { return }
        autoUsed.insert(term.term)

        roundActive = true
        gameFinished = false
        finalStandings = []
        finalBestLie = [:]
        currentQuestion = term.term
        currentArea = term.area
        sprachenStagePoints = 0
        sprachenStageLanguage = nil
        realAnswer = term.definition
        answers = []
        submitted = []
        votes = [:]
        shuffled = nil
        answersFinalized = false
        pointsCommitted = false
        votingActive = false
        realGuesses = []
        lastResults = nil
        ackPending = []
        phase = .question

        speechCache.removeAll()
        warmSpeechCache(for: term.term)
        lastSpeakDebug = "send: area=\(term.area) sprachen=\(isSprachenRound)"
        configureActivity(for: term.area)
        broadcast(event: "questionSent", payload: [questionPayload()])
        broadcast(event: "updateSubmitted", payload: [submittedPayload()])
        scheduleBotAnswers()
        persist()
    }

    private func adjustPoints(name: String, delta: Int) {
        guard !name.isEmpty, delta != 0 else { return }
        let current = pointsByName[name] ?? 0
        let updated = max(0, current + delta)
        pointsByName[name] = updated

        if let entry = players.first(where: { $0.value.name == name }) {
            var player = entry.value
            player.points = updated
            players[entry.key] = player
        }

        broadcast(event: "pointsUpdate", payload: [pointsByName])
        persist()
    }

    private func removePlayer(named name: String) {
        guard !name.isEmpty, let entry = players.first(where: { $0.value.name == name }) else { return }
        players[entry.key] = nil
        submitted.removeAll { $0 == name }
        votes[name] = nil
        answers.removeAll { $0.name == name }
        removalWork[name]?.cancel()
        removalWork[name] = nil

        broadcastPlayers()
        broadcastSubmitted()
        broadcast(event: "pointsUpdate", payload: [pointsByName])
        persist()
        DispatchQueue.main.async { self.onPlayersChanged?() }
    }

    /// Bricht die laufende Runde ab, ohne Punkte oder Spieler zu löschen.
    private func abortRound() {
        roundActive = false
        phase = .question
        answers = []
        submitted = []
        votes = [:]
        shuffled = nil
        answersFinalized = false
        votingActive = false
        realAnswer = ""
        currentQuestion = ""
        currentArea = ""
        ackPending = []
        autoTimer?.cancel()
        broadcast(event: "roundAborted", payload: [[String: Any]()])
        broadcast(event: "questionSent", payload: [questionPayload()])
        broadcast(event: "updateSubmitted", payload: [submittedPayload()])
        persist()
    }

    /// Beendet das Spiel und sendet Podium + beste Lüge.
    private func finishGame() {
        autoEnabled = false
        autoTimer?.cancel()
        autoTimer = nil
        autoRound = 0
        let standings = players.values
            .filter { $0.id != adminID }
            .sorted { (pointsByName[$0.name] ?? $0.points) > (pointsByName[$1.name] ?? $1.points) }
            .map { player in
                ["name": player.name,
                 "color": player.color,
                 "points": pointsByName[player.name] ?? player.points] as [String: Any]
            }

        // Beste Lüge: Antwort mit den meisten Stimmen.
        var bestLie: [String: Any] = [:]
        let list = currentAnswerList()
        let lettered = lettered(from: list)
        var bestCount = 0
        for (index, answer) in list.enumerated() where answer.name != "Echte Definition" {
            let letter = String(UnicodeScalar(UInt8(65 + index)))
            let count = votes.values.filter { $0 == letter }.count
            if count > bestCount {
                bestCount = count
                bestLie = ["name": answer.names.joined(separator: ", "), "text": answer.text,
                           "votes": count, "letter": letter]
            }
        }
        _ = lettered

        finalStandings = standings
        finalBestLie = bestLie
        gameFinished = true

        broadcast(event: "gameOver", payload: [[
            "standings": standings,
            "bestLie": bestLie
        ]])

        // Nach dem Endstand: Punkte für ein neues Spiel zurücksetzen.
        pointsByName.removeAll()
        for key in players.keys { players[key]?.points = 0 }
        pointsCommitted = false
        ackPending = []
        roundActive = false
        currentQuestion = ""
        currentArea = ""
        answers = []
        submitted = []
        votes = [:]
        roundHistory.removeAll()
        broadcast(event: "pointsUpdate", payload: [pointsByName])
        broadcast(event: "history", payload: [["items": []]])
        persist()
    }

    /// Kennzahlen für die Diagnose-Ansicht der Spielleitung.
    private func diagnostics() -> [String: Any] {
        [
            "port": Int(port),
            "clients": clients.values.filter { $0.isWebSocket }.count,
            "players": players.count,
            "online": players.values.filter { !$0.offline }.count,
            "phase": phase.rawValue,
            "finished": gameFinished,
            "adminId": adminID ?? "",
            "webVersion": assetVersion,
            "appVersion": (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") + ")",
            "standings": finalStandings,
            "bestLie": finalBestLie,
            "phaseSeconds": Int(Date().timeIntervalSince(phaseStartedAt)),
            "pending": pendingPlayerNames(),
            "submitted": submitted,
            "allAnswers": allAnswersSubmitted,
            "musicVolume": musicVolume,
            "speakDebug": lastSpeakDebug,
            "screenVoices": screenVoiceQuality,
            "area": currentArea,
            "sprachenStage": sprachenStageLanguage ?? "",
            "sprachenStagePoints": sprachenStagePoints,
            "question": currentQuestion,
            "hasRealAnswer": !realAnswer.isEmpty,
            "answers": answers.count,
            "votes": votes.count,
            "voteMap": votes,
            "results": lastResults ?? NSNull()
        ]
    }

    /// Kompakte Liste für die Statusanzeige aller Geräte.
    private func statusList() -> [[String: Any]] {
        players.values.map { player in
            [
                "id": player.id,
                "name": player.name,
                "color": player.color,
                "online": player.isBot || player.offline == false,
                "isHost": player.id == adminID,
                "points": pointsByName[player.name] ?? player.points
            ]
        }
    }

    private func playerList() -> [[String: Any]] {
        playersExcludingAdmin().map { player in
            [
                "name": player.name + (player.offline ? " (offline)" : ""),
                "color": player.color,
                "offline": player.offline,
                "isBot": player.isBot
            ]
        }
    }

    private func adminList() -> [[String: Any]] {
        playersExcludingAdmin().map { player in
            [
                "id": player.id,
                "name": player.name + (player.offline ? " (offline)" : ""),
                "ipLastOctet": "—",
                "grokEnabled": false,
                "color": player.color,
                "isBot": player.isBot
            ]
        }
    }

    private func submittedPayload() -> [String: Any] {
        [
            "players": playersExcludingAdmin().map { player in
                [
                    "name": player.name,
                    "offline": player.offline,
                    "color": player.color,
                    "isBot": player.isBot
                ] as [String: Any]
            },
            "submitted": submitted,
            "adminHasRealAnswer": !realAnswer.isEmpty
        ]
    }

    // MARK: - Runde

    private func sendQuestion(_ payload: Any?) {
        var question = ""
        var area = ""

        if let text = payload as? String {
            question = text
        } else if let dict = payload as? [String: Any] {
            question = dict["question"] as? String ?? ""
            area = dict["area"] as? String ?? ""
        }

        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        currentQuestion = trimmed
        currentArea = area
        sprachenStagePoints = 0
        sprachenStageLanguage = nil
        lastResults = nil
        answers = []
        submitted = []
        realAnswer = ""
        // Bei ACTIVITY ist der Begriff selbst die echte Antwort,
        // bei SPRACHEN der vorgelesene Satz.
        if area.lowercased().contains("activity") || area.uppercased().contains("SPRACHEN") {
            realAnswer = trimmed
        }
        votes = [:]
        shuffled = nil
        answersFinalized = false
        pointsCommitted = false
        roundActive = true
        votingActive = false
        phase = .question

        configureActivity(for: area)

        broadcast(event: "questionSent", payload: [questionPayload()])
        broadcast(event: "updateSubmitted", payload: [submittedPayload()])
        scheduleBotAnswers()
        persist()
    }

    /// Wählt den Activity-Spieler in zufälliger Reihenfolge ohne Wiederholung.
    private func configureActivity(for area: String) {
        guard area.lowercased().contains("activity") else {
            activityPlayer = nil
            activityCandidates = []
            return
        }

        let eligible = players.values
            .filter { !$0.isBot && $0.id != adminID && !$0.offline }
            .sorted { $0.name < $1.name }

        activityCandidates = eligible.map(\.name)

        guard !eligible.isEmpty else {
            activityPlayer = nil
            return
        }

        // Aus der Warteschlange entfernen, wer nicht mehr mitspielt.
        activityQueue.removeAll { name in !eligible.contains { $0.name == name } }

        if activityQueue.isEmpty {
            var shuffled = eligible.map(\.name).shuffled()
            // Nicht zweimal hintereinander derselbe Spieler.
            if shuffled.count > 1, shuffled.first == lastActivityName {
                shuffled.swapAt(0, 1)
            }
            activityQueue = shuffled
        }

        let name = activityQueue.removeFirst()
        lastActivityName = name
        guard let chosen = eligible.first(where: { $0.name == name }) else {
            activityPlayer = nil
            return
        }
        activityPlayer = ["socketId": chosen.id, "name": chosen.name]
    }

    /// SPRACHEN-Runde: Satz wird nur vorgelesen, nicht angezeigt.
    private var isSprachenRound: Bool {
        currentArea.uppercased().contains("SPRACHEN")
    }

    private func questionPayload() -> [String: Any] {
        [
            "question": isSprachenRound ? "🔊 Hörsatz – hör gut zu" : currentQuestion,
            "area": currentArea,
            "activityPlayer": activityPlayer ?? NSNull(),
            "activityCandidates": activityCandidates
        ]
    }

    private func submitAnswer(_ text: String, from client: Client) {
        if isActiveActivityPlayer(client) { return }
        guard roundActive, let player = players[client.id] else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let candidate = Self.normalized(trimmed)

        // Exakt die echte Antwort getippt: Punkte, kein Fake, Runde gilt als bedient.
        if !realAnswer.isEmpty, candidate == Self.normalized(realAnswer) {
            let score = isSprachenRound ? sprachenStagePoints : 2
            awardRealGuess(name: player.name, clientID: client.id)
            let message = isSprachenRound
                ? (score > 0
                   ? "Das war die echte Antwort! +\(score) Punkte"
                   : "Das war die echte Antwort! (0 Punkte – Sprache war zu leicht)")
                : "Das war die echte Antwort! +2 Punkte"
            send(event: "answerIsReal", payload: [message], to: client)
            return
        }

        // Teiltreffer / Tippfehler gegenüber der echten Antwort.
        if !realAnswer.isEmpty, !isSprachenRound {
            let real = Self.normalized(realAnswer)
            if real != candidate {
                // 1) Ein Wort/Teil der echten Antwort stimmt (z. B. „1969" bei „1969, in Paris").
                if Self.containsWord(real, candidate) {
                    // Spieler nennt nur einen Teil der echten Antwort.
                    awardRealGuess(name: player.name, clientID: client.id, points: 1)
                    send(event: "answerIsReal",
                         payload: ["Teilweise richtig – das war ein Teil der echten Antwort. +1 Punkt"],
                         to: client)
                    return
                }
                // 2) Tippfehler-Toleranz (mind. 85 % Ähnlichkeit).
                if Self.similarity(real, candidate) >= 0.85 {
                    awardRealGuess(name: player.name, clientID: client.id, points: 2)
                    send(event: "answerIsReal",
                         payload: ["Das war die echte Antwort! +2 Punkte (Schreibweise egal)"],
                         to: client)
                    return
                }
            }
        }

        recordAnswer(name: player.name, text: trimmed)
    }

    /// Punkte für das Erraten der echten Definition (einmal pro Runde).
    private func awardRealGuess(name: String, clientID: String? = nil, points: Int? = nil) {
        guard !realGuesses.contains(name) else { return }
        realGuesses.insert(name)

        let score = points ?? (isSprachenRound ? sprachenStagePoints : 2)
        pointsByName[name, default: 0] += score
        if let clientID, var player = players[clientID] {
            player.points = pointsByName[name] ?? player.points
            players[clientID] = player
        } else if let entry = players.first(where: { $0.value.name == name }) {
            var player = entry.value
            player.points = pointsByName[name] ?? player.points
            players[entry.key] = player
        }

        if !submitted.contains(name) { submitted.append(name) }
        broadcast(event: "pointsUpdate", payload: [pointsByName])
        broadcast(event: "updateSubmitted", payload: [submittedPayload()])
        persist()

        // Kein Spieler schreibt eine Lüge? Dann direkt zum Ergebnis schalten,
        // sobald alle geantwortet haben.
        autoCheckProgressIfPossible()
    }

    private func autoCheckProgressIfPossible() {
        guard autoEnabled else { return }
        autoCheckProgress()
    }

    /// Vergleichsform: Kleinschreibung, ohne Satzzeichen und Artikel.
    static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                  locale: Locale(identifier: "de_DE"))
        let cleaned = folded.replacingOccurrences(of: "[^a-z0-9 ]", with: " ",
                                                  options: .regularExpression)
        let articles: Set<String> = ["der", "die", "das", "den", "dem", "des",
                                     "ein", "eine", "einen", "einem", "einer",
                                     "the", "a", "an"]
        let words = cleaned.split(separator: " ")
            .map(String.init)
            .filter { !articles.contains($0) }
        return words.joined(separator: " ")
    }

    /// Levenshtein-Distanz (für Tippfehler-Toleranz).
    static func levenshtein(_ a: String, _ b: String) -> Int {
        let aChars = Array(a), bChars = Array(b)
        if aChars.isEmpty { return bChars.count }
        if bChars.isEmpty { return aChars.count }
        var previous = Array(0...bChars.count)
        var current = [Int](repeating: 0, count: bChars.count + 1)
        for i in 1...aChars.count {
            current[0] = i
            for j in 1...bChars.count {
                let cost = aChars[i - 1] == bChars[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[bChars.count]
    }

    static func similarity(_ a: String, _ b: String) -> Double {
        let longest = max(a.count, b.count)
        guard longest > 0 else { return 1 }
        return 1 - Double(levenshtein(a, b)) / Double(longest)
    }

    /// Enthält `long` das `short` als ganzes Wort (oder umgekehrt)?
    static func containsWord(_ long: String, _ short: String) -> Bool {
        guard !short.isEmpty, short.count >= 3 else { return false }
        return " \(long) ".contains(" \(short) ")
    }

    /// Legt eine Antwort ab – für Menschen und Bots identisch.
    private func recordAnswer(name: String, text: String) {
        let norm = Self.normalized(text)

        // Eigene frühere Antwort ersetzen (nur eine Antwort pro Spieler).
        answers.removeAll { $0.names.contains(name) }

        // Gleiche Antwort eines anderen Spielers? Dann zu EINER Option zusammenfassen.
        if let index = answers.firstIndex(where: {
            $0.name != "Echte Definition" && Self.normalized($0.text) == norm
        }) {
            var merged = answers[index]
            if !merged.names.contains(name) { merged.names.append(name) }
            answers[index] = merged
        } else {
            answers.append(Answer(name: name, text: text))
        }
        if !submitted.contains(name) { submitted.append(name) }

        if !answersFinalized {
            rebuildShuffled()
            if allExpectedSubmitted() && !realAnswer.isEmpty {
                answersFinalized = true
            }
        } else if var list = shuffled, let index = list.firstIndex(where: { $0.name == name }) {
            list[index].text = text
            shuffled = list
        }

        broadcast(event: "updateSubmitted", payload: [submittedPayload()])
        sendLettereAnswers(to: adminClient())
        sendActivityStatus()
        persist()

        // Spieler bekommen die Antwortliste bewusst NICHT vor der Abstimmung –
        // sonst sehen sie die Lösungen zu früh.
        autoCheckProgress()
    }

    private func rebuildShuffled() {
        var all = answers
        if !realAnswer.isEmpty {
            all.append(Answer(name: "Echte Definition", text: realAnswer))
        }
        shuffled = all.shuffled()
    }

    private func currentAnswerList() -> [Answer] {
        shuffled ?? answers
    }

    private func lettered(from list: [Answer]) -> [[String: Any]] {
        list.enumerated().map { index, answer in
            [
                "letter": String(UnicodeScalar(UInt8(65 + index))),
                "text": answer.text,
                "name": answer.names.joined(separator: ", "),
                "color": color(for: answer.name)
            ]
        }
    }

    private func color(for name: String) -> String {
        players.values.first { $0.name == name }?.color ?? Self.palette[0]
    }

    private func startVoting() {
        // Eine Abstimmung braucht eine echte Frage und mindestens zwei Optionen.
        guard roundActive, !currentQuestion.isEmpty else { return }

        // Keine Lügen (alle haben die echte Antwort getippt) → direkt Ergebnis.
        if answers.isEmpty {
            if !realAnswer.isEmpty {
                answersFinalized = true
                presentResults()
            }
            return
        }

        // Echte Antwort zählt als eigene Option mit.
        guard votingOptionCount >= minimumAnswersForVoting else { return }

        votes = [:]
        pointsCommitted = false
        votingActive = true

        if shuffled == nil { rebuildShuffled() }

        phase = .voting
        sendLettereAnswers(to: adminClient())
        broadcast(event: "votingStarted", payload: [votingStartedPayload()])
        scheduleBotVotes()
        persist()
    }

    private func votingStartedPayload() -> [String: Any] {
        let list = currentAnswerList()
        let publicOptions: [[String: Any]] = list.enumerated().map { index, answer in
            [
                "letter": String(UnicodeScalar(UInt8(65 + index))),
                "text": answer.text
            ]
        }
        return [
            "lettered": publicOptions,
            "playerNames": playersExcludingAdmin().map(\.name)
        ]
    }

    private func submitVote(_ rawLetter: String, from client: Client) {
        guard votingActive, let player = players[client.id] else { return }
        if isActiveActivityPlayer(client) {
            send(event: "voteRejected",
                 payload: ["Du hast gedeutet – die anderen stimmen ab."],
                 to: client)
            return
        }
        let letters = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J"]
        let letter = rawLetter.uppercased()

        guard let index = letters.firstIndex(of: letter) else {
            send(event: "error", payload: ["Ungültige Wahl"], to: client)
            return
        }

        let list = currentAnswerList()
        guard index < list.count else {
            send(event: "error", payload: ["Ungültige Wahl"], to: client)
            return
        }
        let isRealOption = list[index].name == "Echte Definition"
        let isOwnLie = list[index].names.contains(player.name) && !isRealOption
        guard !isOwnLie else {
            send(event: "voteRejected",
                 payload: ["Das ist deine eigene Antwort – bitte wähle eine andere."],
                 to: client)
            return
        }

        votes[player.name] = letter
        broadcast(event: "votingUpdate", payload: [votingUpdatePayload()])
        persist()
        checkVotingComplete()
    }

    private func votingUpdatePayload() -> [String: Any] {
        [
            "votes": votes,
            "playerNames": playersExcludingAdmin().map(\.name),
            "players": playersExcludingAdmin().map { player in
                ["name": player.name, "color": player.color, "isBot": player.isBot] as [String: Any]
            }
        ]
    }

    private func presentResults() {
        guard roundActive else { return }
        votingActive = false

        let list = currentAnswerList()
        let letteredList = lettered(from: list)
        let realIndex = list.firstIndex { $0.name == "Echte Definition" } ?? -1

        // Erst das Ergebnis senden (Autoren/Echtheit), dann Punkte-Animation.
        broadcast(event: "revealAnswers", payload: [[
            "lettered": letteredList,
            "realIndex": realIndex,
            "realGuesses": Array(realGuesses)
        ]])

        if !pointsCommitted {
            let previousPoints = pointsByName
            var points = pointsByName

            for (index, answer) in list.enumerated() where answer.name != "Echte Definition" {
                let letter = String(UnicodeScalar(UInt8(65 + index)))
                let count = votes.values.filter { $0 == letter }.count
                guard count > 0 else { continue }
                for author in answer.names {
                    points[author, default: 0] += count * 3
                }
            }

            if realIndex >= 0 {
                let correct = String(UnicodeScalar(UInt8(65 + realIndex)))
                for (voter, letter) in votes where letter == correct {
                    points[voter, default: 0] += 2
                }
            }

            pointsByName = points
            for key in players.keys {
                if let value = points[players[key]!.name] { players[key]?.points = value }
            }
            pointsCommitted = true
            broadcast(event: "pointsUpdate", payload: [pointsByName])

            // Punkte-Animation: Spieler von oben nach unten, alt → neu.
            let order = players.values
                .filter { $0.id != adminID }
                .sorted { (points[$0.name] ?? $0.points) > (points[$1.name] ?? $1.points) }
            let rows: [[String: Any]] = order.map { player in
                let old = previousPoints[player.name] ?? 0
                let new = points[player.name] ?? old
                return [
                    "name": player.name,
                    "color": player.color,
                    "old": old,
                    "new": new,
                    "delta": new - old
                ]
            }
            broadcast(event: "scoreReveal", payload: [["players": rows]])

            // Rundenhistorie (letzte 3): Frage + Spieler mit dem größten Zugewinn.
            var topName = ""
            var topDelta = 0
            for row in rows {
                if let delta = row["delta"] as? Int, delta > topDelta,
                   let name = row["name"] as? String {
                    topDelta = delta
                    topName = name
                }
            }
            roundHistory.append(["question": currentQuestion, "winner": topName, "delta": topDelta])
            if roundHistory.count > 3 { roundHistory.removeFirst(roundHistory.count - 3) }
            broadcast(event: "history", payload: [["items": roundHistory]])
        }

        phase = .results
        let resultsPayload: [String: Any] = [
            "lettered": letteredList,
            "realIndex": realIndex,
            "realGuesses": Array(realGuesses)
        ]
        lastResults = resultsPayload

        // Vorlese-Audio schon mal im Hintergrund erzeugen (Gemini ist langsam).
        let readText = readAllText()
        let readLanguage = SpeechService.languages.first { $0.code == "de-DE" }
            ?? SpeechService.languages[0]
        Task { [weak self] in
            await SpeechService.shared.prefetchReadAloud(for: readText, language: readLanguage)
            _ = self
        }
        persist()

        if autoEnabled {
            // Nächste Runde erst, wenn alle Spieler das Ergebnis gesehen haben.
            phaseStartedAt = Date()
            ackPending = Set(gatingPlayers()
                .filter { !$0.isBot }
                .map(\.name))
            scheduleAdvanceIfEveryoneReady()

        }
    }

    private func resetRoundState() {
        currentQuestion = ""
        currentArea = ""
        roundActive = false
        answers = []
        submitted = []
        realAnswer = ""
        shuffled = nil
        answersFinalized = false
        votes = [:]
        votingActive = false
        pointsCommitted = false
        realGuesses = []
        phase = .lobby
        persist()
    }

    // MARK: - Automatik

    private func activePlayerCount() -> Int {
        max(1, gatingPlayers().count)
    }

    private func autoplayState() -> [String: Any] {
        [
            "enabled": autoEnabled,
            "round": autoRound,
            "rounds": autoRounds,
            "freePlay": autoRounds == 0,
            "phase": phase.rawValue,
            "finished": gameFinished,
            "adminId": adminID ?? "",
            "webVersion": assetVersion,
            "appVersion": (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") + ")",
            "standings": finalStandings,
            "bestLie": finalBestLie,
            "phaseSeconds": Int(Date().timeIntervalSince(phaseStartedAt)),
            "pending": pendingPlayerNames(),
            "submitted": submitted,
            "allAnswers": allAnswersSubmitted,
            "musicVolume": musicVolume,
            "speakDebug": lastSpeakDebug,
            "screenVoices": screenVoiceQuality,
            "area": currentArea,
            "areas": autoAreas,
            "answers": submitted.count,
            "votes": votes.count,
            "total": activePlayerCount(),
            "question": currentQuestion
        ]
    }

    private var hasOnlineHumanPlayer: Bool {
        players.values.contains { !$0.isBot && !$0.offline && $0.id != adminID }
    }

    private func startAutoPlay(areas: [String], rounds: Int, keepCurrentRound: Bool = false) {
        if keepCurrentRound {
            if autoEnabled {
                autoAreas = areas
                autoRounds = max(0, rounds)
                persist()
                return
            }
            if roundActive {
                autoEnabled = true
                autoRounds = max(0, rounds)
                autoAreas = areas
                if phase == .question || phase == .voting {
                    autoCheckProgress()
                } else if phase == .results {
                    scheduleAdvanceIfEveryoneReady()
                }
                persist()
                return
            }
        }

        // Alte Runde vollständig verwerfen – sonst startet die Automatik
        // mitten in einer laufenden Abstimmung.
        resetRoundState()
        activityPlayer = nil
        activityCandidates = []
        activityQueue = []
        lastActivityName = nil

        autoEnabled = true
        autoRound = 0
        // 0 = freies Spiel ohne Ende
        autoRounds = max(0, rounds)
        autoAreas = areas
        autoUsed = []
        ackPending = []
        if hasOnlineHumanPlayer {
            autoNextRound()
        } else {
            persist()
        }
    }

    private func stopAutoPlay() {
        autoEnabled = false
        autoTimer?.cancel()
        autoTimer = nil
        autoRound = 0
        persist()
    }

    /// Nächste Runde: Begriff wählen, Frage senden, auf Antworten warten.
    private func autoNextRound() {
        guard autoEnabled, hasOnlineHumanPlayer else { return }
        autoTimer?.cancel()

        if autoRounds > 0 && autoRound >= autoRounds { autoFinish(); return }
        autoRound += 1
        ackPending = []

        guard let term = TermPool.random(in: effectiveAreas(from: autoAreas), excluding: autoUsed) else {
            autoFinish()
            return
        }
        autoUsed.insert(term.term)

        // Runde frisch aufsetzen
        roundActive = true
        lastResults = nil
        currentQuestion = term.term
        currentArea = term.area
        realAnswer = term.definition
        answers = []
        submitted = []
        votes = [:]
        shuffled = nil
        answersFinalized = false
        pointsCommitted = false
        votingActive = false
        realGuesses = []
        phase = .question
        configureActivity(for: term.area)
        speechCache.removeAll()
        warmSpeechCache(for: term.term)
        lastSpeakDebug = "auto: area=\(term.area) sprachen=\(isSprachenRound)"

        broadcast(event: "questionSent", payload: [questionPayload()])
        broadcast(event: "updateSubmitted", payload: [submittedPayload()])
        scheduleBotAnswers()
        persist()
        // Kein Timeout: Es geht weiter, sobald alle geantwortet haben
        // oder der Admin „Weiter" drückt.
    }

    private func autoToVoting() {
        guard autoEnabled, phase == .question else { return }
        startVoting()
        // Ebenfalls kein Timeout – Abstimmung endet, wenn alle gestimmt
        // haben oder der Admin weiterschiebt.
    }

    private func autoToResults() {
        guard autoEnabled, phase == .voting else { return }
        presentResults()
    }

    /// Weiter-Knopf der Leitung: funktioniert auch außerhalb der Automatik.
    private func advanceAny() {
        if autoEnabled {
            autoAdvance()
            return
        }

        switch phase {
        case .results:
            // Nächste Runde starten, statt ins leere Lobby zu fallen.
            sendFreshQuestion()

        case .voting:
            presentResults()

        case .question:
            if votingOptionCount >= minimumAnswersForVoting {
                startVoting()
            } else if answers.isEmpty, !realAnswer.isEmpty, !submitted.isEmpty {
                // Alle haben die echte Antwort getippt – direkt zeigen.
                presentResults()
            } else {
                sendFreshQuestion()
            }

        case .lobby:
            sendFreshQuestion()
        }
    }

    /// Admin schiebt den aktuellen Schritt weiter.
    private func autoAdvance() {
        guard autoEnabled else { return }
        switch phase {
        case .question:
            // Ohne jede Antwort bringt Weiterdrücken nichts – Runde überspringen.
            if answers.isEmpty { autoNextRound() } else { autoToVoting() }
        case .voting:
            autoToResults()
        case .results:
            autoTimer?.cancel()
            if autoRounds > 0 && autoRound >= autoRounds { autoFinish() } else { autoNextRound() }
        case .lobby:
            autoNextRound()
        }
    }

    private func autoFinish() {
        finishGame()
    }

    /// Startet die nächste Runde, sobald alle das Ergebnis bestätigt haben.
    private func scheduleAdvanceIfEveryoneReady() {
        guard autoEnabled, phase == .results, ackPending.isEmpty else { return }
        autoTimer?.cancel()
        scheduleAuto(after: 2) {
            guard self.autoEnabled, self.phase == .results else { return }
            if self.autoRounds > 0 && self.autoRound >= self.autoRounds {
                self.autoFinish()
            } else {
                self.autoNextRound()
            }
        }
    }

    /// Alle Stimmen da? Dann Ergebnisse zeigen – auch ohne Automatik.
    private func checkVotingComplete() {
        guard votingActive else { return }
        // Der Deutende stimmt nicht ab – er zählt nicht mit.
        guard allExpectedVoted() else { return }

        queue.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.votingActive else { return }
            if self.autoEnabled {
                self.autoCheckProgress()
            } else {
                self.presentResults()
            }
        }
    }

    /// Wenn alle geantwortet/abgestimmt haben, direkt weiterschalten.
    private func autoCheckProgress() {
        guard autoEnabled else { return }

        switch phase {
        case .question where allExpectedSubmitted():
            autoToVoting()
        case .voting where allExpectedVoted():
            autoToResults()
        default:
            break
        }
    }

    private func scheduleAuto(after seconds: TimeInterval, _ action: @escaping () -> Void) {
        autoTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.autoEnabled else { return }
            action()
        }
        autoTimer = work
        queue.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    // MARK: - Persistenz

    private func persist() {
        let room = PersistedRoom(
            players: players.values.map {
                PersistedRoom.PlayerState(key: $0.key, name: $0.name, color: $0.color,
                                          points: $0.points, isBot: $0.isBot)
            },
            points: pointsByName,
            question: currentQuestion,
            area: currentArea,
            roundActive: roundActive,
            answers: answers.map { PersistedRoom.AnswerState(name: $0.name, text: $0.text) },
            submitted: submitted,
            realAnswer: realAnswer,
            shuffled: shuffled?.map { PersistedRoom.AnswerState(name: $0.name, text: $0.text) },
            answersFinalized: answersFinalized,
            votes: votes,
            votingActive: votingActive,
            phase: phase.rawValue
        )
        RoomStore.save(room)
    }

    private func restoreLocked() {
        guard let room = RoomStore.load() else { return }

        for state in room.players where !state.isBot {
            let id = "restored-\(state.key)"
            players[id] = Player(id: id, name: state.name, color: state.color,
                                 points: state.points, isBot: state.isBot, offline: true,
                                 key: state.key)
        }

        pointsByName = room.points
        currentQuestion = room.question
        currentArea = room.area
        roundActive = room.roundActive
        answers = room.answers.map { Answer(name: $0.name, text: $0.text) }
        submitted = room.submitted
        realAnswer = room.realAnswer
        shuffled = room.shuffled?.map { Answer(name: $0.name, text: $0.text) }
        answersFinalized = room.answersFinalized
        votes = room.votes
        votingActive = room.votingActive
        phase = Phase(rawValue: room.phase) ?? .lobby
    }

    // MARK: - Bots

    private static let botNames = ["#Lilo", "#Mimi", "#Rosi", "#Tine", "#Fritz", "#Hanno", "#Kurt", "#Sepp"]
    private static let botAnswers = [
        "Ein uraltes Werkzeug aus der Seefahrt",
        "Damit misst man, wie tief das Wasser ist",
        "Das war ein Ritual bei den Römern",
        "Ein Teil vom Schiff, glaube ich",
        "Klingt nach einem Musikinstrument",
        "Etwas, das man zum Kochen braucht",
        "Ein Gerät für die Sternenkunde",
        "Keine Ahnung, aber es klingt wichtig"
    ]

    private func ensureBots(_ desired: Int) {
        let target = max(0, min(desired, Self.botNames.count))
        var bots = players.values.filter(\.isBot).sorted { $0.name < $1.name }

        while bots.count > target {
            if let last = bots.popLast() { players[last.id] = nil }
        }

        var index = 0
        while bots.count < target && index < Self.botNames.count {
            let name = Self.botNames[index]
            index += 1
            let id = "bot-\(name)"
            guard players[id] == nil else { continue }

            let used = Set(players.values.map(\.color))
            let color = Self.palette.first { !used.contains($0) } ?? Self.palette[0]
            players[id] = Player(id: id, name: name, color: color, isBot: true)
            if let player = players[id] { bots.append(player) }
        }

        broadcastPlayers()
        broadcastSubmitted()
        DispatchQueue.main.async { self.onPlayersChanged?() }

        // Mitten in der Runde hinzugefügte Bots holen sofort auf.
        if roundActive && phase == .question {
            scheduleBotAnswers()
        }
        if votingActive {
            scheduleBotVotes()
        }
    }

    private func scheduleBotAnswers() {
        let bots = players.values.filter { $0.isBot && !submitted.contains($0.name) }
        guard !bots.isEmpty else { return }

        let question = currentQuestion
        let area = currentArea
        let avoid = realAnswer
        Task { [weak self] in
            let result = await BotBrain.shared.answers(for: question, count: bots.count, area: area,
                                                       avoidAnswer: avoid)
            guard let self else { return }
            self.queue.async {
                guard self.roundActive else { return }
                for (index, bot) in bots.enumerated() {
                    let text = index < result.texts.count
                        ? result.texts[index]
                        : (Self.botAnswers.randomElement() ?? "Keine Ahnung")
                    let delay = Double.random(in: 0.6...1.8)
                    self.queue.asyncAfter(deadline: .now() + delay) {
                        guard self.roundActive else { return }
                        self.recordAnswer(name: bot.name, text: text)
                    }
                }
            }
        }
    }

    private func scheduleBotVotes() {
        let list = currentAnswerList()
        for bot in players.values.filter({ $0.isBot && votes[$0.name] == nil }) {
            let options = list.enumerated().filter { $0.element.name != bot.name }
            guard let pick = options.randomElement() else { continue }
            let letter = String(UnicodeScalar(UInt8(65 + pick.offset)))
            queue.asyncAfter(deadline: .now() + Double.random(in: 1.0...2.5)) { [weak self] in
                guard let self, self.votingActive else { return }
                self.votes[bot.name] = letter
                self.broadcast(event: "votingUpdate", payload: [self.votingUpdatePayload()])
                self.checkVotingComplete()
            }
        }
    }

    // MARK: - Broadcast

    private func adminClient() -> Client? {
        guard let adminID else { return nil }
        return clients.values.first { $0.id == adminID }
    }

    private func sendLettereAnswers(to client: Client?) {
        guard let client else { return }
        send(event: "showAllAnswers", payload: [lettered(from: currentAnswerList())], to: client)
    }

    private func broadcastPlayers() {
        let list = playerList()
        for client in clients.values where client.isWebSocket {
            send(event: "updatePlayers", payload: [list], to: client)
        }
        if let admin = adminClient() { sendAdminList(to: admin) }
    }

    private func broadcastSubmitted() {
        broadcast(event: "updateSubmitted", payload: [submittedPayload()])
        sendActivityStatus()
    }

    private func sendAdminList(to client: Client) {
        send(event: "updatePlayersAdmin", payload: [adminList()], to: client)
    }

    private func broadcast(event: String, payload: [Any]) {
        for client in clients.values where client.isWebSocket {
            send(event: event, payload: payload, to: client)
        }
    }

    private func send(event: String, payload: [Any], to client: Client) {
        let message: [String: Any] = ["e": event, "d": payload]
        guard let data = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: data, encoding: .utf8) else { return }
        client.connection.send(content: WebSocketFraming.text(text), completion: .idempotent)
    }
}
