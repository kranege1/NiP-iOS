//
//  AppSettings.swift
//  NiP
//

import Foundation
import Combine
import UIKit

/// Geräte-Einstellungen, persistiert in UserDefaults.
final class AppSettings: ObservableObject {
    /// Leer = Host automatisch im WLAN suchen.
    static let defaultServer = ""
    private static let serverKey = "serverURL"
    private static let keepAwakeKey = "keepAwake"
    private static let roleKey = "deviceRole"
    private static let hostNameKey = "hostPlayerName"
    private static let hotspotSSIDKey = "hotspotSSID"
    private static let hotspotPasswordKey = "hotspotPassword"
    private static let autoAreasKey = "autoAreas"
    private static let autoRoundsKey = "autoRounds"
    private static let autoFreePlayKey = "autoFreePlay"
    private static let hostDisplayNameKey = "hostDisplayName"
    private static let askRoleKey = "askRoleOnLaunch"
    private static let botAPIKeyKey = "botAPIKey"
    private static let botModelKey = "botModel"
    private static let cloudTTSEnabledKey = "cloudTTSEnabled"
    private static let cloudTTSKeyKey = "cloudTTSKey"
    private static let cloudTTSURLKey = "cloudTTSURL"
    private static let cloudTTSModelKey = "cloudTTSModel"
    private static let cloudTTSVoiceKey = "cloudTTSVoice"
    private static let ttsEngineKey = "ttsEngine"
    private static let deepseekTTSKeyKey = "deepseekTTSKey"
    private static let deepseekTTSVoiceKey = "deepseekTTSVoice"
    private static let screenSpeaksLocallyKey = "screenSpeaksLocally"
    private static let geminiKeyKey = "geminiAPIKey"
    private static let geminiModelKey = "geminiModel"
    private static let geminiVoiceKey = "geminiVoice"

    /// Basis-URL des NiP-Servers, z. B. https://nip-gt90.onrender.com
    @Published var serverURLString: String {
        didSet { UserDefaults.standard.set(serverURLString, forKey: Self.serverKey) }
    }

    /// Display wachhalten, damit weder Spieler noch Screen einschlafen.
    @Published var keepAwake: Bool {
        didSet { UserDefaults.standard.set(keepAwake, forKey: Self.keepAwakeKey) }
    }

    /// Name, mit dem die Spielleitung mitspielt.
    @Published var hostPlayerName: String {
        didSet { UserDefaults.standard.set(hostPlayerName, forKey: Self.hostNameKey) }
    }

    /// Name des Hotspots (erscheint auf dem Host-Gerät).
    @Published var hotspotSSID: String {
        didSet { UserDefaults.standard.set(hotspotSSID, forKey: Self.hotspotSSIDKey) }
    }

    /// Passwort des Hotspots – bleibt lokal auf dem Host-Gerät.
    @Published var hotspotPassword: String {
        didSet { UserDefaults.standard.set(hotspotPassword, forKey: Self.hotspotPasswordKey) }
    }

    /// Gewählte Spielarten für die Automatik (leer = alle).
    @Published var autoAreas: [String] {
        didSet { UserDefaults.standard.set(autoAreas, forKey: Self.autoAreasKey) }
    }

    /// Anzahl Runden im Automatik-Modus (0 = freies Spiel).
    @Published var autoRounds: Int {
        didSet { UserDefaults.standard.set(autoRounds, forKey: Self.autoRoundsKey) }
    }

    /// Freies Spiel ohne feste Rundenzahl.
    @Published var autoFreePlay: Bool {
        didSet { UserDefaults.standard.set(autoFreePlay, forKey: Self.autoFreePlayKey) }
    }

    /// Name, unter dem dieses Gerät im WLAN auftaucht.
    @Published var hostDisplayName: String {
        didSet { UserDefaults.standard.set(hostDisplayName, forKey: Self.hostDisplayNameKey) }
    }

    /// Ausgabe-Engine: system, deepseek oder cloud.
    @Published var ttsEngine: String {
        didSet { UserDefaults.standard.set(ttsEngine, forKey: Self.ttsEngineKey) }
    }

