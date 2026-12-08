//
//  DiagnosticsView.swift
//  NiP
//
//  Netzwerk- und Serverdiagnose – nur für die Spielleitung.
//

import SwiftUI
import Network
import Combine

/// Grober Verbindungstyp des Geräts (WLAN, Mobilfunk, offline).
@MainActor
final class NetworkPathMonitor: ObservableObject {
    @Published private(set) var summary = "unbekannt"

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "de.gerald.NiP.path")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let text: String
            if path.status != .satisfied {
                text = "offline"
            } else if path.usesInterfaceType(.wifi) {
                text = "WLAN"
            } else if path.usesInterfaceType(.cellular) {
                text = "Mobilfunk"
            } else if path.usesInterfaceType(.wiredEthernet) {
                text = "Ethernet"
            } else {
                text = "andere"
            }

            Task { @MainActor in self?.summary = text }
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}

struct ServerDiagnostics: Decodable {
    var port: Int
    var clients: Int
    var players: Int
    var online: Int
    var phase: String
    var question: String
    var hasRealAnswer: Bool
    var answers: Int
    var votes: Int
    var speakDebug: String?
}

struct DiagnosticsView: View {
    @ObservedObject var host: HostController
    @ObservedObject var settings: AppSettings
    @ObservedObject var monitor: PlayerStatusMonitor
    let openQR: () -> Void
    let dismiss: () -> Void

    @StateObject private var pathMonitor = NetworkPathMonitor()
    @State private var diagnostics: ServerDiagnostics?
    @State private var copyFeedback = false

    private var address: String {
        guard let port = host.port else { return "—" }
        return "http://\(host.lanAddress ?? "127.0.0.1"):\(port)"
    }

    private var uptime: String {
        guard let start = host.startedAt else { return "—" }
        let seconds = Int(Date().timeIntervalSince(start))
        let minutes = seconds / 60
        return minutes < 1 ? "\(seconds) s" : "\(minutes) min"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    HStack {
                        Text("Status")
                        Spacer()
                        Label(host.isRunning ? "läuft" : "gestoppt",
                              systemImage: host.isRunning ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(host.isRunning ? .green : .red)
                    }
                    LabeledContent("Adresse", value: address)
                    LabeledContent("Auffindbarkeit") {
                        if host.bonjourUnavailable {
                            Text("nur per Adresse")
                                .foregroundStyle(.orange)
                        } else {
                            Text("Bonjour")
                        }
                    }
                    LabeledContent("Laufzeit", value: uptime)
                }

                Section("Netzwerk") {
                    LabeledContent("Verbindung", value: pathMonitor.summary)
                    LabeledContent("IP", value: host.lanAddress ?? "—")
                    LabeledContent("Port", value: host.port.map(String.init) ?? "—")
                }

                Section("Verbindungen") {
                    LabeledContent("WebSocket-Clients", value: "\(diagnostics?.clients ?? 0)")
                    LabeledContent("Spieler online", value: "\(monitor.players.filter(\.online).count)")
                    LabeledContent("Spieler gesamt", value: "\(monitor.players.count)")
                }

                Section("Spiel") {
                    LabeledContent("Phase", value: phaseText)
                    if let diagnostics, !diagnostics.question.isEmpty {
                        LabeledContent("Frage", value: diagnostics.question)
                    }
                    LabeledContent("Antworten", value: "\(diagnostics?.answers ?? 0)")
                    LabeledContent("Stimmen", value: "\(diagnostics?.votes ?? 0)")
                    if let debug = diagnostics?.speakDebug, !debug.isEmpty, debug != "—" {
                        LabeledContent("Sprachausgabe", value: debug)
                    }
                }

                if host.bonjourUnavailable {
                    Section {
                        Text("Die Spieler finden diesen Host nicht automatisch. Meist fehlt die Freigabe „Lokales Netzwerk“.")
                            .font(.footnote)
                        Button("Einstellungen öffnen") { openSystemSettings() }
                    } header: {
                        Text("Auffindbarkeit eingeschränkt")
                    } footer: {
                        Text("Einstellungen → Datenschutz & Sicherheit → Lokales Netzwerk → NiP einschalten. Danach die App wieder öffnen.")
                    }
                }

                if let error = host.errorText {
                    Section("Letzter Fehler") {
                        Text(error).foregroundStyle(.red)
                    }
                }

                Section {
                    Button("Server neu starten") {
                        host.restart()
                    }
                    Button("QR-Code anzeigen", action: openQR)
                    Button(copyFeedback ? "Adresse kopiert" : "Adresse kopieren") {
                        UIPasteboard.general.string = address
                        copyFeedback = true
                    }
                }
            }
            .navigationTitle("Diagnose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig", action: dismiss)
                }
            }
            .task {
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    private var phaseText: String {
        switch diagnostics?.phase {
        case "question": return "Frage läuft"
        case "voting": return "Abstimmung"
        case "results": return "Ergebnis"
        default: return "Lobby"
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func load() async {
        guard let base = host.baseURL else { diagnostics = nil; return }
        let url = base.appendingPathComponent("api/diagnostics")
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
        diagnostics = try? JSONDecoder().decode(ServerDiagnostics.self, from: data)
    }
}
