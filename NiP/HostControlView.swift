//
//  HostControlView.swift
//  NiP
//
//  Native Spielleitung: Spieler, Punkte, Bots, Sprachen und Steuerung.
//

import SwiftUI

struct HostControlView: View {
    @ObservedObject var host: HostController
    @ObservedObject var settings: AppSettings
    @ObservedObject var monitor: PlayerStatusMonitor

    let openAutoPlay: () -> Void
    let openDiagnostics: () -> Void
    let openQR: () -> Void

    @State private var botCount = 0
    @State private var confirmReset = false
    @State private var currentQuestion = ""
    @State private var aiUsers: Set<String> = []
    @State private var revealedAnswer: String?
    @State private var showAnswer = false
    @State private var speakingLanguage: String?
    @State private var screenVoices: [String: Int] = [:]
    @State private var busyAction: String?
    @State private var phase = ""
    @State private var phaseSeconds = 0
    @State private var pendingPlayers: [String] = []
    @State private var answerCount = 0
    @State private var voteCount = 0
    @State private var pendingConfirm: ConfirmAction?
    @State private var musicVolume: Double = 0.7
    @AppStorage("host.showControls") private var showControls = false
    @AppStorage("host.showAudio") private var showAudio = false
    @AppStorage("host.showDanger") private var showDanger = false
    @State private var botChangeAt: Date?
    @State private var renameTarget: String?
    @State private var renameDraft = ""

    private var address: String {
        guard let port = host.port else { return "—" }
        return "http://\(host.lanAddress ?? "127.0.0.1"):\(port)"
    }

    private var bots: Int {
        monitor.players.filter { $0.name.hasPrefix("#") }.count
    }