    /// Screen liest Text selbst am Gerät (sofort, ohne Host-Audio).
    @Published var screenSpeaksLocally: Bool {
        didSet { UserDefaults.standard.set(screenSpeaksLocally, forKey: Self.screenSpeaksLocallyKey) }
    }

    /// Gemini-API-Key (Google AI Studio).
    @Published var geminiKey: String {
        didSet { UserDefaults.standard.set(geminiKey, forKey: Self.geminiKeyKey) }
    }

    @Published var geminiModel: String {
        didSet { UserDefaults.standard.set(geminiModel, forKey: Self.geminiModelKey) }
    }

    @Published var geminiVoice: String {
        didSet { UserDefaults.standard.set(geminiVoice, forKey: Self.geminiVoiceKey) }
    }

    /// DeepSeek-Key nur für die Sprachausgabe (leer = Bot-Key nutzen).
    @Published var deepseekTTSKey: String {
        didSet { UserDefaults.standard.set(deepseekTTSKey, forKey: Self.deepseekTTSKeyKey) }
    }

    /// DeepSeek-Stimme: stella oder tide.
    @Published var deepseekTTSVoice: String {
        didSet { UserDefaults.standard.set(deepseekTTSVoice, forKey: Self.deepseekTTSVoiceKey) }
    }

    /// Cloud-Sprachausgabe (OpenAI-kompatibel) aktiv.
    @Published var cloudTTSEnabled: Bool {
        didSet { UserDefaults.standard.set(cloudTTSEnabled, forKey: Self.cloudTTSEnabledKey) }
    }

    @Published var cloudTTSKey: String {
        didSet { UserDefaults.standard.set(cloudTTSKey, forKey: Self.cloudTTSKeyKey) }
    }

    @Published var cloudTTSURL: String {
        didSet { UserDefaults.standard.set(cloudTTSURL, forKey: Self.cloudTTSURLKey) }
    }

    @Published var cloudTTSModel: String {
        didSet { UserDefaults.standard.set(cloudTTSModel, forKey: Self.cloudTTSModelKey) }
    }

    @Published var cloudTTSVoice: String {
        didSet { UserDefaults.standard.set(cloudTTSVoice, forKey: Self.cloudTTSVoiceKey) }
    }

    /// DeepSeek-API-Key für Bot-Antworten (leer = Apple/Offline).
    @Published var botAPIKey: String {
        didSet { UserDefaults.standard.set(botAPIKey, forKey: Self.botAPIKeyKey) }
    }

    /// Modellname für die Bot-Antworten.
    @Published var botModel: String {
        didSet { UserDefaults.standard.set(botModel, forKey: Self.botModelKey) }
    }

    /// Beim Start immer die Rollenauswahl zeigen.
    @Published var askRoleOnLaunch: Bool {
        didSet { UserDefaults.standard.set(askRoleOnLaunch, forKey: Self.askRoleKey) }
    }

    /// Rolle dieses Geräts. `nil` = noch nicht gewählt (Erststart).
    @Published var role: AppRole? {
        didSet { UserDefaults.standard.set(role?.rawValue, forKey: Self.roleKey) }
    }

