//
//  SpeechService.swift
//  NiP
//
//  Native Sprachausgabe für die Fragen-Vorlese-Tasten.
//

import AVFoundation

final class SpeechService {
    static let shared = SpeechService()

    private let synthesizer = AVSpeechSynthesizer()

    private init() {}

    struct VoiceOption: Identifiable {
        let id: String
        let name: String
        let quality: AVSpeechSynthesisVoiceQuality

        var qualityLabel: String {
            switch quality {
            case .premium: return "Premium"
            case .enhanced: return "Verbessert"
            default: return "Standard"
            }
        }
    }

    /// `speechVoices()` ist teuer (hunderte ms). Einmal laden und cachen.
    static let cachedVoices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices()

    enum Engine: String, CaseIterable, Identifiable {
        case system
        case deepseek
        case gemini
        case cloud

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: return "Apple (Systemstimmen)"
            case .deepseek: return "DeepSeek"
            case .gemini: return "Google Gemini"
            case .cloud: return "Cloud (OpenAI-kompatibel)"
            }
        }
    }

    static var engine: Engine {
        Engine(rawValue: UserDefaults.standard.string(forKey: "ttsEngine") ?? "system") ?? .system
    }

    struct Language: Identifiable {
        let id: String
        let title: String
        let code: String
        /// Sprachkennung für DeepSeek-TTS (Sprache wird dort aus dem Text erkannt).
        var deepSeekCode: String?

        init(id: String, title: String, code: String, deepSeekCode: String? = nil) {
            self.id = id
            self.title = title
            self.code = code
            self.deepSeekCode = deepSeekCode
        }

        var short: String {
            String(code.prefix(2)).uppercased()
        }

        var isAvailable: Bool {
            SpeechService.cachedVoices.contains { $0.language.lowercased().hasPrefix(String(code.prefix(2)).lowercased()) }
        }
    }

    private static let systemLanguages: [Language] = [
        Language(id: "de", title: "Deutsch", code: "de-DE"),
        Language(id: "en", title: "Englisch", code: "en-US"),
        Language(id: "lt", title: "Litauisch", code: "lt-LT"),
        Language(id: "el", title: "Griechisch", code: "el-GR"),
        Language(id: "hu", title: "Ungarisch", code: "hu-HU"),
        Language(id: "ja", title: "Japanisch", code: "ja-JP")
    ]

    /// DeepSeek-TTS kennt nur diese Sprachen.
    private static let deepSeekLanguages: [Language] = [
        Language(id: "zh", title: "Mandarin", code: "zh-CN", deepSeekCode: "zh"),
        Language(id: "yue", title: "Kantonesisch", code: "yue-CN", deepSeekCode: "yue"),
        Language(id: "en", title: "Englisch", code: "en-US", deepSeekCode: "en"),
        Language(id: "ja", title: "Japanisch", code: "ja-JP", deepSeekCode: "ja"),
        Language(id: "ko", title: "Koreanisch", code: "ko-KR", deepSeekCode: "ko"),
        Language(id: "ms", title: "Malaiisch", code: "ms-MY", deepSeekCode: "ms")
    ]

    /// Sprachen passend zur gewählten Ausgabe-Engine.
    static var languages: [Language] {
        engine == .deepseek ? deepSeekLanguages : systemLanguages
    }

    /// Alle Stimmen einer Sprache, beste Qualität zuerst.
    nonisolated func voiceOptions(for language: Language) -> [VoiceOption] {
        let code = String(language.code.prefix(2)).lowercased()
        return SpeechService.cachedVoices
            .filter { $0.language.lowercased().hasPrefix(code) }
            .map { VoiceOption(id: $0.identifier, name: $0.name, quality: $0.quality) }
            .sorted { SpeechService.rank($0.quality) > SpeechService.rank($1.quality) }
    }

    nonisolated private static func rank(_ quality: AVSpeechSynthesisVoiceQuality) -> Int {
        switch quality {
        case .premium: return 3
        case .enhanced: return 2
        default: return 1
        }
    }

    /// Gewählte Stimme (Einstellungen) oder die beste verfügbare.
    nonisolated func voice(for language: Language) -> AVSpeechSynthesisVoice? {
        if let saved = UserDefaults.standard.string(forKey: "voice.\(language.id)"),
           !saved.isEmpty,
           let voice = AVSpeechSynthesisVoice(identifier: saved) {
            return voice
        }
        let best = voiceOptions(for: language).first
        if let best, let voice = AVSpeechSynthesisVoice(identifier: best.id) {
            return voice
        }
        return AVSpeechSynthesisVoice(language: language.code)
    }

    nonisolated func qualityLabel(for language: Language) -> String {
        guard let voice = voice(for: language) else { return "Standard" }
        switch voice.quality {
        case .premium: return "Premium"
        case .enhanced: return "Verbessert"
        default: return "Standard"
        }
    }

    /// Erzeugt eine WAV-Datei aus der Systemstimme (kein Ton über den Lautsprecher).
    nonisolated func capturedAudio(_ text: String, language: Language, rate: Float = AVSpeechUtteranceDefaultSpeechRate) async -> Data? {
        guard !text.isEmpty else { return nil }
        let voiceID = voice(for: language)?.identifier

        return await withCheckedContinuation { continuation in
            let lock = NSLock()
            var samples: [Int16] = []
            var sampleRate: Double = 22050
            var finished = false
            // Speicher begrenzen: höchstens ~90 Sekunden Audio.
            let maxSamples = 90 * 24000

            func finish(_ data: Data?) {
                lock.lock()
                if finished { lock.unlock(); return }
                finished = true
                lock.unlock()
                continuation.resume(returning: data)
            }

            func currentData() -> Data? {
                lock.lock()
                let copy = samples
                let rate = sampleRate
                lock.unlock()
                return copy.isEmpty ? nil : Self.wavData(samples: copy, sampleRate: rate)
            }

            // Notbremse: niemals ewig warten.
            DispatchQueue.global().asyncAfter(deadline: .now() + 25) {
                finish(currentData())
            }

            let synthesizer = AVSpeechSynthesizer()
            synthesizer.write(utteranceForCapture(text, voiceID: voiceID, rate: rate)) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }

                if pcm.frameLength == 0 {
                    synthesizer.stopSpeaking(at: .immediate)
                    finish(currentData())
                    return
                }

                lock.lock()
                sampleRate = pcm.format.sampleRate
                if let channel = pcm.floatChannelData?[0] {
                    let frames = Int(pcm.frameLength)
                    for index in 0..<frames where samples.count < maxSamples {
                        let clamped = max(-1.0, min(1.0, channel[index]))
                        samples.append(Int16(clamped * 32767.0))
                    }
                }
                let reachedLimit = samples.count >= maxSamples
                lock.unlock()

                if reachedLimit {
                    synthesizer.stopSpeaking(at: .immediate)
                    finish(currentData())
                }
            }
        }
    }

    nonisolated private func utteranceForCapture(_ text: String, voiceID: String?, rate: Float) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        if let voiceID, let voice = AVSpeechSynthesisVoice(identifier: voiceID) {
            utterance.voice = voice
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: "de-DE")
        }
        utterance.rate = rate
        return utterance
    }

    nonisolated static func wavData(samples: [Int16], sampleRate: Double) -> Data? {
        guard !samples.isEmpty else { return nil }
        let dataBytes = samples.count * 2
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
        append(UInt32(36 + dataBytes))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(16)
        append16(1)                      // PCM
        append16(1)                      // Mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))   // Byte pro Sekunde
        append16(2)                      // Block-Align
        append16(16)                     // Bits
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(dataBytes))

        var pcm = Data(capacity: dataBytes)
        for sample in samples {
            var little = sample.littleEndian
            withUnsafeBytes(of: &little) { pcm.append(contentsOf: $0) }
        }
        data.append(pcm)
        return data
    }


    func speak(_ text: String, language: Language) {
        switch SpeechService.engine {
        case .deepseek:
            DeepSeekSpeech.shared.speak(text, language: language) { [weak self] handled in
                guard let self, !handled else { return }
                self.speakSystem(text, language: language)
            }
        case .gemini:
            GeminiSpeech.shared.speak(text) { [weak self] handled in
                guard let self, !handled else { return }
                self.speakSystem(text, language: language)
            }
        case .cloud:
            if CloudSpeech.shared.isConfigured {
                CloudSpeech.shared.speak(text) { [weak self] handled in
                    guard let self, !handled else { return }
                    self.speakSystem(text, language: language)
                }
            } else {
                speakSystem(text, language: language)
            }
        case .system:
            speakSystem(text, language: language)
        }
    }

    /// Liefert die Audiodatei der gewählten Engine (für den Screen-Stream).
    /// Text in gut sprechbare Stücke teilen (Satzgrenzen, max. ~170 Zeichen).
    nonisolated static func chunks(of text: String, limit: Int = 170) -> [String] {
        var result: [String] = []
        var current = ""
        let sentences = text.split(separator: ".", omittingEmptySubsequences: true)
        for sentence in sentences {
            let piece = String(sentence).trimmingCharacters(in: .whitespacesAndNewlines) + "."
            if piece.count > limit {
                var rest = piece
                while rest.count > limit {
                    let cut = rest.index(rest.startIndex, offsetBy: limit)
                    result.append(String(rest[rest.startIndex..<cut]))
                    rest = String(rest[cut...])
                }
                if !rest.isEmpty {
                    if current.count + rest.count > limit { result.append(current); current = "" }
                    current += rest
                }
                continue
            }
            if current.count + piece.count > limit {
                result.append(current)
                current = piece
            } else {
                current += piece
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// Verbindet mehrere WAV-Dateien (gleiches Format) zu einer.
    nonisolated static func mergeWAVs(_ parts: [Data]) -> Data? {
        guard let first = parts.first, first.count > 44 else { return nil }
        // Abtastrate aus dem ersten Header lesen (Offset 24, little endian).
        let rateBytes = first.subdata(in: 24..<28)
        let rate = rateBytes.withUnsafeBytes { $0.load(as: UInt32.self) }
        var pcm = Data()
        for part in parts where part.count > 44 {
            pcm.append(part.subdata(in: 44..<part.count))
        }
        guard !pcm.isEmpty else { return nil }
        return GeminiSpeech.wavFromPCM(pcm, sampleRate: Int(rate))
    }

    /// Erzeugt alle Stücke im Hintergrund und legt sie in den Cache.
    nonisolated func prefetchReadAloud(for text: String, language: Language) async {
        guard SpeechService.engine == .gemini, GeminiSpeech.shared.isConfigured else { return }
        for chunk in Self.chunks(of: text) {
            _ = await GeminiSpeech.shared.fetchAudio(chunk)
        }
    }

    /// Audio für ein einzelnes Textstück (Streaming-Betrieb).
    nonisolated func audioForChunk(_ text: String, language: Language, allowRemote: Bool = true) async
        -> (data: Data?, mime: String, fallback: Bool, reason: String?) {
        let engine: Engine = allowRemote ? SpeechService.engine : .system
        switch engine {
        case .gemini:
            if let data = await GeminiSpeech.shared.fetchAudio(text) {
                return (data, "audio/wav", false, nil)
            }
            let reason = GeminiSpeech.shared.lastError
            if let data = await capturedAudio(text, language: language, rate: 0.57) {
                return (data, "audio/wav", true, reason)
            }
            return (nil, "audio/wav", true, reason)

        case .deepseek:
            if let data = await DeepSeekSpeech.shared.fetchAudio(text, language: language) {
                return (data, "audio/wav", false, nil)
            }

        case .cloud:
            if let data = await CloudSpeech.shared.fetchAudio(text, speed: 1.2) {
                return (data, "audio/mpeg", false, nil)
            }

        case .system:
            break
        }

        if let data = await capturedAudio(text, language: language, rate: 0.57) {
            return (data, "audio/wav", true, GeminiSpeech.shared.lastError)
        }
        return (nil, "audio/wav", true, GeminiSpeech.shared.lastError)
    }

    /// Audio für das Screen-Vorlesen: lange Texte stückweise erzeugen und mischen.
    nonisolated func readAllAudio(for text: String, language: Language) async
        -> (data: Data?, mime: String, fallback: Bool, reason: String?) {
        guard !text.isEmpty else { return (nil, "audio/wav", false, nil) }

        // Cloud (MP3) in einem Stück – die Dienste vertragen lange Texte.
        if SpeechService.engine == .cloud, CloudSpeech.shared.isConfigured {
            if let data = await CloudSpeech.shared.fetchAudio(text, speed: 1.2) {
                return (data, "audio/mpeg", false, nil)
            }
        }

        let pieces = Self.chunks(of: text)
        var wavs: [Data] = []

        for piece in pieces {
            switch SpeechService.engine {
            case .gemini:
                if let data = await GeminiSpeech.shared.fetchAudio(piece) {
                    wavs.append(data)
                    continue
                }
            case .deepseek:
                if let data = await DeepSeekSpeech.shared.fetchAudio(piece, language: language) {
                    wavs.append(data)
                    continue
                }
            case .cloud, .system:
                break
            }
            // Fallback für dieses Stück: Systemstimme.
            if let data = await capturedAudio(piece, language: language, rate: 0.57) {
                wavs.append(data)
            }
        }

        guard !wavs.isEmpty else { return (nil, "audio/wav", true, GeminiSpeech.shared.lastError) }
        let merged = Self.mergeWAVs(wavs) ?? wavs[0]
        let usedFallback = SpeechService.engine == .gemini && !GeminiSpeech.shared.isConfigured
            || (SpeechService.engine == .gemini && GeminiSpeech.shared.lastError != nil)
        return (merged, "audio/wav", usedFallback, GeminiSpeech.shared.lastError)
    }

    nonisolated func audioData(for text: String, language: Language,
                   rate: Float = AVSpeechUtteranceDefaultSpeechRate,
                   speed: Double = 1.0) async -> (data: Data, mime: String)? {
        switch SpeechService.engine {
        case .cloud:
            if let data = await CloudSpeech.shared.fetchAudio(text, speed: speed) {
                return (data, "audio/mpeg")
            }
        case .deepseek:
            if let data = await DeepSeekSpeech.shared.fetchAudio(text, language: language) {
                return (data, "audio/wav")
            }
        case .gemini:
            if let data = await GeminiSpeech.shared.fetchAudio(text) {
                return (data, "audio/wav")
            }
        case .system:
            break
        }
        if let data = await capturedAudio(text, language: language, rate: rate) {
            return (data, "audio/wav")
        }
        return nil
    }

    /// Kurzer Test mit einer bestimmten Stimme (ignoriert Cloud/DeepSeek).
    func previewVoice(identifier: String?, language: Language) {
        let text: String
        if language.code.lowercased().hasPrefix("de") {
            text = "Hallo! Das ist die gewählte Stimme. Klingt sie gut?"
        } else if language.code.lowercased().hasPrefix("en") {
            text = "Hello! This is the selected voice."
        } else {
            text = "Test"
        }
        if let identifier, let voice = AVSpeechSynthesisVoice(identifier: identifier) {
            print("NiP Stimme: \(voice.name) (\(language.code)), Qualität \(voice.quality.rawValue)")
            speak(text, voiceIdentifier: identifier, languageCode: language.code)
        } else {
            let fallback = voice(for: language)
            print("NiP Stimme (beste): \(fallback?.name ?? "?"), Qualität \(fallback?.quality.rawValue ?? 0)")
            speak(text, voiceIdentifier: fallback?.identifier, languageCode: language.code)
        }
    }

    /// Ist für die Sprache eine bessere Stimme als Standard installiert?
    nonisolated func bestQuality(for language: Language) -> AVSpeechSynthesisVoiceQuality? {
        voice(for: language)?.quality
    }

    /// Punktwerte der SPRACHEN-Runde (auch Sortierreihenfolge der Knöpfe).
    static let sprachenPoints: [String: Int] = [
        "de-DE": 0, "en-US": 1, "hu-HU": 2, "lt-LT": 3, "el-GR": 4, "ja-JP": 5
    ]

    /// Sprachen nach aufsteigendem Punktwert (leicht → schwer).
    static var languagesByPoints: [Language] {
        languages.sorted {
            (sprachenPoints[$0.code] ?? 99) < (sprachenPoints[$1.code] ?? 99)
        }
    }

    /// Laufende Sprachausgabe sofort stoppen.
    func stopSpeaking() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    /// Sofort mit der Systemstimme der Sprache sprechen (ohne Cloud-Umweg).
    func speakSystemOnly(_ text: String, language: Language) {
        speakSystem(text, language: language)
    }

    private func speakSystem(_ text: String, language: Language) {
        let voice = voice(for: language)
        speak(text, voiceIdentifier: voice?.identifier, languageCode: language.code)
    }

    func speak(_ text: String, language: String) {
        speak(text, voiceIdentifier: nil, languageCode: language)
    }

    func speak(_ text: String, voiceIdentifier: String?, languageCode: String) {
        guard !text.isEmpty else { return }
        activateSession()

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voiceIdentifier.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
            ?? AVSpeechSynthesisVoice(language: languageCode)
            ?? AVSpeechSynthesisVoice(language: "de-DE")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.pitchMultiplier = 1.0

        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func activateSession() {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
                try session.setActive(true, options: [])
            } catch {
                // Ausgabe trotzdem versuchen.
            }
        }
    }
}
