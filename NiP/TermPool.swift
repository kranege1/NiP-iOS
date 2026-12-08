//
//  TermPool.swift
//  NiP
//
//  Lädt die Begriffe aus der gebündelten terms.js, damit der Server im
//  Automatik-Modus selbst Fragen stellen und die richtige Antwort kennen kann.
//

import Foundation

struct Term: Decodable {
    let term: String
    let definition: String
    let area: String
}

enum TermPool {
    static let all: [Term] = load()

    static var areas: [String] {
        Array(Set(all.map(\.area))).sorted()
    }

    static func terms(in areas: [String]) -> [Term] {
        guard !areas.isEmpty else { return all }
        let wanted = Set(areas)
        return all.filter { wanted.contains($0.area) }
    }

    static func random(in areas: [String], excluding used: Set<String>) -> Term? {
        let pool = terms(in: areas)
        let fresh = pool.filter { !used.contains($0.term) }
        return (fresh.isEmpty ? pool : fresh).randomElement()
    }

    private static func load() -> [Term] {
        guard let data = WebAssets.data(for: "terms.js"),
              let text = String(data: data, encoding: .utf8),
              let start = text.firstIndex(of: "["),
              let end = text.lastIndex(of: "]") else { return [] }

        let json = String(text[start...end])
        return (try? JSONDecoder().decode([Term].self, from: Data(json.utf8))) ?? []
    }
}
