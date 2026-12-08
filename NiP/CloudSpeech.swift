//
//  CloudSpeech.swift
//  NiP
//
//  Optionale Cloud-TTS über eine OpenAI-kompatible Schnittstelle
//  (`POST /v1/audio/speech`). Diese Modelle sprechen viele Sprachen,
//  darunter Deutsch, Griechisch, Ungarisch und Litauisch.
//

import AVFoundation

final class CloudSpeech {
    static let shared = CloudSpeech()

    private let playerQueue = DispatchQueue(label: "nip.cloudspeech")
    private var player: AVAudioPlayer?
    private var cache: [String: Data] = [:]

    private init() {}

    var isConfigured: Bool {
        let key = UserDefaults.standard.string(forKey: "cloudTTSKey") ?? ""
        let enabled = UserDefaults.standard.bool(forKey: "cloudTTSEnabled")
        return enabled && !key.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Holt die Audiodatei (MP3) ohne sie abzuspielen.
    func fetchAudio(_ text: String, speed: Double = 1.0) async -> Data? {
        let key = UserDefaults.standard.string(forKey: "cloudTTSKey") ?? ""
        guard !key.isEmpty else { return nil }
        let endpoint = UserDefaults.standard.string(forKey: "cloudTTSURL") ?? "https://api.openai.com/v1/audio/speech"
        let model = UserDefaults.standard.string(forKey: "cloudTTSModel") ?? "gpt-4o-mini-tts"
        let voice = UserDefaults.standard.string(forKey: "cloudTTSVoice") ?? "alloy"

        guard let url = URL(string: endpoint) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": model,
            "voice": voice,
            "input": text,
            "response_format": "mp3",
            "speed": speed
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              !data.isEmpty else { return nil }
        return data
    }

    /// Liefert `true`, wenn die Cloud-Ausgabe übernommen wurde.
    func speak(_ text: String, completion: @escaping (Bool) -> Void) {
        guard isConfigured, !text.isEmpty else {
            completion(false)
            return
        }

        let key = UserDefaults.standard.string(forKey: "cloudTTSKey") ?? ""
        let endpoint = UserDefaults.standard.string(forKey: "cloudTTSURL") ?? "https://api.openai.com/v1/audio/speech"
        let model = UserDefaults.standard.string(forKey: "cloudTTSModel") ?? "gpt-4o-mini-tts"
        let voice = UserDefaults.standard.string(forKey: "cloudTTSVoice") ?? "alloy"

        let cacheKey = "\(model)|\(voice)|\(text)"
        if let cached = cache[cacheKey] {
            play(cached, completion: completion)
            return
        }

        guard let url = URL(string: endpoint) else {
            completion(false)
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "model": model,
            "voice": voice,
            "input": text,
            "response_format": "mp3"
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
                // Stille akzeptieren – die Systemstimme springt ein.
                completion(false)
            }
        }
    }
}
