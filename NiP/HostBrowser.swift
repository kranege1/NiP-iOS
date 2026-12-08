//
//  HostBrowser.swift
//  NiP
//
//  Findet Spielleitungen im WLAN über Bonjour (_nip._tcp). NetService liefert
//  sowohl die Adresse als auch den TXT-Record mit der fertigen URL.
//

import Foundation
import Combine

final class HostBrowser: NSObject, ObservableObject {
    struct Host: Identifiable, Equatable {
        let id: String
        let name: String
        let url: URL
        var device: String?
    }

    @Published private(set) var hosts: [Host] = []
    @Published private(set) var isSearching = false

    private let browser = NetServiceBrowser()
    private var services: [NetService] = []

    override init() {
        super.init()
        browser.delegate = self
    }

    func start() {
        guard !isSearching else { return }
        isSearching = true
        browser.searchForServices(ofType: "_nip._tcp.", inDomain: "local.")
    }

    func stop() {
        browser.stop()
        services.forEach { $0.stop() }
        services.removeAll()
        hosts.removeAll()
        isSearching = false
    }

    private static func address(from data: Data) -> String? {
        data.withUnsafeBytes { raw -> String? in
            guard let base = raw.baseAddress else { return nil }
            let family = base.assumingMemoryBound(to: sockaddr.self).pointee.sa_family
            guard family == sa_family_t(AF_INET) else { return nil }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(base.assumingMemoryBound(to: sockaddr.self),
                                     socklen_t(data.count),
                                     &host, socklen_t(host.count),
                                     nil, 0, NI_NUMERICHOST)
            guard result == 0 else { return nil }
            return String(cString: host)
        }
    }

    private static func txt(_ service: NetService) -> [String: String] {
        guard let data = service.txtRecordData() else { return [:] }
        return NetService.dictionary(fromTXTRecord: data).compactMapValues {
            String(data: $0, encoding: .utf8)
        }
    }
}

extension HostBrowser: NetServiceBrowserDelegate {
    func netServiceBrowser(_ browser: NetServiceBrowser,
                           didFind service: NetService,
                           moreComing: Bool) {
        service.delegate = self
        service.resolve(withTimeout: 8)
        services.append(service)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser,
                           didRemove service: NetService,
                           moreComing: Bool) {
        services.removeAll { $0.name == service.name }
        hosts.removeAll { $0.id == service.name }
    }

    func netServiceBrowserDidStopSearch(_ browser: NetServiceBrowser) {
        isSearching = false
    }

    func netServiceBrowser(_ browser: NetServiceBrowser,
                           didNotSearch errorDict: [String: NSNumber]) {
        isSearching = false
    }
}

extension HostBrowser: NetServiceDelegate {
    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender.port > 0 else { return }

        let txt = Self.txt(sender)
        let name = txt["name"] ?? sender.name

        let urlString: String
        if let advertised = txt["url"] {
            urlString = advertised
        } else if let ip = sender.addresses?.lazy.compactMap(Self.address(from:)).first {
            urlString = "http://\(ip):\(sender.port)"
        } else {
            return
        }

        guard let url = URL(string: urlString) else { return }

        // Alte Bonjour-Einträge zeigen oft auf einen toten Port. Deshalb
        // wird jeder Fund kurz geprüft, bevor er in der Liste erscheint.
        verify(Host(id: url.absoluteString, name: name, url: url, device: txt["device"]))
    }

    private func verify(_ host: Host) {
        // Ein Gerät kann mehrere (auch alte) Ankündigungen haben – pro
        // IP-Adresse gibt es nur einen Eintrag in der Liste.
        guard !hosts.contains(where: { $0.url == host.url || $0.url.host == host.url.host }) else { return }

        var request = URLRequest(url: host.url.appendingPathComponent("api/version"))
        request.timeoutInterval = 3
        request.cachePolicy = .reloadIgnoringLocalCacheData

        URLSession.shared.dataTask(with: request) { [weak self] _, response, _ in
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            DispatchQueue.main.async {
                guard let self,
                      !self.hosts.contains(where: { $0.url == host.url || $0.url.host == host.url.host })
                else { return }
                self.hosts.append(host)
                self.hosts.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            }
        }.resume()
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        // Beim nächsten Suchlauf erneut versuchen.
    }
}
