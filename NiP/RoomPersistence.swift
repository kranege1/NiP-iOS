//
//  RoomPersistence.swift
//  NiP
//
//  Sichert den Spiezustand auf die Platte, damit ein Neustart der Host-App
//  (oder ein kurzes Wegwischen) die Runde nicht vernichtet.
//

import Foundation

struct PersistedRoom: Codable {
    struct PlayerState: Codable {
        var key: String
        var name: String
        var color: String
        var points: Int
        var isBot: Bool
    }

    struct AnswerState: Codable {
        var name: String
        var text: String
    }

    var players: [PlayerState]
    var points: [String: Int]
    var question: String
    var area: String
    var roundActive: Bool
    var answers: [AnswerState]
    var submitted: [String]
    var realAnswer: String
    var shuffled: [AnswerState]?
    var answersFinalized: Bool
    var votes: [String: String]
    var votingActive: Bool
    var phase: String
}

enum RoomStore {
    private static let folderName = "NiP"
    private static let fileName = "room.json"

    private static var directory: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent(folderName, isDirectory: true)
    }

    private static var fileURL: URL? {
        directory?.appendingPathComponent(fileName)
    }

    static func save(_ room: PersistedRoom) {
        guard let directory, let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(room)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Persistenz ist Komfort, kein Grund das Spiel zu stoppen.
        }
    }

    static func load() -> PersistedRoom? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(PersistedRoom.self, from: data)
    }

    static func clear() {
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }
}
