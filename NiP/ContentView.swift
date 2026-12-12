//
//  ContentView.swift
//  NiP
//

import SwiftUI
import WebKit

struct ContentView: View {
    @StateObject private var settings = AppSettings()
    @StateObject private var host = HostController.shared
    @State private var didCheckInitialRole = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let role = settings.role {
                RoleShell(role: role, settings: settings, host: host)
                    .id(role.rawValue)
            } else {
                RolePickerView(settings: settings)
            }
        }
        .tint(.orange)
        .preferredColorScheme(.dark)
        .onAppear {
            // Einmal pro App-Start: Rolle neu abfragen (abschaltbar).
            guard !didCheckInitialRole else { return }
            didCheckInitialRole = true
            let overridden = UserDefaults.standard.string(forKey: "role") != nil
            if settings.askRoleOnLaunch && !overridden { settings.role = nil }
        }
        .onChange(of: settings.keepAwake) { _, newValue in
            UIApplication.shared.isIdleTimerDisabled = newValue
        }
        .onChange(of: scenePhase) { _, phase in
            // Nach dem Zurückkehren den Host wieder hochfahren; der Zustand
            // kommt aus der Persistenz, die Spieler verbinden sich selbst neu.
            guard phase == .active, settings.role == .admin else { return }
            host.startIfNeeded()
            // Bonjour erneut versuchen, falls die Freigabe inzwischen kam.
            if host.bonjourUnavailable { host.restart() }
        }
    }
}

// MARK: - Gerät in einer Rolle

struct RoleShell: View {
    let role: AppRole
    @ObservedObject var settings: AppSettings
    @ObservedObject var host: HostController

    @State private var webTab: WebTab?
    @State private var playerTab: WebTab?
    @State private var adminMode: AdminMode =
        UserDefaults.standard.string(forKey: "adminMode") == "play" ? .play : .host
    @State private var activeSheet: ActiveSheet?
    @State private var selectedHost: URL?
    @StateObject private var monitor = PlayerStatusMonitor()
    @State private var showJoinHint = false
    @State private var playerName: String?
    @State private var currentArea = ""
    @State private var gameFinished = false
    @State private var finalStandings: [FinalStanding] = []
    @State private var finalBestLie = ""
    @State private var dismissedFinal = false

    private var isHost: Bool { role == .admin }

    private var baseURL: URL? {
        if isHost { return host.baseURL }
        if role == .player || role == .screen { return selectedHost ?? settings.manualURL }
        return settings.manualURL
    }

    /// Spieler starten mit der Host-Suche, sofern keine Adresse hinterlegt ist.
    private var needsDiscovery: Bool {
        (role == .player || role == .screen)
            && selectedHost == nil
            && settings.manualURL == nil
    }

