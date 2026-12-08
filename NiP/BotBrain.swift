//
//  BotBrain.swift
//  NiP
//
//  Erzeugt Bot-Antworten in drei Stufen:
//  1. DeepSeek-API (API-Key in den Einstellungen)
//  2. Apple Foundation Models (on-device, iOS 26+)
//  3. Eingebaute Zufallsantworten
//

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum BotAnswerSource {
    case deepSeek
    case appleIntelligence
    case fallback
}

enum AnswerStyle {
    case shortDefinition
    case city
    case country
    case term
    case meaning
}

struct BotBrain {
    static let shared = BotBrain()

    private static let fallbackAnswers = [
        "Ein uraltes Werkzeug aus der Seefahrt",
        "Damit misst man, wie tief das Wasser ist",
        "Das war ein Ritual bei den Römern",
        "Ein Teil vom Schiff, glaube ich",
        "Klingt nach einem Musikinstrument",
        "Etwas, das man zum Kochen braucht",
        "Ein Gerät für die Sternenkunde",
        "Keine Ahnung, aber es klingt wichtig",
        "Ein Fachbegriff aus der Weberei",
        "So nannte man früher eine Kopfbedeckung",
        "Ein kleiner Hebel an der Uhr",
        "Das ist eine alte Maßeinheit für Wein"
    ]

    static func style(for area: String) -> AnswerStyle {
        let value = area.lowercased()
        if value.contains("stadt") { return .city }
        if value.contains("land") { return .country }
        if value.contains("activity") { return .term }
        if value.contains("sprachen") { return .meaning }
        return .shortDefinition
    }

    private static func instruction(for style: AnswerStyle, count: Int) -> String {
        switch style {
        case .city:
            return "Nenne \(count) Städtenamen, die NICHT offensichtlich durch die Frage beschrieben werden, als falsche Antworten aber plausibel wirken. Nur den Namen, kein Satz, kein Land."
        case .country:
            return "Nenne \(count) Ländernamen, die NICHT offensichtlich durch die Frage beschrieben werden, als falsche Antworten aber plausibel wirken. Nur den Namen, kein Satz."
        case .term:
            return "Nenne \(count) einzelne Begriffe (1-3 Wörter), die zum gesuchten Wort passen könnten, aber falsch sind. Kein Satz."
        case .meaning:
            return "Nenne \(count) falsche deutsche Bedeutungen bzw. Übersetzungen als kurze Sätze (je maximal 60 Zeichen)."
        case .shortDefinition:
            return "Schreibe \(count) kurze, plausibel klingende, aber falsche Definitionen (je maximal 60 Zeichen, Deutsch)."
        }
    }

    private static func suggestionInstruction(for style: AnswerStyle) -> String {
        switch style {
        case .city:
            return "Die Stichworte beschreiben eine bekannte Stadt. Nenne eine ANDERE Stadt, auf die höchstens EINES der Stichworte zutrifft. Antworte nur mit dem Stadtnamen."
        case .country:
            return "Die Stichworte beschreiben ein bekanntes Land. Nenne ein ANDERES Land, auf das NICHT alle Stichworte zutreffen. Antworte nur mit dem Ländernamen."
        case .term:
            return "Die Stichworte beziehen sich auf einen Begriff. Nenne EINEN anderen, plausiblen Begriff (1-3 Wörter). Kein Satz."
        case .meaning:
            return "Die Stichworte beziehen sich auf einen fremdsprachigen Satz. Formuliere EINE falsche deutsche Bedeutung als kurzen Satz (max. 60 Zeichen)."
        case .shortDefinition:
            return "Erfinde aus den Stichworten EINE plausible, aber falsche Definition (maximal 60 Zeichen, Deutsch)."
        }
    }

    /// Liefert plausible Falschantworten – mindestens eine pro Bot.
    func answers(for question: String, count: Int, area: String = "",
                 avoidAnswer: String = "") async -> (texts: [String], source: BotAnswerSource) {
        let style = Self.style(for: area)
        guard count > 0 else { return ([], .fallback) }

        let apiKey = UserDefaults.standard.string(forKey: "botAPIKey") ?? ""
        if !apiKey.isEmpty,
           let generated = await deepSeekAnswers(question: question, count: count, apiKey: apiKey, style: style, avoidAnswer: avoidAnswer) {
            return (generated, .deepSeek)
        }

        if let local = await appleIntelligenceAnswers(question: question, count: count, style: style, avoidAnswer: avoidAnswer) {
            return (local, .appleIntelligence)
        }

        return (randomFallbacks(count: count), .fallback)
    }

    // MARK: - Spieler-Vorschlag

    /// Verfeinert Stichworte zu einer falschen Antwort (DeepSeek, sonst Apple).
    func suggestion(for question: String, keywords: String, area: String,
                    avoidAnswer: String = "") async -> String? {
        let style = Self.style(for: area)
        let avoidHint = avoidAnswer.isEmpty
            ? ""
            : "Die richtige Antwort lautet \"\(avoidAnswer)\" – verwende sie auf keinen Fall.\n"
        let prompt = """
        Frage: "\(question)".
        Stichworte des Spielers: "\(keywords)".
        \(avoidHint)\(Self.suggestionInstruction(for: style))
        """

        let apiKey = UserDefaults.standard.string(forKey: "botAPIKey") ?? ""
        if !apiKey.isEmpty,
           let text = await deepSeekText(prompt: prompt, apiKey: apiKey) {
            return cleanedSingleLine(text)
        }

        if let text = await appleIntelligenceText(prompt: prompt,
                                                  instructions: "Du hilfst bei einem Partyspiel und erfindest überzeugende Falschantworten.") {
            return cleanedSingleLine(text)
        }

        return nil
    }

