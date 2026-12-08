//
//  SettingsView.swift
//  NiP
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    var host: HostController?
    let dismiss: () -> Void

    @State private var draft = ""
    @State private var confirmRoleChange = false
    @State private var geminiCheckMessage: String?
    @State private var geminiCheckOK = false
    @State private var geminiChecking = false
    @State private var geminiVoiceMessage: String?
    @State private var geminiVoiceOK = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let host {
                    Section {
                        HStack {
                            Text("Server")
                            Spacer()
                            Label(host.isRunning ? "läuft" : "gestoppt",
                                  systemImage: host.isRunning ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(host.isRunning ? .green : .red)
                        }
                        LabeledContent("Adresse", value: serverAddress(host))
                        if host.port != nil && host.lanAddress == nil {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "wifi.slash").foregroundStyle(.orange)
                                Text("Kein WLAN/Hotspot: Spieler können nicht beitreten, der Server läuft nur auf diesem Gerät.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text("Gerät & Netzwerk")
                    } footer: {
                        Text("QR-Code oben in der Symbolleiste (Berührungssymbol) zeigt Spielern den Beitritt.")
                    }
                }

                if !isHost {
                    Section {
                        TextField("Automatisch suchen", text: $draft)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .submitLabel(.done)
                            .focused($focused)
                            .onSubmit(apply)
                        if !draft.isEmpty {
                            Button("Adresse löschen") { draft = "" }
                                .foregroundStyle(.orange)
                        }
                    } header: {
                        Text("Host-Adresse (optional)")
                    } footer: {
                        Text("Leer lassen: Die App findet den Host automatisch im WLAN. Nur eintragen, wenn die Suche scheitert (z. B. wenn das Netz Geräte voneinander trennt).")
                    }
                }

                Section {
                    LabeledContent("Rolle", value: settings.role?.title ?? "–")
                    Button("Rolle wechseln") {
                        confirmRoleChange = true
                    }
                    .foregroundStyle(.orange)
                    Toggle("Rolle beim Start abfragen", isOn: $settings.askRoleOnLaunch)
                } header: {
                    Text("Gerät")
                } footer: {
                    Text("Ist das aus, merkt sich die App die Rolle für den nächsten Start.")
                }

                if isHost {
                    Section {
                        TextField("Name beim Mitspielen", text: $settings.hostPlayerName)
                            .textInputAutocapitalization(.words)
                            .onChange(of: settings.hostPlayerName) { _, value in
                                if value.count > 10 {
                                    settings.hostPlayerName = String(value.prefix(10))
                                }
                            }
                    } header: {
                        Text("Mitspielen")
                    } footer: {
                        Text("So heißt die Spielleitung im Modus „Spielen“: \(settings.hostPlayerDisplayName). Das Sternchen setzt die App automatisch.")
                    }

                    Section {
                        Picker("Ausgabe", selection: $settings.ttsEngine) {
                            ForEach(SpeechService.Engine.allCases) { engine in
                                Text(engine.title).tag(engine.rawValue)
                            }
                        }
                        Toggle(isOn: $settings.screenSpeaksLocally) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Screen liest selbst")
                                Text("Sofort am iPad, ohne Host-Audio zu erzeugen.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text("Sprachausgabe")
                    } footer: {
                        Text(footerForEngine)
                    }

                    if settings.ttsEngine == "deepseek" {
                        Section {
                            SecureField("DeepSeek API-Key (leer = Bot-Key)", text: $settings.deepseekTTSKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("Stimme (stella oder tide)", text: $settings.deepseekTTSVoice)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } header: {
                            Text("DeepSeek-Stimme")
                        } footer: {
                            Text("Ohne Key oder bei Fehlern spricht die Systemstimme weiter.")
                        }
                    }

                    if settings.ttsEngine == "gemini" {
                        Section {
                            HStack {
                                SecureField("Gemini API-Key", text: $settings.geminiKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()

                                if geminiChecking {
                                    ProgressView()
                                } else if let geminiCheckMessage {
                                    Image(systemName: geminiCheckOK
                                          ? "checkmark.circle.fill"
                                          : "xmark.circle.fill")
                                        .foregroundStyle(geminiCheckOK ? .green : .red)
                                        .accessibilityLabel(geminiCheckOK ? "Key gültig" : "Key ungültig")
                                }
                            }

                            Button {
                                Task { await checkGeminiKey() }
                            } label: {
                                Label("Key prüfen", systemImage: "checkmark.shield")
                            }
                            .disabled(settings.geminiKey.trimmingCharacters(in: .whitespaces).isEmpty || geminiChecking)

                            if let geminiCheckMessage, !geminiChecking {
                                Text(geminiCheckMessage)
                                    .font(.caption)
                                    .foregroundStyle(geminiCheckOK ? .green : .red)
                                    .lineLimit(3)
                            }
                            TextField("Modell", text: $settings.geminiModel)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Picker("Stimme", selection: $settings.geminiVoice) {
                                ForEach(GeminiSpeech.voices, id: \.self) { voice in
                                    Text(voice).tag(voice)
                                }
                            }
                            Button("Stimme testen") {
                                geminiVoiceMessage = nil
                                GeminiSpeech.shared.testVoice { ok, reason in
                                    geminiVoiceOK = ok
                                    geminiVoiceMessage = ok
                                        ? "Gemini-Stimme wird abgespielt" + (reason.map { " (\($0))" } ?? "")
                                        : ("Fehler: " + (reason ?? "unbekannt"))
                                }
                            }

                            if let geminiVoiceMessage {
                                Text(geminiVoiceMessage)
                                    .font(.caption)
                                    .foregroundStyle(geminiVoiceOK ? .green : .red)
                                    .lineLimit(4)
                            }
                            if settings.geminiKey.trimmingCharacters(in: .whitespaces).isEmpty {
                                Label("Kein Key – es liest die Systemstimme", systemImage: "exclamationmark.triangle.fill")
                                    .font(.footnote)
                                    .foregroundStyle(.orange)
                            }
                        } header: {
                            Text("Google Gemini")
                        } footer: {
                            Text("Key von aistudio.google.com (kostenlos startbar). Sprache wird aus dem Text erkannt – deutscher Text wird also deutsch gesprochen. Der Host streamt die Stimme an den Screen.")
                        }
                    }

                    if settings.ttsEngine == "system" || settings.ttsEngine == "cloud" {
                        Section {
                            ForEach(SpeechService.languages) { language in
                                VoiceRow(language: language)
                            }
                        } header: {
                            Text("Stimmen")
                        } footer: {
                            Text("Pro Sprache eine Stimme wählen – die beste installierte wird automatisch genommen.")
                        }
                    }

                    Section {
                        Toggle("Cloud-Stimme verwenden", isOn: $settings.cloudTTSEnabled)
                        if settings.cloudTTSEnabled {
                            SecureField("API-Key", text: $settings.cloudTTSKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("Endpunkt", text: $settings.cloudTTSURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("Modell", text: $settings.cloudTTSModel)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("Stimme", text: $settings.cloudTTSVoice)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    } header: {
                        Text("Cloud-Stimme (optional)")
                    } footer: {
                        Text("OpenAI-kompatible Sprachausgabe, spricht viele Sprachen. Standard: OpenAI-Endpunkt mit gpt-4o-mini-tts. Ohne Key oder bei Fehlern spricht die beste Systemstimme weiter.")
                    }

                    Section {
                        TextField("Name im WLAN", text: $settings.hostDisplayName)
                            .textInputAutocapitalization(.words)
                    } header: {
                        Text("Gerätename")
                    } footer: {
                        Text("So erscheint dieses Gerät bei den Spielern in der Liste. Gilt ab dem nächsten Serverstart.")
                    }

                    Section {
                        SecureField("DeepSeek API-Key (optional)", text: $settings.botAPIKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Modell", text: $settings.botModel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        LabeledContent("Bots nutzen", value: settings.botAnswerSourceText)
                    } header: {
                        Text("KI für Bot-Antworten")
                    } footer: {
                        Text("Mit Key: DeepSeek. Ohne Key: Apple Intelligence (iOS 26+), sonst eingebaute Zufallsantworten. Die App fragt das Modell direkt beim Senden der Frage ab.")
                    }

                    Section {
                        TextField("Hotspot-Name", text: $settings.hotspotSSID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Hotspot-Passwort", text: $settings.hotspotPassword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } header: {
                        Text("Hotspot für Gäste")
                    } footer: {
                        Text("Nur auf diesem Gerät gespeichert. Der QR-Code im Spiel zeigt damit ein WLAN-Code, dem Gäste mit der Kamera direkt beitreten können.")
                    }
                }

                Section {
                    Toggle("Display wachhalten", isOn: $settings.keepAwake)
                } footer: {
                    Text("Verhindert das Sperren des Geräts, solange die App im Vordergrund ist.")
                }

            }
            .task {
                if isHost, settings.ttsEngine == "gemini", !settings.geminiKey.isEmpty,
                   geminiCheckMessage == nil {
                    await checkGeminiKey()
                }
            }
            .onChange(of: settings.geminiKey) { _, _ in
                geminiCheckMessage = nil
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig", action: apply)
                }
            }
            .confirmationDialog("Rolle wechseln?", isPresented: $confirmRoleChange, titleVisibility: .visible) {
                Button("Rolle wechseln", role: .destructive) {
                    settings.role = nil
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Die Verbindung zum Spiel wird getrennt. Danach wählst du die Rolle neu.")
            }
            .onAppear { draft = settings.serverURLString }
            .onChange(of: settings.role) { _, _ in draft = settings.serverURLString }
        }
    }

    private func checkGeminiKey() async {
        geminiChecking = true
        defer { geminiChecking = false }
        switch await GeminiSpeech.shared.checkKey() {
        case .valid(let message):
            geminiCheckOK = true
            geminiCheckMessage = message
        case .invalid(let message):
            geminiCheckOK = false
            geminiCheckMessage = message
        }
    }

    private var footerForEngine: String {
        switch settings.ttsEngine {
        case "deepseek":
            return "DeepSeek spricht nur Mandarin, Kantonesisch, Englisch, Japanisch, Koreanisch und Malaiisch – die Vorlese-Tasten passen sich an."
        case "gemini":
            return "Google Gemini spricht Deutsch und liest zügig. Key von aistudio.google.com; bei Fehlern spricht die Systemstimme weiter."
        case "cloud":
            return "OpenAI-kompatible Cloud-Stimme: spricht viele Sprachen über eine Stimme. Ohne Key oder bei Fehlern greift die Systemstimme."
        default:
            return "Apple nutzt die installierten Systemstimmen. Premium-Stimmen unter iOS-Einstellungen → Bedienungshilfen → Gesprochene Inhalte → Stimmen laden."
        }
    }

    private var isHost: Bool { settings.role == .admin }

    private func apply() {
        // Leer bedeutet: automatische Host-Suche.
        settings.serverURLString = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss()
    }
}

#Preview {
    SettingsView(settings: AppSettings()) {}
}

// MARK: - Stimmenauswahl

struct VoiceRow: View {
    let language: SpeechService.Language

    @State private var selection: String = ""
    @State private var options: [SpeechService.VoiceOption] = []

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Automatisch (beste verfügbare)") { apply("") }
                ForEach(options) { option in
                    Button("\(option.name) – \(option.qualityLabel)") { apply(option.id) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(language.title)
                    Spacer()
                    Text(currentLabel)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Button {
                SpeechService.shared.previewVoice(identifier: selection.isEmpty ? nil : selection,
                                                  language: language)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Stimme testen")
        }
        .onAppear {
            selection = UserDefaults.standard.string(forKey: "voice.\(language.id)") ?? ""
            reload()
        }
    }

    private var currentLabel: String {
        if let option = options.first(where: { $0.id == selection }) {
            return "\(option.name) · \(option.qualityLabel)"
        }
        if let best = options.first {
            return "\(best.name) · \(best.qualityLabel)"
        }
        return "Standard"
    }

    private func reload() {
        options = SpeechService.shared.voiceOptions(for: language)
    }

    private func apply(_ identifier: String) {
        selection = identifier
        if identifier.isEmpty {
            UserDefaults.standard.removeObject(forKey: "voice.\(language.id)")
        } else {
            UserDefaults.standard.set(identifier, forKey: "voice.\(language.id)")
        }
    }
}


private func serverAddress(_ host: HostController) -> String {
    guard let port = host.port else { return "—" }
    return "http://\(host.lanAddress ?? "127.0.0.1"):\(port)"
}
