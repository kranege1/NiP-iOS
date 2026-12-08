//
//  DeepSeekSpeech.swift
//  NiP
//
//  Sprachausgabe über die DeepSeek-TTS (`POST /v1/tools/tts`).
//  DeepSeek erkennt die Sprache am Text – deshalb bekommt der Begriff
//  einen kurzen Anlauf in der Zielsprache.
//

import AVFoundation

final class DeepSeekSpeech {
    static let shared = DeepSeekSpeech()

    private let playerQueue = DispatchQueue(label: "nip.deepseekspeech")
    private var player: AVAudioPlayer?
    private var cache: [String: Data] = [:]

    private init() {}

    private var apiKey: String {
        let dedicated = UserDefaults.standard.string(forKey: "deepseekTTSKey") ?? ""
        if !dedicated.trimmingCharacters(in: .whitespaces).isEmpty { return dedicated }
        // Fallback: der bereits hinterlegte DeepSeek-Key der Bot-Antworten.
        return UserDefaults.standard.string(forKey: "botAPIKey") ?? ""
    }

    var isConfigured: Bool {
        !apiKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Holt die Audiodatei (WAV) ohne sie abzuspielen.
    func fetchAudio(_ text: String, language: SpeechService.Language) async -> Data? {
        guard isConfigured, !text.isEmpty else { return nil }
        let voice = UserDefaults.standard.string(forKey: "deepseekTTSVoice") ?? "stella"
        var request = URLRequest(url: URL(string: "https://api.deepseek.com/v1/tools/tts")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + apiKey, forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "text": prefixed(text, language: language),
            "voice_id": voice,
            "format": "wav"
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              !data.isEmpty else { return nil }
        return data
    }

    /// Liefert `true`, wenn DeepSeek die Ausgabe übernommen hat.
    func speak(_ text: String, language: SpeechService.Language,
               completion: @escaping (Bool) -> Void) {
        guard isConfigured, !text.isEmpty else {
            completion(false)
            return
        }

        let voice = UserDefaults.standard.string(forKey: "deepseekTTSVoice") ?? "stella"
        let spoken = prefixed(text, language: language)
        let cacheKey = "\(voice)|\(spoken)"

        if let cached = cache[cacheKey] {
            play(cached, completion: completion)
            return
        }

        var request = URLRequest(url: URL(string: "https://api.deepseek.com/v1/tools/tts")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "text": spoken,
            "voice_id": voice,
            "format": "wav"
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data, !data.isEmpty else {
                completion(false)
                return
            }
            self.cache[cacheKey] = data
            self.play(data, completion: completion)
        }.resume()
    }

    func stop() {
        playerQueue.sync {
            player?.stop()
            player = nil
        }
    }

    /// Kleiner Anlauf in der Zielsprache, damit DeepSeek sie erkennt.
    private func prefixed(_ text: String, language: SpeechService.Language) -> String {
        switch language.deepSeekCode {
        case "zh": return "词语：\(text)"
        case "yue": return "詞語：\(text)"
        case "ja": return "用語：\(text)"
        case "ko": return "용어: \(text)"
        case "ms": return "Istilah: \(text)"
        default: return text
        }
    }

    private func play(_ data: Data, completion: @escaping (Bool) -> Void) {
        playerQueue.async {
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