    init() {
        // Altlast: Frühere Builds haben die Render-Adresse als Standard
        // gespeichert. Sie wird jetzt nicht mehr gebraucht und entfernt.
        var stored = UserDefaults.standard.string(forKey: Self.serverKey)
        if stored == "https://nip-gt90.onrender.com" {
            UserDefaults.standard.removeObject(forKey: Self.serverKey)
            stored = nil
        }
        serverURLString = stored ?? ""
        keepAwake = UserDefaults.standard.object(forKey: Self.keepAwakeKey) as? Bool ?? true
        let storedHostName = UserDefaults.standard.string(forKey: Self.hostNameKey)
        if storedHostName == "Spielleitung" {
            // Alter Standardname – zu lang für das 10-Zeichen-Limit.
            hostPlayerName = "Leitung"
        } else if let storedHostName {
            hostPlayerName = String(storedHostName.prefix(10))
        } else {
            hostPlayerName = "Leitung"
        }
        hotspotSSID = UserDefaults.standard.string(forKey: Self.hotspotSSIDKey) ?? ""
        hotspotPassword = UserDefaults.standard.string(forKey: Self.hotspotPasswordKey) ?? ""
        autoAreas = UserDefaults.standard.stringArray(forKey: Self.autoAreasKey) ?? []
        autoRounds = UserDefaults.standard.object(forKey: Self.autoRoundsKey) as? Int ?? 5
        autoFreePlay = UserDefaults.standard.bool(forKey: Self.autoFreePlayKey)
        askRoleOnLaunch = UserDefaults.standard.object(forKey: Self.askRoleKey) as? Bool ?? true
        ttsEngine = UserDefaults.standard.string(forKey: Self.ttsEngineKey) ?? "system"
        deepseekTTSKey = UserDefaults.standard.string(forKey: Self.deepseekTTSKeyKey) ?? ""
        deepseekTTSVoice = UserDefaults.standard.string(forKey: Self.deepseekTTSVoiceKey) ?? "stella"
        screenSpeaksLocally = UserDefaults.standard.object(forKey: Self.screenSpeaksLocallyKey) as? Bool ?? true
        geminiKey = UserDefaults.standard.string(forKey: Self.geminiKeyKey) ?? ""
        geminiModel = UserDefaults.standard.string(forKey: Self.geminiModelKey) ?? "gemini-2.5-flash-preview-tts"
        geminiVoice = UserDefaults.standard.string(forKey: Self.geminiVoiceKey) ?? "Kore"
        cloudTTSEnabled = UserDefaults.standard.bool(forKey: Self.cloudTTSEnabledKey)
        cloudTTSKey = UserDefaults.standard.string(forKey: Self.cloudTTSKeyKey) ?? ""
        cloudTTSURL = UserDefaults.standard.string(forKey: Self.cloudTTSURLKey)
            ?? "https://api.openai.com/v1/audio/speech"
        cloudTTSModel = UserDefaults.standard.string(forKey: Self.cloudTTSModelKey) ?? "gpt-4o-mini-tts"
        cloudTTSVoice = UserDefaults.standard.string(forKey: Self.cloudTTSVoiceKey) ?? "alloy"
        botAPIKey = UserDefaults.standard.string(forKey: Self.botAPIKeyKey) ?? ""
        botModel = UserDefaults.standard.string(forKey: Self.botModelKey) ?? "deepseek-chat"
        hostDisplayName = UserDefaults.standard.string(forKey: Self.hostDisplayNameKey)
            ?? UIDevice.current.model

        // Debug/UI-Test: -role admin überschreibt die gespeicherte Rolle.
        if let override = UserDefaults.standard.string(forKey: "role"),
           let parsed = AppRole(rawValue: override) {
            role = parsed
        } else if let raw = UserDefaults.standard.string(forKey: Self.roleKey) {
            role = AppRole(rawValue: raw)
        } else {
            role = nil
        }
    }

    /// Manuell eingetragene Host-Adresse. `nil` = automatische Suche.
    /// Name des Host-Spielers in der Lobby – immer mit "*" markiert.
    var hostPlayerDisplayName: String {
        var name = hostPlayerName.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix("*") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = "Spielleitung" }
        return "*" + String(name.prefix(10))
    }

    /// Welche Quelle die Bots gerade nutzen würden.
    var botAnswerSourceText: String {
        if !botAPIKey.trimmingCharacters(in: .whitespaces).isEmpty {
            return "DeepSeek (\(botModel))"
        }
        return "Apple Intelligence, sonst Zufall"
    }

    var manualURL: URL? {
        var raw = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if !raw.lowercased().hasPrefix("http://") && !raw.lowercased().hasPrefix("https://") {
            raw = "http://" + raw
        }
        while raw.hasSuffix("/") { raw.removeLast() }
        return URL(string: raw)
    }

    var host: String { manualURL?.host ?? "—" }

    func clearServer() {
        serverURLString = ""
    }

    func changeRole(to newRole: AppRole) {
        role = newRole
    }
}
