//
//  NetworkInfo.swift
//  NiP
//

import Foundation

enum NetworkInfo {
    /// IPv4-Adresse im WLAN (en0/en1), damit Spieler dem Host folgen können.
    static func lanAddress() -> String? {
        var address: String?
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return nil }
        defer { freeifaddrs(interfaces) }

        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            if interface.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let result = getnameinfo(interface.ifa_addr,
                                             socklen_t(interface.ifa_addr.pointee.sa_len),
                                             &host, socklen_t(host.count),
                                             nil, 0, NI_NUMERICHOST)
                    if result == 0 {
                        address = String(cString: host)
                        if name == "en0" { break }
                    }
                }
            }
            pointer = interface.ifa_next
        }
        return address
    }
}
