//
//  PlayerStatus.swift
//  NiP
//
//  Kleine Verbindungsanzeige für alle Geräte: zwei Buchstaben pro Spieler,
//  grün = verbunden, rot = offline. Daten kommen vom Host über /api/players.
//

import Foundation
import SwiftUI
import Combine

struct PlayerStatus: Identifiable, Decodable, Equatable {
    let playerId: String
    let name: String
    let color: String
    let online: Bool
    let isHost: Bool
    let points: Int

    enum CodingKeys: String, CodingKey {
        case playerId = "id"
        case name, color, online, isHost, points
    }

    var id: String { playerId }

    /// Zwei Buchstaben, Bots ohne „#".
    var initials: String {
        let cleaned = name
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespaces)
        return String(cleaned.prefix(2)).uppercased()
    }
}

@MainActor
final class PlayerStatusMonitor: ObservableObject {
    @Published private(set) var players: [PlayerStatus] = []

    private var task: Task<Void, Never>?
    private var currentBase: URL?

    func start(baseURL: URL) {
        guard currentBase != baseURL || task == nil else { return }
        stop()
        currentBase = baseURL

        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh(baseURL: baseURL)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Sofort aktualisieren (nach Admin-Aktionen, ohne auf das Polling zu warten).
    func refreshNow() {
        guard let base = currentBase else { return }
        Task { await refresh(baseURL: base) }
    }

    func stop() {
        task?.cancel()
        task = nil
        currentBase = nil
        players = []
    }

    private func refresh(baseURL: URL) async {
        let url = baseURL.appendingPathComponent("api/players")
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let list = try? JSONDecoder().decode([PlayerStatus].self, from: data) else { return }

        let sorted = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if sorted != players { players = sorted }
    }
}

extension Color {
    /// Parsed "#RRGGBB" aus dem Server.
    init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
        self.init(.sRGB,
                  red: Double((number >> 16) & 0xFF) / 255,
                  green: Double((number >> 8) & 0xFF) / 255,
                  blue: Double(number & 0xFF) / 255)
    }
}

struct PlayerStatusBar: View {
    let players: [PlayerStatus]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(players) { player in
                    let color = Color(hex: player.color) ?? .primary

                    HStack(spacing: 4) {
                        Circle()
                            .fill(player.online ? Color.green : Color.red)
                            .frame(width: 6, height: 6)

                        Text(player.initials)
                            .font(.caption2.weight(.bold))
                            .monospaced()
                            .foregroundStyle(color)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(color.opacity(0.16), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.5)
                    )
                    .accessibilityLabel("\(player.name), \(player.online ? "verbunden" : "offline")")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .background(Color(.systemBackground))
        .overlay(alignment: .bottom) {
            Divider().opacity(0.4)
        }
    }
}