    private func cleanedSingleLine(_ text: String) -> String? {
        let cleaned = text
            .replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let line = cleaned.split(separator: "\n").first.map(String.init) else { return nil }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(80))
    }

    // MARK: - DeepSeek

    private func deepSeekText(prompt: String, apiKey: String) async -> String? {
        var request = URLRequest(url: URL(string: "https://api.deepseek.com/chat/completions")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 4
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let payload: [String: Any] = [
            "model": UserDefaults.standard.string(forKey: "botModel") ?? "deepseek-chat",
            "messages": [
                ["role": "system", "content": "Du erfindest überzeugende, aber falsche Definitionen für ein Partyspiel."],
                ["role": "user", "content": prompt]
            ],
            "temperature": 1.0,
            "max_tokens": 300
        ]

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = root["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String else { return nil }
            return content
        } catch {
            return nil
        }
    }

    private func deepSeekAnswers(question: String, count: Int, apiKey: String, style: AnswerStyle,
                                 avoidAnswer: String) async -> [String]? {
        let avoidHint = avoidAnswer.isEmpty
            ? ""
            : "Die richtige Antwort lautet \"\(avoidAnswer)\" – verwende sie auf keinen Fall.\n"
        let prompt = """
        Frage: "\(question)".
        \(avoidHint)\(Self.instruction(for: style, count: count))
        Antworte ausschließlich mit einem JSON-Array aus Strings.
        """
        guard let content = await deepSeekText(prompt: prompt, apiKey: apiKey) else { return nil }
        let parsed = parseStrings(from: content)
        return parsed.isEmpty ? nil : parsed
    }

    // MARK: - Apple Intelligence

    private func appleIntelligenceAnswers(question: String, count: Int, style: AnswerStyle,
                        avoidAnswer: String) async -> [String]? {
        let avoidHint = avoidAnswer.isEmpty
            ? ""
            : "Die richtige Antwort lautet \"\(avoidAnswer)\" – verwende sie auf keinen Fall.\n"
        let prompt = """
        Frage: "\(question)".
        \(avoidHint)\(Self.instruction(for: style, count: count))
        Antworte nur mit einer JSON-Liste aus Strings.
        """
        guard let text = await appleIntelligenceText(prompt: prompt,
                                                     instructions: "Du erfindest kurze, überzeugende, aber falsche Definitionen für ein Partyspiel.") else { return nil }
        let parsed = parseStrings(from: text)
        return parsed.isEmpty ? nil : parsed
    }

    private func appleIntelligenceText(prompt: String, instructions: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            do {
                let model = SystemLanguageModel.default
                guard case .available = model.availability else { return nil }
                let session = LanguageModelSession(model: model, instructions: instructions)
                let response = try await session.respond(to: prompt)
                return response.content
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    // MARK: - Helfer

    private func parseStrings(from text: String) -> [String] {
        var candidates: [String] = []

        if let start = text.firstIndex(of: "["),
           let end = text.lastIndex(of: "]"),
           start < end {
            let json = String(text[start...end])
            if let data = json.data(using: .utf8),
               let array = try? JSONSerialization.jsonObject(with: data) as? [String] {
                candidates = array
            }
        }

        if candidates.isEmpty {
            candidates = text
                .split(separator: "\n")
                .map { line -> String in
                    var cleaned = String(line).trimmingCharacters(in: .whitespaces)
                    cleaned = cleaned.replacingOccurrences(of: "\"", with: "")
                    cleaned = cleaned.replacingOccurrences(of: "•", with: "")
                    cleaned = cleaned.replacingOccurrences(of: "*", with: "")
                    let junk = CharacterSet(charactersIn: "-–—.()0123456789 ")
                        .union(.whitespaces)
                    return cleaned.trimmingCharacters(in: junk)
                }
                .filter { !$0.isEmpty }
        }

        var seen = Set<String>()
        return candidates.compactMap { raw -> String? in
            var cleaned = raw
                .replacingOccurrences(of: "\"", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-–—•* "))

            // Ortsnamen: keine Satzzeichen, keine Zusätze.
            let plain = cleaned
                .replacingOccurrences(of: "Antwort:", with: "")
                .replacingOccurrences(of: "Die Stadt", with: "")
                .replacingOccurrences(of: "Das Land", with: "")
                .trimmingCharacters(in: .whitespaces)
            if plain.range(of: "^[\\p{L}\\s\\-'.]{2,40}$", options: .regularExpression) != nil,
               plain.split(separator: " ").count <= 4 {
                cleaned = plain
            }

            guard !cleaned.isEmpty else { return nil }
            let capped = String(cleaned.prefix(80))
            let key = capped.lowercased()
            guard seen.insert(key).inserted else { return nil }
            return capped
        }
    }

    private func randomFallbacks(count: Int) -> [String] {
        var pool = Self.fallbackAnswers.shuffled()
        while pool.count < count {
            pool += Self.fallbackAnswers.shuffled()
        }
        return Array(pool.prefix(count))
    }
}
