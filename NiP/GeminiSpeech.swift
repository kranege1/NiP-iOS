//
//  GeminiSpeech.swift
//  NiP
//
//  Sprachausgabe über Google Gemini TTS (gemini-2.5-flash-preview-tts).
//  Antwort ist PCM (24 kHz, 16 Bit, mono) – wird als WAV verpackt.
//

import AVFoundation

final class GeminiSpeech {
    static let shared = GeminiSpeech()

    private let playerQueue = DispatchQueue(label: "nip.geminispeech")
    private var player: AVAudioPlayer?
    private var cache: [String: Data] = [:]

    private init() {}

    static let voices = [
        "Kore", "Puck", "Charon", "Fenrir", "Aoede",
        "Leda", "Orus", "Zephyr", "Enceladus", "Sulafat"
    ]

    /// Letzter Fehler (für Diagnose/Anzeige).
    private(set) var lastError: String?

    private var apiKey: String {
        UserDefaults.standard.string(forKey: "geminiAPIKey") ?? ""
    }

    var isConfigured: Bool {
        !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var model: String {
        UserDefaults.standard.string(forKey: "geminiModel") ?? "gemini-2.5-flash-preview-tts"
    }

    private var voiceName: String {
        UserDefaults.standard.string(forKey: "geminiVoice") ?? "Kore"
    }

    /// Holt die Audiodatei als WAV – per Streaming (SSE), damit die Verbindung
    /// nicht in einen Timeout läuft und der erste Ton schnell kommt.
    func fetchAudio(_ text: String, style: String = "Sprich zügig und deutlich.") async -> Data? {
        guard isConfigured, !text.isEmpty else { return nil }

        let cacheKey = "\(model)|\(voiceName)|\(style)|\(text)"
        if let cached = cache[cacheKey] { return cached }

        if let pcm = await streamPCM(text: text, style: style), !pcm.isEmpty {
            let wav = Self.wavFromPCM(pcm, sampleRate: 24000) ?? pcm
            cache[cacheKey] = wav
            lastError = nil
            return wav
        }

        // Zweiter Versuch ohne Streaming.
        if let pcm = await simplePCM(text: text, style: style), !pcm.isEmpty {
            let wav = Self.wavFromPCM(pcm, sampleRate: 24000) ?? pcm
            cache[cacheKey] = wav
            lastError = nil
            return wav
        }
        return nil
    }

    private func buildRequest(streaming: Bool, text: String, style: String) -> URLRequest? {
        let verb = streaming ? "streamGenerateContent?alt=sse&key=" : "generateContent?key="
        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(model):\(verb)\(apiKey)"
        guard let url = URL(string: endpoint) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": style + "\n\n" + text]]]
            ],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": [
                    "voiceConfig": [
                        "prebuiltVoiceConfig": ["voiceName": voiceName]
                    ]
                ]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Liest PCM-Daten aus einem SSE-Event.
    private func pcm(from eventJSON: String) -> Data? {
        guard let data = eventJSON.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let inline = parts.first?["inlineData"] as? [String: Any],
              let base64 = inline["data"] as? String else { return nil }
        return Data(base64Encoded: base64)
    }

    private func streamPCM(text: String, style: String) async -> Data? {
        guard let request = buildRequest(streaming: true, text: text, style: style) else { return nil }
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard (200...299).contains(status) else {
                var body = ""
                for try await line in bytes.lines {
                    body += line
                    if body.count > 300 { break }
                }
                lastError = "HTTP \(status): \(body)"
                return nil
            }

            var audio = Data()
            for try await line in bytes.lines {
                guard line.hasPrefix("data:") else { continue }
                let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if json.isEmpty || json == "[DONE]" { continue }
                if let chunk = pcm(from: json) { audio.append(chunk) }
            }
            return audio.isEmpty ? nil : audio
        } catch {
            lastError = error.localizedDescription
            print("NiP Gemini Stream-Fehler:", error.localizedDescription)
            return nil
        }
    }

    private func simplePCM(text: String, style: String) async -> Data? {
        guard let request = buildRequest(streaming: false, text: text, style: style) else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard (200...299).contains(status) else {
                let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
                lastError = "HTTP \(status): \(snippet)"
                return nil
            }
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let candidates = root["candidates"] as? [[String: Any]],
                  let content = candidates.first?["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]],
                  let inline = parts.first?["inlineData"] as? [String: Any],
                  let base64 = inline["data"] as? String,
                  let pcm = Data(base64Encoded: base64) else {
                lastError = "Antwort ohne Audiodaten"
                return nil
            }
            return pcm
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    enum KeyCheck {
        case valid(String)
        case invalid(String)
    }

    /// Prüft den API-Key und ob ein TTS-Modell verfügbar ist.
    func checkKey() async -> KeyCheck {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return .invalid("Kein Key eingetragen") }

        var request = URLRequest(url: URL(string:
            "https://generativelanguage.googleapis.com/v1beta/models?key=\(key)&pageSize=200")!)
        request.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard (200...299).contains(status) else {
                let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
                return .invalid("HTTP \(status): \(snippet)")
            }
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let models = root["models"] as? [[String: Any]] else {
                return .invalid("Antwort ohne Modellliste")
            }
            let names = models.compactMap { ($0["name"] as? String) }
            guard let tts = names.first(where: { $0.lowercased().contains("tts") }) else {
                return .invalid("Key gültig, aber KEIN TTS-Modell freigeschaltet (\(names.count) Modelle)")
            }
            let short = tts.replacingOccurrences(of: "models/", with: "")
            if short != model {
                UserDefaults.standard.set(short, forKey: "geminiModel")
            }
            return .valid("Key gültig – TTS-Modell: \(short)")
        } catch {
            return .invalid(error.localizedDescription)
        }
    }

    /// Spricht einen Testsatz und meldet Ergebnis oder Fehlergrund.
    func testVoice(completion: @escaping (Bool, String?) -> Void) {
        Task {
            let started = Date()
            guard let data = await fetchAudio("Hallo, das ist die Gemini-Stimme.") else {
                let seconds = Int(Date().timeIntervalSince(started))
                completion(false, (lastError ?? "Unbekannter Fehler") + " (\(seconds) s)")
                return
            }
            let seconds = Date().timeIntervalSince(started)
            self.playerQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
                    try session.setActive(true, options: [])
                    self.player?.stop()
                    let player = try AVAudioPlayer(data: data)
                    player.prepareToPlay()
                    player.play()
                    self.player = player
                    completion(true, "Antwort in \(Int(seconds)) s")
                } catch {
                    completion(false, error.localizedDescription)
                }
            }
        }
    }

    /// Direkte Wiedergabe (Hörtest auf dem Host).
    func speak(_ text: String, completion: @escaping (Bool) -> Void) {
        Task {
            guard let data = await fetchAudio(text) else {
                completion(false)
                return
            }
            self.playerQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
                    try session.setActive(true, options: [])
                    self.player?.stop()
                    let player = try AVAudioPlayer(data: data)
                    player.prepareToPlay()
                    player.play()
                    self.player = player
                    completion(true)
                } catch {
                    completion(false)
                }
            }
        }
    }

    static func wavFromPCM(_ pcm: Data, sampleRate: Int) -> Data? {
        guard !pcm.isEmpty else { return nil }
        var data = Data()

        func append(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func append16(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + pcm.count))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(16)
        append16(1)                                  // PCM
        append16(1)                                  // Mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))               // Byte/s
        append16(2)                                  // Block align
        append16(16)                                 // Bits
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(pcm.count))
        data.append(pcm)
        return data
    }
}
