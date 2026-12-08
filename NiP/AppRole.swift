//
//  AppRole.swift
//  NiP
//
//  Ein Gerät = eine Rolle. Spieler sehen nur ihr Spielfeld,
//  die Spielleitung läuft auf einem eigenen Gerät (z. B. iPad),
//  der Screen optional auf einem weiteren.
//

import Foundation

enum AppRole: String, CaseIterable, Identifiable {
    case player
    case admin
    case screen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .player: return "Spieler"
        case .admin: return "Spielleitung"
        case .screen: return "Screen"
        }
    }

    var headline: String {
        switch self {
        case .player: return "Mitspielen"
        case .admin: return "Spiel leiten"
        case .screen: return "Beamer-Ansicht"
        }
    }

    var subtitle: String {
        switch self {
        case .player: return "Name eingeben, beitreten, antworten. Nur das Spielfeld."
        case .admin: return "Begriffe laden, Fragen senden, Antworten auflösen. Eigenes Gerät."
        case .screen: return "Live-Ansicht für Beamer oder Fernseher. Ohne Bedienelemente."
        }
    }

    var systemImage: String {
        switch self {
        case .player: return "person.fill"
        case .admin: return "slider.horizontal.3"
        case .screen: return "display"
        }
    }

    var path: String? {
        switch self {
        case .player, .admin: return nil
        case .screen: return "screen.html"
        }
    }

    var queryItems: [URLQueryItem] {
        switch self {
        case .admin: return [URLQueryItem(name: "admin", value: "1")]
        default: return []
        }
    }

    func url(base: URL) -> URL {
        var url = base
        if let path {
            url.appendPathComponent(path)
        }
        if !queryItems.isEmpty,
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = queryItems
            if let result = components.url { url = result }
        }
        return url
    }
}