    private var shareURL: URL? {
        guard isHost, let port = host.port, let ip = host.lanAddress else { return host.baseURL }
        return URL(string: "http://\(ip):\(port)")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isHost { modePicker }
                if !monitor.players.isEmpty { PlayerStatusBar(players: monitor.players) }
                if isHost && showJoinHint { joinHint }

                ZStack(alignment: .top) { stepContent }
                    .overlay {
                        if (isHost || role == .player), gameFinished, !dismissedFinal {
                            FinalStandingsOverlay(standings: finalStandings,
                                                  bestLie: finalBestLie,
                                                  isHost: isHost) {
                                if isHost {
                                    startNewGameAfterFinal()
                                } else {
                                    dismissedFinal = true
                                }
                            }
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if isHost, adminMode == .play, currentArea.uppercased().contains("SPRACHEN") {
                            HostSpeakBar(baseURL: baseURL)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 10)
                        }
                    }
            }
            .navigationBarTitleDisplayMode(.inline)
            .task(id: adminMode) {
                guard isHost || role == .player else { return }
                while !Task.isCancelled {
                    await refreshArea()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) { titleView }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Neu laden", systemImage: "arrow.clockwise") { webTab?.reload() }
                    if isHost {
                        Button("QR-Code anzeigen", systemImage: "qrcode") { activeSheet = .qr }
                    }
                    Button("Einstellungen", systemImage: "gearshape") { activeSheet = .settings }
                }
            }
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .onAppear {
            // Alte Web-Ressourcen im WKWebView-Cache verwerfen (Namen/Session
            // im LocalStorage bleiben erhalten).
            clearWebCacheIfNeeded()
            UIApplication.shared.isIdleTimerDisabled = settings.keepAwake
            if isHost { host.startIfNeeded() }
            if let baseURL { monitor.start(baseURL: baseURL) }
            ensurePlayerTab()

            #if DEBUG
            // UI-Test: -restartAfter 5 startet den Server nach 5 Sekunden neu.
            let delay = UserDefaults.standard.double(forKey: "restartAfter")
            if isHost, delay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { host.restart() }
            }
            #endif
            if role != .admin, let manual = settings.manualURL {
                selectedHost = manual
            }
            buildTabIfPossible()

            #if DEBUG
            if let raw = UserDefaults.standard.string(forKey: "sheet"),
               let sheet = ActiveSheet(rawValue: raw) {
                activeSheet = sheet
            }
            #endif
        }
        .onChange(of: host.port) { _, _ in
            buildTabIfPossible()
            ensurePlayerTab()
            if let baseURL { monitor.start(baseURL: baseURL) }

            // Neuer Port (z. B. nach Neustart): WebView auf die neue Adresse
            // umziehen, sonst hängt sie am alten Port fest.
            if isHost, let base = host.baseURL {
                if adminMode == .play, let playerTab { playerTab.load(baseURL: base) }
                ensureAutoPlayForPlayMode()
            }
        }
        .onChange(of: adminMode) { _, _ in
            ensurePlayerTab()
            ensureAutoPlayForPlayMode()
        }

        .onDisappear { monitor.stop() }
        .task(id: isHost) {
            guard isHost else { return }
            try? await Task.sleep(for: .seconds(25))
            if !monitor.players.contains(where: { $0.online }) { showJoinHint = true }
        }
        .onChange(of: monitor.players) { _, list in
            if list.contains(where: { $0.online }) { showJoinHint = false }
        }
        .onChange(of: settings.serverURLString) { _, _ in
            guard !isHost else { return }
            if role == .player || role == .screen { selectedHost = settings.manualURL }
            if let webTab, let baseURL { webTab.load(baseURL: baseURL) }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .settings:
                SettingsView(settings: settings, host: isHost ? host : nil) { activeSheet = nil }
            case .areas:
                NavigationStack {
                    AreaSelectionView(areas: TermPool.areas,
                                      selection: Binding(
                                        get: { Set(settings.autoAreas) },
                                        set: { settings.autoAreas = Array($0) }
                                      )) { _ in }
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Fertig") {
                                    activeSheet = nil
                                    ensureAutoPlayForPlayMode()
                                }
                            }
                        }
                }

            case .diagnostics:
                DiagnosticsView(host: host,
                                settings: settings,
                                monitor: monitor,
                                openQR: { activeSheet = .qr },
                                dismiss: { activeSheet = nil })

            case .qr:
                if let shareURL {
                    QRCodeView(url: shareURL,
                               ssid: settings.hotspotSSID,
                               password: settings.hotspotPassword) { activeSheet = nil }
                }
            }
        }
    }

    /// Hinweis, wenn nach 25 Sekunden niemand beigetreten ist.
    private var joinHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Noch kein Spieler verbunden")
                    .font(.footnote.weight(.semibold))
                Text("Tipp: Hotspot aktivieren und den QR-Code als WLAN zeigen.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Button("QR") { activeSheet = .qr }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    private var hostControls: some View {
        HostControlView(
            host: host,
            settings: settings,
            monitor: monitor,
            openAreas: { activeSheet = .areas },
            openDiagnostics: { activeSheet = .diagnostics },
            openQR: { activeSheet = .qr }
        )
    }

    @ViewBuilder
    private var stepContent: some View {
        if needsDiscovery {
            DiscoveryView(
                onSelect: { url in
                    selectedHost = url
                    buildTab(with: url)
                },
                onChangeRole: { settings.role = nil }
            )
        } else if isHost && adminMode == .host {
            hostControls
        } else if isHost && adminMode == .play {
            if let playerTab {
                WebViewRepresentable(webView: playerTab.webView)
                    .background(Color(.systemBackground))
            } else {
                startingView
            }
        } else if let webTab {
            webContent(webTab)
        } else {
            startingView
        }
    }

    @ViewBuilder
    private func webContent(_ tab: WebTab) -> some View {
        WebViewRepresentable(webView: tab.webView)
            .background(Color(.systemBackground))

        if tab.isLoading && tab.progress < 1 {
            ProgressView(value: tab.progress)
                .progressViewStyle(.linear)
                .tint(.orange)
                .frame(height: 2)
        }

        if let error = tab.errorText {
            ConnectionErrorView(
                message: error,
                retry: { tab.reload() },
                rediscover: isHost ? nil : { resetToDiscovery() }
            )
        }
    }

    private func resetToDiscovery() {
        webTab = nil
        selectedHost = nil
    }

    private var modePicker: some View {
        Picker("Modus", selection: $adminMode) {
            Text("Leitung").tag(AdminMode.host)
            Text("Spielen").tag(AdminMode.play)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.systemBackground))
    }

    private var startingView: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Lokaler Server startet …")
                .font(.headline)
            if let error = host.errorText {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }

    private var titleView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                if role == .player, let playerName, !playerName.isEmpty {
                    HStack(spacing: 0) {
                        Text("Spieler: (")
                        Text(playerName).foregroundStyle(playerTint)
                        Text(")")
                    }
                    .font(.headline)
                } else {
                    Text(role.title)
                        .font(.headline)
                }
                if role == .screen {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .accessibilityLabel("Live")
                }
            }
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(titleText), \(subtitle)")
    }

    /// Farbe des eigenen Spielers (aus der Serverliste).
    private var playerTint: Color {
        guard let playerName,
              let status = monitor.players.first(where: { $0.name == playerName }),
              let color = Color(hex: status.color) else { return .primary }
        return color
    }

    private var titleText: String {
        if role == .player, let playerName, !playerName.isEmpty {
            return "Spieler: (\(playerName))"
        }
        return role.title
    }

    private var subtitle: String {
        if needsDiscovery { return "Suche im WLAN …" }
        guard isHost else { return baseURL?.host ?? "—" }
        if let port = host.port {
            return "\(host.lanAddress ?? "127.0.0.1"):\(port)"
        }
        return "startet …"
    }

    /// Legt den Spieler-WebView an, wenn die Spielleitung mitspielt.
    private func refreshArea() async {
        guard let base = baseURL else { return }
        guard let (data, _) = try? await URLSession.shared.data(
            from: base.appendingPathComponent("api/diagnostics")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let area = root["area"] as? String ?? ""
        let finished = root["finished"] as? Bool ?? false
        let rawStandings = root["standings"] as? [[String: Any]] ?? []
        let standings = rawStandings.enumerated().map { index, item in
            FinalStanding(id: index,
                          name: item["name"] as? String ?? "",
                          color: item["color"] as? String ?? "",
                          points: item["points"] as? Int ?? 0)
        }
        let best = root["bestLie"] as? [String: Any] ?? [:]
        let bestText = (best["text"] as? String).flatMap { text in
            "🏆 Beste Lüge: \(best["name"] as? String ?? "") – „\(text)“"
        } ?? ""

        await MainActor.run {
            currentArea = area
            if !finished { dismissedFinal = false }
            gameFinished = finished
            finalStandings = standings
            finalBestLie = bestText
        }
    }

    private func startNewGameAfterFinal() {
        guard let base = host.baseURL else { return }
        var request = URLRequest(url: base.appendingPathComponent("api/nextquestion"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request).resume()
        gameFinished = false
    }

    private func ensurePlayerTab() {
        ensureAutoPlayForPlayMode()
        guard isHost, adminMode == .play, playerTab == nil, let baseLocalURL = baseURL else { return }
        var components = URLComponents(url: baseLocalURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "host", value: "1")]
        let url = components?.url ?? baseLocalURL
        playerTab = makeTab(role: .player, baseURL: url,
                            playerName: nil,
                            prefillName: settings.hostPlayerName)
    }

    private func ensureAutoPlayForPlayMode() {
        guard isHost, adminMode == .play, let base = host.baseURL else { return }
        var components = URLComponents(url: base.appendingPathComponent("api/autoplay/start"),
                                       resolvingAgainstBaseURL: false)
        let rounds = settings.autoFreePlay ? 0 : settings.autoRounds
        components?.queryItems = [
            URLQueryItem(name: "areas", value: settings.autoAreas.joined(separator: ",")),
            URLQueryItem(name: "rounds", value: String(rounds)),
            URLQueryItem(name: "keepRound", value: "1")
        ]
        guard let url = components?.url else { return }
        URLSession.shared.dataTask(with: url).resume()
    }

    private func buildTab(with url: URL) {
        webTab = makeTab(role: role, baseURL: url)
    }

    private func makeTab(role tabRole: AppRole, baseURL: URL,
                         playerName seed: String? = nil,
                         prefillName: String? = nil,
                         forceNameEntry: Bool = false) -> WebTab {
        let tab = WebTab(role: tabRole, baseURL: baseURL,
                         playerName: seed, prefillName: prefillName,
                         forceNameEntry: forceNameEntry)
        tab.onPlayerName = { name in playerName = name.isEmpty ? nil : name }
        tab.onStopSpeaking = { SpeechService.shared.stopSpeaking() }
        tab.onSpeak = { text, language, local in
            let lang = SpeechService.languages.first { $0.code == language }
                ?? SpeechService.languages[0]
            if local {
                // Lokal auf dem Screen – sofort, ohne Netzwerk.
                SpeechService.shared.speakSystemOnly(text, language: lang)
            } else {
                SpeechService.shared.speak(text, language: lang)
            }
        }
        return tab
    }

    private func buildTabIfPossible() {
        guard !needsDiscovery, webTab == nil, let baseURL else { return }
        // Die Spielleitung läuft rein nativ – keine Web-Admin-Seite mehr.
        if isHost { return }
        webTab = makeTab(role: role, baseURL: baseURL)
    }
}

