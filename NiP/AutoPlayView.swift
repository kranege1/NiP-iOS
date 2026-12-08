//
//  AutoPlayView.swift
//  NiP
//
//  Steuerung des Automatik-Modus: Spielarten wählen, Runden festlegen,
//  bestätigen dass alle da sind, dann läuft die Runde selbst weiter.
//

import SwiftUI
import Combine

struct AutoPlayStatus: Decodable {
    var enabled: Bool
    var round: Int
    var rounds: Int
    var phase: String
    var areas: [String]
    var answers: Int
    var votes: Int
    var total: Int
    var question: String
    var freePlay: Bool
}

@MainActor
final class AutoPlayModel: ObservableObject {
    @Published var areas: [String] = []
    @Published var status: AutoPlayStatus?
    @Published var errorText: String?

    private var base: URL?

    func start(baseURL: URL) {
        base = baseURL
    }

    func refresh() async {
        guard let base else { return }
        async let areasTask = fetchAreas(base)
        async let statusTask = fetchStatus(base)
        let (loadedAreas, loadedStatus) = await (areasTask, statusTask)
        if let loadedAreas { areas = loadedAreas }
        if let loadedStatus { status = loadedStatus }
    }

    func command(_ path: String, query: [URLQueryItem] = []) async {
        guard let base else { return }
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = query.isEmpty ? nil : query
        guard let url = components?.url else { return }
        _ = try? await URLSession.shared.data(from: url)
        await refresh()
    }

    private func fetchAreas(_ base: URL) async -> [String]? {
        guard let (data, _) = try? await URLSession.shared.data(from: base.appendingPathComponent("api/terms/areas")) else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    private func fetchStatus(_ base: URL) async -> AutoPlayStatus? {
        guard let (data, _) = try? await URLSession.shared.data(from: base.appendingPathComponent("api/autoplay")) else { return nil }
        return try? JSONDecoder().decode(AutoPlayStatus.self, from: data)
    }
}

struct AutoPlayView: View {
    @ObservedObject var host: HostController
    @ObservedObject var settings: AppSettings
    @ObservedObject var monitor: PlayerStatusMonitor
    let dismiss: () -> Void

    @StateObject private var model = AutoPlayModel()
    @State private var selectedAreas: Set<String> = []
    @State private var rounds = 5
    @State private var freePlay = false
    @State private var allPresent = false

    private var onlineCount: Int { monitor.players.filter(\.online).count }

    private var humanOnlineCount: Int {
        monitor.players.filter { $0.online && !$0.name.hasPrefix("#") }.count
    }

    private func remove(_ player: PlayerStatus) {
        guard let base = host.baseURL else { return }
        var components = URLComponents(url: base.appendingPathComponent("api/player/remove"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "name", value: player.name)]
        guard let url = components?.url else { return }
        URLSession.shared.dataTask(with: url).resume()
    }
    private var isRunning: Bool { model.status?.enabled ?? false }

