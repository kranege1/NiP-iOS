//
//  HostController.swift
//  NiP
//
//  Startet den lokalen Server, sobald dieses Gerät die Spielleitung übernimmt.
//

import Foundation
import Combine

@MainActor
final class HostController: ObservableObject {
    static let shared = HostController()

    @Published private(set) var port: UInt16?
    @Published private(set) var errorText: String?
    @Published private(set) var playerCount: Int = 0
    @Published private(set) var startedAt: Date?
    /// Bonjour steht nicht zur Verfügung (z. B. Netzwerkfreigabe verweigert).
    @Published private(set) var bonjourUnavailable = false

    private var server: HostServer?

    var isRunning: Bool { port != nil }

    var lanAddress: String? { NetworkInfo.lanAddress() }

    var baseURL: URL? {
        guard let port else { return nil }
        return URL(string: "http://127.0.0.1:\(port)")
    }

    func startIfNeeded() {
        guard server == nil else { return }

        let server = HostServer()
        server.onReady = { [weak self] port in
            Task { @MainActor in
                self?.port = port
                self?.startedAt = Date()
                self?.errorText = nil
            }
        }
        server.onFailure = { [weak self] message in
            Task { @MainActor in
                self?.errorText = message
                self?.port = nil
                self?.server = nil
            }
        }
        server.onBonjourUnavailable = { [weak self] in
            Task { @MainActor in self?.bonjourUnavailable = true }
        }
        self.server = server
        server.start()
    }

    /// Sauberer Neustart: erst warten, bis der alte Listener freigegeben ist.
    func restart() {
        guard let server else {
            startIfNeeded()
            return
        }
        port = nil
        startedAt = nil
        errorText = nil
        self.server = nil

        server.stop { [weak self] in
            Task { @MainActor in
                self?.startIfNeeded()
            }
        }
    }

    func stop() {
        server?.stop()
        server = nil
        port = nil
        startedAt = nil
        errorText = nil
        bonjourUnavailable = false
    }
}