    var body: some View {
        Form {
            // MARK: Immer sichtbar – Start & Schnellzugriff
            Section {
                Button(action: openAutoPlay) {
                    HStack(spacing: 12) {
                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Automatik starten")
                                .font(.headline)
                            Text("Fragen, Runden und Ablauf automatisch")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            } header: {
                Text("Spiel starten")
            }

            Section {
                HStack(spacing: 10) {
                    Label(phaseLabel, systemImage: "circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(phaseColor)
                        .accessibilityLabel("Phase: \(phaseLabel)")
                    if phaseSeconds > 60 && !pendingPlayers.isEmpty {
                        Text("wartet auf \(pendingPlayers.count)")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Text(monitor.players.isEmpty
                         ? "keine Spieler"
                         : "\(monitor.players.count) Spieler · \(monitor.players.filter(\.online).count) online")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    Button {
                        if phase == "voting" || answerCount > 0 {
                            pendingConfirm = .next
                        } else {
                            runAction("next") { call("api/nextquestion", [:]) }
                        }
                    } label: {
                        Label("Nächste Frage", systemImage: "questionmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(busyAction != nil)

                    Button {
                        runAction("advance") { call("api/advance", [:]) }
                    } label: {
                        Label("Weiter", systemImage: "forward.end.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(busyAction != nil)
                }
                .controlSize(.large)
            } header: {
                Text("Gerade läuft")
            } footer: {
                Text("„Nächste Frage“ startet sofort eine neue Runde, „Weiter“ schaltet die Phase (Frage → Abstimmung → Ergebnis).")
            }

            if host.port != nil && host.lanAddress == nil {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "wifi.slash")
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Keine WLAN-Verbindung")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text("Ohne WLAN oder Hotspot können keine Geräte beitreten. Der Server läuft nur auf diesem Gerät (127.0.0.1).")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            // MARK: Spieler (immer offen)
            Section {
                if monitor.players.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Warte auf Spieler …")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(monitor.players) { player in
                        playerRow(player)
                            .contextMenu {
                                Button {
                                    renameDraft = player.name
                                    renameTarget = player.name
                                } label: {
                                    Label("Umbenennen …", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    call("api/player/remove", ["name": player.name])
                                } label: {
                                    Label("Entfernen", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button("Entfernen", role: .destructive) {
                                    call("api/player/remove", ["name": player.name])
                                }
                            }
                    }
                }
            } header: {
                Text("Spieler (\(monitor.players.count))")
            } footer: {
                Text("Punkte mit − / + korrigieren, Wischen entfernt einen Spieler, ✨-Menü für KI und Namenswechsel.")
            }

            // MARK: Bots (immer offen)
            Section {
                Stepper(value: $botCount, in: 0...8) {
                    HStack {
                        Label("Bots", systemImage: "cpu")
                        Spacer()
                        Text("\(botCount)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Bots zum Hinschalten")
            } footer: {
                Text("Bots antworten und stimmen automatisch ab.")
            }
            .onChange(of: botCount) { _, newValue in
                guard newValue != bots else { return }
                botChangeAt = Date()
                call("api/bots", ["count": String(newValue)])
            }
            .onChange(of: bots) { _, newValue in
                // Während der Nutzer gerade klickt, nicht zurücksetzen
                // (die Serverliste hinkt einen Moment hinterher).
                if let changedAt = botChangeAt,
                   Date().timeIntervalSince(changedAt) < 2.5 {
                    return
                }
                if newValue != botCount { botCount = newValue }
            }


            // MARK: Steuerung (eingeklappt)
            Section {
                DisclosureGroup(isExpanded: $showControls) {
                    Button {
                        runAction("reveal") { revealAnswer() }
                    } label: {
                        HStack {
                            Label("Antwort einblenden", systemImage: "eye")
                            if busyAction == "reveal" { Spacer(); ProgressView().controlSize(.mini) }
                        }
                    }
                    .disabled(busyAction != nil)

                    Button(role: .destructive) {
                        pendingConfirm = .abort
                    } label: {
                        Label("Runde abbrechen", systemImage: "xmark.circle")
                    }
                    .disabled(busyAction != nil)

                    Button {
                        pendingConfirm = .finish
                    } label: {
                        Label("Spiel beenden (Endstand)", systemImage: "flag.checkered")
                    }
                    .disabled(busyAction != nil)

                    Button {
                        runAction("cleanup") { call("api/cleanup", [:]) }
                    } label: {
                        HStack {
                            Label("Bots & Offline aufräumen", systemImage: "trash.slash")
                            if busyAction == "cleanup" { Spacer(); ProgressView().controlSize(.mini) }
                        }
                    }
                    .disabled(busyAction != nil)

                    Button(action: openDiagnostics) {
                        Label("Diagnose", systemImage: "stethoscope")
                    }
                } label: {
                    Label("Steuerung & Werkzeuge", systemImage: "slider.horizontal.3")
                }
            } footer: {
                Text("Runde abbrechen verwirft Antworten, Spiel beenden zeigt Podium und setzt danach alle Punkte auf 0.")
            }

            // MARK: Audio (eingeklappt)
            Section {
                DisclosureGroup(isExpanded: $showAudio) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                              spacing: 8) {
                        ForEach(SpeechService.languagesByPoints) { language in
                            Button {
                                speakCurrentQuestion(in: language)
                            } label: {
                                VStack(spacing: 3) {
                                    if speakingLanguage == language.code {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: "speaker.wave.2.fill")
                                            .font(.caption)
                                    }
                                    Text(language.title)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity, minHeight: 34)
                            }
                            .buttonStyle(.bordered)
                            .tint(.orange)
                        }
                    }
                    .padding(.vertical, 2)

                    HStack {
                        Image(systemName: "music.note")
                            .foregroundStyle(.orange)
                        Slider(value: $musicVolume, in: 0...1) { editing in
                            if !editing { call("api/musicvolume", ["value": String(format: "%.2f", musicVolume)]) }
                        }
                        Text("\(Int(musicVolume * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Vorlesen & Musik", systemImage: "speaker.wave.2")
                }
            } footer: {
                Text(speakingHint)
            }
            .onChange(of: musicVolume) { _, newValue in
                call("api/musicvolume", ["value": String(format: "%.2f", newValue)])
            }

            // MARK: Gefahrenzone (eingeklappt, ganz unten)
            Section {
                DisclosureGroup(isExpanded: $showDanger) {
                    Button("Alles zurücksetzen", role: .destructive) {
                        confirmReset = true
                    }
                } label: {
                    Label("Alles zurücksetzen", systemImage: "arrow.counterclockwise")
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("Entfernt alle Spieler und Punkte, beendet die Automatik und löscht den gespeicherten Spielstand.")
            }
        }
        .alert(pendingConfirm?.title ?? "",
               isPresented: Binding(
                   get: { pendingConfirm != nil },
                   set: { if !$0 { pendingConfirm = nil } }
               ),
               presenting: pendingConfirm) { action in
            Button(action.buttonTitle, role: .destructive) {
                switch action {
                case .next:
                    runAction("next") { call("api/nextquestion", [:]) }
                case .abort:
                    runAction("abort") { call("api/abort", [:]) }
                case .finish:
                    runAction("finish") { call("api/finish", [:]) }
                }
                pendingConfirm = nil
            }
            Button("Abbrechen", role: .cancel) { pendingConfirm = nil }
        } message: { action in
            Text(action.message)
        }
        .onAppear { botCount = bots }
        .task {
            var tick = 0
            while !Task.isCancelled {
                refreshDiagnostics()
                if tick % 3 == 0 { refreshAIUsers() }
                tick += 1
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
        .alert("Spieler umbenennen", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("Neuer Name", text: $renameDraft)
            Button("Speichern") {
                if let old = renameTarget {
                    call("api/player/setname", ["name": old, "new": renameDraft])
                }
                renameTarget = nil
            }
            Button("Abbrechen", role: .cancel) { renameTarget = nil }
        } message: {
            Text("Maximal 10 Zeichen. Punkte und Stimmen bleiben erhalten.")
        }
        .alert("Antwort", isPresented: $showAnswer) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(revealedAnswer ?? "Noch keine Antwort hinterlegt.")
        }
        .confirmationDialog("Alles zurücksetzen?", isPresented: $confirmReset,
                            titleVisibility: .visible) {
            Button("Zurücksetzen", role: .destructive) {
                call("api/reset", [:])
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Alle Spieler werden rausgeworfen, Punkte gelöscht und die Runde wird beendet.")
        }
    }

    private func playerRow(_ player: PlayerStatus) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(player.online ? Color.green : Color.red)
                .frame(width: 8, height: 8)

            Text(player.name)
                .foregroundStyle(Color(hex: player.color) ?? .primary)
                .lineLimit(1)

            if player.name == settings.hostPlayerDisplayName {
                Text("(Du)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                call("api/player/points", ["name": player.name, "delta": "-1"])
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Punkt abziehen")

            Text("\(player.points)")
                .monospacedDigit()
                .frame(minWidth: 28)

            Button {
                call("api/player/points", ["name": player.name, "delta": "1"])
            } label: {
                Image(systemName: "plus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Punkt geben")

            Menu {
                Button(aiUsers.contains(player.name) ? "KI-Antwort verbieten" : "KI-Antwort erlauben") {
                    toggleAI(for: player.name)
                }
                Button("Neuen Namen erzwingen") {
                    call("api/player/rename", ["name": player.name])
                }
            } label: {
                Image(systemName: aiUsers.contains(player.name)
                      ? "sparkles"
                      : "sparkles.rectangle.stack")
                    .foregroundStyle(aiUsers.contains(player.name) ? .orange : .secondary)
            }
            .accessibilityLabel("KI-Verfeinerung für \(player.name)")
        }
    }

    private func refreshAIUsers() {
        guard let base = host.baseURL else { return }
        URLSession.shared.dataTask(with: base.appendingPathComponent("api/ai/users")) { data, _, _ in
            guard let data,
                  let names = try? JSONSerialization.jsonObject(with: data) as? [String] else { return }
            DispatchQueue.main.async { aiUsers = Set(names) }
        }.resume()
    }

    private func toggleAI(for name: String) {
        let allow = !aiUsers.contains(name)
        call("api/ai/user", ["name": name, "allow": allow ? "1" : "0"])
        if allow { aiUsers.insert(name) } else { aiUsers.remove(name) }
    }

    private func revealAnswer() {
        guard let base = host.baseURL else { return }
        URLSession.shared.dataTask(with: base.appendingPathComponent("api/answer")) { data, _, _ in
            var message = "Noch keine Antwort hinterlegt."
            if let data,
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let answer = root["answer"] as? String ?? ""
                let question = root["question"] as? String ?? ""
                if !answer.isEmpty {
                    message = question.isEmpty ? answer : "\(question)\n\n\(answer)"
                } else if !question.isEmpty {
                    message = "\(question)\n\nNoch keine Antwort hinterlegt."
                }
            }
            DispatchQueue.main.async {
                revealedAnswer = message
                showAnswer = true
            }
        }.resume()
    }

    private var phaseLabel: String {
        switch phase {
        case "question": return "Frage läuft"
        case "voting": return "Abstimmung"
        case "results": return "Ergebnis"
        default: return phase.isEmpty ? "Bereit" : phase
        }
    }

    private var phaseColor: Color {
        switch phase {
        case "question": return .blue
        case "voting": return .orange
        case "results": return .green
        default: return .secondary
        }
    }

    private func runAction(_ key: String, _ work: @escaping () -> Void) {
        busyAction = key
        work()
        Task {
            try? await Task.sleep(for: .seconds(1.0))
            if busyAction == key { busyAction = nil }
            refreshDiagnostics()
            monitor.refreshNow()
        }
    }

    private func refreshDiagnostics() {
        guard let base = host.baseURL else { return }
        var request = URLRequest(url: base.appendingPathComponent("api/diagnostics"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            let question = root["question"] as? String ?? ""
            let phase = root["phase"] as? String ?? ""
            let seconds = root["phaseSeconds"] as? Int ?? 0
            let pending = root["pending"] as? [String] ?? []
            let answers = root["answers"] as? [[String: Any]] ?? []
            let votes = root["votes"] as? [String: String] ?? [:]
            let volume = root["musicVolume"] as? Double

            DispatchQueue.main.async {
                currentQuestion = question
                self.phase = phase
                phaseSeconds = seconds
                pendingPlayers = pending
                answerCount = answers.count
                voteCount = votes.count
                if let volume { musicVolume = volume }
            }
        }.resume()
    }

    private var speakingHint: String {
        if let code = speakingLanguage,
           let language = SpeechService.languages.first(where: { $0.code == code }) {
            return "Liest auf \(language.title) …"
        }
        if currentQuestion.isEmpty {
            return "Liest die aktuelle Frage mit der Stimme der gewählten Sprache vor (ohne Übersetzung)."
        }
        return "Aktuelle Frage: \(currentQuestion)"
    }

    private func speakCurrentQuestion(in language: SpeechService.Language) {
        let text = currentQuestion.isEmpty ? "Noch keine Frage gesendet" : currentQuestion
        speakingLanguage = language.code
        Task {
            let screens = await askScreen(toSpeak: language.code)
            // Nur lokal sprechen, wenn kein Screen verbunden ist (sonst Doppelton).
            if screens == 0 {
                SpeechService.shared.speakSystemOnly(text, language: language)
            }
            try? await Task.sleep(for: .seconds(1.0))
            if speakingLanguage == language.code { speakingLanguage = nil }
        }
    }

    /// Stößt das Sprechen am Screen an; liefert die Anzahl verbundener Screens.
    private func askScreen(toSpeak code: String) async -> Int {
        guard let base = host.baseURL else { return 0 }
        var components = URLComponents(url: base.appendingPathComponent("api/speak"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "lang", value: code)]
        guard let url = components?.url else { return 0 }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let screens = root["screens"] as? Int else { return 0 }
        return screens
    }

    private func call(_ path: String, _ query: [String: String]) {
        guard let base = host.baseURL else { return }
        var components = URLComponents(url: base.appendingPathComponent(path),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components?.url else { return }
        URLSession.shared.dataTask(with: url) { [weak monitor] _, _, _ in
            Task { @MainActor in
                monitor?.refreshNow()
            }
        }.resume()
    }
}


// MARK: - Bestätigungen

enum ConfirmAction: String, Identifiable {
    case next, abort, finish

    var id: String { rawValue }

    var title: String {
        switch self {
        case .next: return "Wirklich eine neue Frage starten?"
        case .abort: return "Runde wirklich abbrechen?"
        case .finish: return "Spiel beenden und Endstand zeigen?"
        }
    }

    var message: String {
        switch self {
        case .next:
            return "Es liegen bereits Antworten oder Stimmen vor. Die aktuelle Runde geht verloren."
        case .abort:
            return "Antworten und Stimmen dieser Runde werden verworfen. Punkte und Spieler bleiben erhalten."
        case .finish:
            return "Es wird ein Podium mit den besten Spielern und der besten Lüge angezeigt."
        }
    }

    var buttonTitle: String {
        switch self {
        case .next: return "Neue Frage starten"
        case .abort: return "Runde abbrechen"
        case .finish: return "Endstand anzeigen"
        }
    }
}