    var body: some View {
        NavigationStack {
            Form {
                if isRunning {
                    runningSection
                } else {
                    setupSections
                }
            }
            .navigationTitle("Automatik")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig", action: dismiss)
                }
            }
            .task {
                selectedAreas = Set(settings.autoAreas)
                rounds = settings.autoRounds
                freePlay = settings.autoFreePlay
                while !Task.isCancelled {
                    // Der Port kann beim Öffnen noch fehlen – darum hier
                    // bei jedem Durchlauf nachziehen.
                    if let base = host.baseURL {
                        model.start(baseURL: base)
                    }
                    await model.refresh()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    // MARK: - Laufender Betrieb

    private var runningSection: some View {
        Group {
            Section("Läuft") {
                LabeledContent("Runde", value: roundText)
                LabeledContent("Phase", value: phaseText)
                LabeledContent("Antworten", value: "\(model.status?.answers ?? 0) / \(model.status?.total ?? 0)")
                LabeledContent("Stimmen", value: "\(model.status?.votes ?? 0) / \(model.status?.total ?? 0)")
                if let question = model.status?.question, !question.isEmpty {
                    LabeledContent("Frage", value: question)
                }
            }

            Section {
                Button("Weiter schieben") {
                    Task { await model.command("api/autoplay/advance") }
                }
                Button("Automatik stoppen", role: .destructive) {
                    Task { await model.command("api/autoplay/stop") }
                }
            } footer: {
                Text("„Weiter schieben“ überspringt das Warten auf fehlende Antworten oder Stimmen.")
            }
        }
    }

    // MARK: - Einrichtung

    private var setupSections: some View {
        Group {
            Section {
                NavigationLink {
                    AreaSelectionView(areas: model.areas, selection: $selectedAreas) { updated in
                        settings.autoAreas = Array(updated)
                    }
                } label: {
                    LabeledContent("Spielarten",
                                   value: selectedAreas.isEmpty ? "Alle" : "\(selectedAreas.count) gewählt")
                }
            } header: {
                Text("Spielarten")
            } footer: {
                Text(selectedAreas.isEmpty
                     ? "Nichts ausgewählt – es werden alle Spielarten verwendet."
                     : "Nur die gewählten Bereiche kommen in der Automatik vor.")
            }

            Section {
                Picker("Ende", selection: $freePlay) {
                    Text("Feste Runden").tag(false)
                    Text("Freies Spiel").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: freePlay) { _, newValue in settings.autoFreePlay = newValue }

                if !freePlay {
                    Stepper("\(rounds) Runden", value: $rounds, in: 1...30)
                        .onChange(of: rounds) { _, newValue in settings.autoRounds = newValue }
                }
            } header: {
                Text("Spielende")
            } footer: {
                Text(freePlay
                     ? "Freies Spiel: Die Runden laufen weiter, bis du die Automatik stoppst."
                     : "Nach der letzten Runde endet die Automatik automatisch.")
            }

            Section {
                ForEach(monitor.players) { player in
                    HStack {
                        Circle()
                            .fill(player.online ? Color.green : Color.red)
                            .frame(width: 8, height: 8)
                        Text(player.name)
                        Spacer()
                        Text(player.online ? "online" : "offline")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Entfernen", role: .destructive) {
                            remove(player)
                        }
                    }
                    .contextMenu {
                        Button("Entfernen", role: .destructive) { remove(player) }
                    }
                }
                Toggle("Alle Spieler sind eingeloggt", isOn: $allPresent)
            } header: {
                Text("Spieler")
            } footer: {
                if onlineCount > 0 && humanOnlineCount == 0 {
                    Text("Nur Bots aktiv – die Automatik wartet beim Start auf den ersten menschlichen Spieler.")
                } else {
                    Text("\(onlineCount) von \(monitor.players.count) verbunden. Die Bestätigung ist Pflicht, damit die Automatik nicht ohne Spieler startet.")
                }
            }

            Section {
                Button {
                    Task {
                        let query = [
                            URLQueryItem(name: "areas", value: selectedAreas.joined(separator: ",")),
                            URLQueryItem(name: "rounds", value: String(freePlay ? 0 : rounds))
                        ]
                        await model.command("api/autoplay/start", query: query)
                        allPresent = false
                    }
                } label: {
                    Label("Automatik starten", systemImage: "play.circle.fill")
                }
                .disabled(!allPresent || onlineCount == 0)
            } footer: {
                Text("Die App stellt die Fragen selbst, wartet auf alle Antworten, startet die Abstimmung und beginnt die nächste Runde.")
            }
        }
    }

    private var roundText: String {
        guard let status = model.status else { return "—" }
        if status.freePlay || status.rounds == 0 {
            return "Runde \(status.round)"
        }
        return "Runde \(status.round) von \(status.rounds)"
    }

    private var phaseText: String {
        switch model.status?.phase {
        case "question": return "Frage läuft"
        case "voting": return "Abstimmung"
        case "results": return "Ergebnis"
        case "lobby": return "Warte auf ersten Spieler …"
        default: return "Lobby"
        }
    }
}


struct AreaSelectionView: View {
    let areas: [String]
    @Binding var selection: Set<String>
    let onChange: (Set<String>) -> Void

    /// Sonderrrunden mit eigener Spielmechanik.
    private static let specialAreas: Set<String> = [
        "TABU", "RATE DAS LAND", "RATE DIE STADT", "ACTIVITY", "SPRACHEN"
    ]

    private var classicAreas: [String] {
        areas.filter { !Self.specialAreas.contains($0) }
    }

    private var specialAreas: [String] {
        areas.filter { Self.specialAreas.contains($0) }
    }

    var body: some View {
        List {
            Section {
                Button {
                    selection.removeAll()
                    onChange(selection)
                } label: {
                    HStack {
                        Text("Alle Spielarten")
                        Spacer()
                        if selection.isEmpty {
                            Image(systemName: "checkmark").foregroundStyle(.orange)
                        }
                    }
                }
                .tint(.primary)

                Button {
                    selection = Set(classicAreas)
                    onChange(selection)
                } label: {
                    HStack {
                        Text("Alle NiP-Bereiche")
                        Spacer()
                        if selection == Set(classicAreas) {
                            Image(systemName: "checkmark").foregroundStyle(.orange)
                        }
                    }
                }
                .tint(.primary)

                Button {
                    selection = Set(specialAreas)
                    onChange(selection)
                } label: {
                    HStack {
                        Text("Nur Sonderrrunden")
                        Spacer()
                        if selection == Set(specialAreas) {
                            Image(systemName: "checkmark").foregroundStyle(.orange)
                        }
                    }
                }
                .tint(.primary)
            } footer: {
                Text(selection.isEmpty
                     ? "Nichts ausgewählt – es werden alle Bereiche verwendet."
                     : "\(selection.count) von \(areas.count) Bereichen aktiv.")
            }

            Section {
                ForEach(classicAreas, id: \.self) { area in
                    row(for: area)
                }
            } header: {
                Text("NiP-Bereiche")
            } footer: {
                Text("Klassische Runden: Begriff zeigen, Lügen erfinden, echte Definition raten.")
            }

            Section {
                ForEach(specialAreas, id: \.self) { area in
                    row(for: area)
                }
            } header: {
                Text("Sonderrrunden")
            } footer: {
                Text("TABU: Wort beschreiben ohne Tabu-Wörter · RATE: Kartenstichworte · ACTIVITY: pantomimisch · SPRACHEN: Sätze.")
            }
        }
        .navigationTitle("Spielarten")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(for area: String) -> some View {
        Button {
            if selection.contains(area) { selection.remove(area) }
            else { selection.insert(area) }
            onChange(selection)
        } label: {
            HStack {
                Text(area).foregroundStyle(.primary)
                Spacer()
                if selection.contains(area) {
                    Image(systemName: "checkmark").foregroundStyle(.orange)
                }
            }
            .contentShape(Rectangle())
        }
        .tint(.primary)
    }
}