// MARK: - Sheets

enum AdminMode: Hashable {
    case host
    case play
}

enum ActiveSheet: String, Identifiable {
    case settings, qr, diagnostics, areas
    var id: String { rawValue }
}

// MARK: - Host-Suche

struct DiscoveryView: View {
    @StateObject private var browser = HostBrowser()
    let onSelect: (URL) -> Void
    var onChangeRole: (() -> Void)?
    @State private var showPermissionHint = false
    @State private var connectingTo: String?
    @State private var autoConnectTask: Task<Void, Never>?

    /// UI-Test: -autoSelectHost YES wählt den ersten Treffer automatisch.
    private let autoSelect = UserDefaults.standard.bool(forKey: "autoSelectHost")

    var body: some View {
        List {
            Section {
                if browser.hosts.isEmpty {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Suche Spielleitung …")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    ForEach(browser.hosts) { host in
                        Button {
                            guard connectingTo == nil else { return }
                            autoConnectTask?.cancel()
                            connectingTo = host.id
                            DispatchQueue.main.async {
                                browser.stop()
                                onSelect(host.url)
                            }
                        } label: {
                            hostRow(host)
                        }
                        .tint(.primary)
                        .listRowBackground(connectingTo == host.id ? Color.orange.opacity(0.16) : nil)
                    }
                }
            } header: {
                Text("Spiele in der Nähe")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Die Spielleitung muss das Spiel gestartet haben und im selben WLAN sein. Alternativ lässt sich die Adresse in den Einstellungen eintragen.")

                    if showPermissionHint && browser.hosts.isEmpty {
                        Text("Nichts gefunden? Prüfe „Lokales Netzwerk“ unter Einstellungen → Datenschutz & Sicherheit.")
                            .foregroundStyle(.orange)
                        Button("Einstellungen öffnen") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    if let onChangeRole {
                        Button("Rolle wechseln", action: onChangeRole)
                            .buttonStyle(.bordered)
                            .padding(.top, 4)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .onAppear {
            browser.start()
            Task {
                try? await Task.sleep(for: .seconds(8))
                showPermissionHint = true
            }
        }
        .onDisappear {
            autoConnectTask?.cancel()
            browser.stop()
        }
        .refreshable { browser.stop(); browser.start() }
        .onChange(of: browser.hosts) { _, hosts in
            guard connectingTo == nil else { return }
            if autoSelect, let first = hosts.first {
                connectingTo = first.id
                browser.stop()
                onSelect(first.url)
                return
            }
            autoConnectTask?.cancel()
            guard hosts.count == 1, let only = hosts.first else { return }
            autoConnectTask = Task {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, connectingTo == nil,
                      browser.hosts.count == 1, let target = browser.hosts.first else { return }
                connectingTo = target.id
                browser.stop()
                onSelect(target.url)
            }
        }
    }
}

// MARK: - Rollenwahl beim ersten Start

extension DiscoveryView {
    fileprivate func hostRow(_ host: HostBrowser.Host) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "ipad.and.iphone")
                .font(.title3)
                .foregroundStyle(.orange)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(host.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(detailText(for: host))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if connectingTo == host.id {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.orange, lineWidth: connectingTo == host.id ? 2 : 0)
                .shadow(color: .orange.opacity(connectingTo == host.id ? 0.6 : 0), radius: 10)
                .padding(.horizontal, -8)
        )
    }

    fileprivate func detailText(for host: HostBrowser.Host) -> String {
        [host.url.host, host.url.port.map { "\($0)" }, host.device]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

struct RolePickerView: View {
    @ObservedObject var settings: AppSettings

    @State private var selectedRole: AppRole?
    @State private var isSwitching = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(AppRole.allCases) { role in
                        Button {
                            guard !isSwitching else { return }
                            selectedRole = role
                            isSwitching = true
                            // Spinner sofort rendern, dann direkt zur Rolle wechseln.
                            DispatchQueue.main.async {
                                settings.changeRole(to: role)
                            }
                        } label: { roleRow(role) }
                            .tint(.primary)
                            .listRowBackground(
                                selectedRole == role
                                ? Color.orange.opacity(0.16)
                                : nil
                            )
                    }
                } header: {
                    Text("Rolle für dieses Gerät")
                } footer: {
                    Text("Die Spielleitung hostet das Spiel direkt auf diesem Gerät. Spieler verbinden sich im selben WLAN.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Nobody is Perfect")
        }
    }

    private func roleRow(_ role: AppRole) -> some View {
        HStack(spacing: 14) {
            Image(systemName: role.systemImage)
                .font(.title3)
                .foregroundStyle(.orange)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(role.headline)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(role.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if selectedRole == role && isSwitching {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: selectedRole == role ? "checkmark.circle.fill" : "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(selectedRole == role ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.orange, lineWidth: selectedRole == role ? 2 : 0)
                .shadow(color: .orange.opacity(selectedRole == role ? 0.65 : 0), radius: 10)
                .padding(.horizontal, -8)
        )
        .accessibilityElement(children: .combine)
        .accessibilityHint("Wählt die Rolle für dieses Gerät")
    }
}

// MARK: - WebView-Brücke

struct WebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - Fehlerzustand

struct ConnectionErrorView: View {
    let message: String
    let retry: () -> Void
    var rediscover: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label("Keine Verbindung", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Erneut versuchen", action: retry)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

            if let rediscover {
                Button("Neues Spiel suchen", action: rediscover)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        }
        .background(Color(.systemBackground))
    }
}

/// Einmal pro App-Start: nur den HTTP-Cache des WKWebView leeren, damit
/// nach einem Update nie alte JS/CSS geladen werden.
func clearWebCacheIfNeeded() {
        let store = WKWebsiteDataStore.default()
        let types: Set<String> = [
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeOfflineWebApplicationCache
        ]
        store.removeData(ofTypes: types, modifiedSince: .distantPast) { }
}

#Preview {
    ContentView()
}


// MARK: - Sprechleiste im Spielmodus

/// Sprachknöpfe, die über der Spielansicht schweben – der Admin kann die
/// aktuelle Frage jederzeit in jeder Sprache wiederholen. Bewusst **ohne
/// Fragetext**, damit die Spielleitung als Mitspieler nichts sieht.
struct HostSpeakBar: View {
    let baseURL: URL?

    @State private var speaking: String?
    @State private var isSprachen = false
    @State private var question = ""
    @State private var stage = ""

    private static let shortCodes: [String: String] = [
        "de-DE": "DE", "en-US": "EN",
        "el-GR": "GR", "hu-HU": "HU", "ja-JP": "JA"
    ]

    var body: some View {
        bar
            .task {
                while !Task.isCancelled {
                    await refresh()
                    try? await Task.sleep(for: .seconds(3))
                }
            }
    }

    private var bar: some View {
        VStack(spacing: 4) {
            if !stage.isEmpty {
                Text("Stufe: " + stageLabel + " – Antworten zählen")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            buttons
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var stageLabel: String {
        guard let language = SpeechService.languages.first(where: { $0.code == stage }) else {
            return stage
        }
        let code = Self.shortCodes[language.code] ?? language.title
        let points = SpeechService.sprachenPoints[language.code] ?? 0
        return "\(code) · \(points)"
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            ForEach(SpeechService.languagesByPoints) { language in
                Button {
                    speak(language)
                } label: {
                    VStack(spacing: 2) {
                        if speaking == language.code {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.caption2)
                        }
                        Text(label(for: language))
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.bordered)
                .tint(language.code == stage ? .green : .orange)
            }
        }
    }

    private func refresh() async {
        guard let baseURL else { return }
        guard let (data, _) = try? await URLSession.shared.data(
            from: baseURL.appendingPathComponent("api/diagnostics")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let area = root["area"] as? String ?? ""
        let text = root["question"] as? String ?? ""
        let chosen = root["sprachenStage"] as? String ?? ""
        await MainActor.run {
            isSprachen = area.uppercased().contains("SPRACHEN")
            question = text
            stage = chosen
        }
    }

    private func label(for language: SpeechService.Language) -> String {
        let code = Self.shortCodes[language.code] ?? language.title
        guard let points = SpeechService.sprachenPoints[language.code] else { return code }
        return "\(code) · \(points)"
    }

    private func speak(_ language: SpeechService.Language) {
        speaking = language.code
        Task {
            let ok = await askScreen(toSpeak: language.code)
            if !ok {
                let text = question.isEmpty ? "Noch keine Frage gesendet" : question
                SpeechService.shared.speakSystemOnly(text, language: language)
            }
            try? await Task.sleep(for: .seconds(1.0))
            if speaking == language.code { speaking = nil }
        }
    }

    private func askScreen(toSpeak code: String) async -> Bool {
        guard let baseURL else { return false }
        var components = URLComponents(url: baseURL.appendingPathComponent("api/speak"),
                                       resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "lang", value: code)]
        guard let url = components?.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["queued"] as? Bool == true else { return false }
        return true
    }

}


// MARK: - Endstand

struct FinalStanding: Identifiable {
    let id: Int
    let name: String
    let color: String
    let points: Int
}

struct FinalStandingsOverlay: View {
    let standings: [FinalStanding]
    let bestLie: String
    var isHost: Bool = true
    let newGame: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("Endstand")
                    .font(.largeTitle.bold())

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(standings) { entry in
                        HStack(spacing: 10) {
                            Text(medal(for: entry.id))
                                .font(.title3)
                                .frame(width: 34)
                            Circle()
                                .fill(Color(hex: entry.color) ?? .orange)
                                .frame(width: 12, height: 12)
                            Text(entry.name)
                                .font(.headline)
                                .lineLimit(1)
                            Spacer()
                            Text("\(entry.points)")
                                .font(.title3.bold())
                                .monospacedDigit()
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .frame(maxHeight: 340)

                if !bestLie.isEmpty {
                    Text(bestLie)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }

                Button(action: newGame) {
                    Label(isHost ? "Neues Spiel starten" : "Verstanden",
                          systemImage: isHost ? "arrow.clockwise" : "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 4)
            }
            .padding(22)
            .frame(maxWidth: 420)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
            .padding(24)
        }
    }

    private func medal(for index: Int) -> String {
        switch index {
        case 0: return "🥇"
        case 1: return "🥈"
        case 2: return "🥉"
        default: return "\(index + 1)."
        }
    }
}
