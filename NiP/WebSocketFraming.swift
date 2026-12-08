//
//  WebSocketFraming.swift
//  NiP
//
//  Minimales RFC-6455-Framing: reicht für Text-Nachrichten, Ping/Pong und Close.
//

import Foundation
import CryptoKit

enum WebSocketFrame {
    case text(String)
    case ping(Data)
    case pong(Data)
    case close
}

enum WebSocketFraming {
    /// Liest alle vollständigen Frames aus dem Puffer und entfernt sie daraus.
    static func drain(buffer: inout [UInt8]) -> [WebSocketFrame] {
        var frames: [WebSocketFrame] = []

        while true {
            guard buffer.count >= 2 else { break }

            let byte0 = buffer[0]
            let byte1 = buffer[1]
            let opcode = byte0 & 0x0F
            let masked = (byte1 & 0x80) != 0
            var length = Int(byte1 & 0x7F)
            var offset = 2

            if length == 126 {
                guard buffer.count >= 4 else { break }
                length = Int(buffer[2]) << 8 | Int(buffer[3])
                offset = 4
            } else if length == 127 {
                guard buffer.count >= 10 else { break }
                var value: UInt64 = 0
                for i in 0..<8 { value = value << 8 | UInt64(buffer[2 + i]) }
                guard value <= UInt64(Int.max) else { return frames }
                length = Int(value)
                offset = 10
            }

            let maskLength = masked ? 4 : 0
            let total = offset + maskLength + length
            guard buffer.count >= total else { break }

            var payload = Array(buffer[(offset + maskLength)..<total])
            if masked {
                let mask = Array(buffer[offset..<(offset + 4)])
                for i in 0..<payload.count {
                    payload[i] ^= mask[i % 4]
                }
            }
            buffer.removeFirst(total)

            switch opcode {
            case 0x1:
                if let text = String(bytes: payload, encoding: .utf8) {
                    frames.append(.text(text))
                }
            case 0x8:
                frames.append(.close)
            case 0x9:
                frames.append(.ping(Data(payload)))
            case 0xA:
                frames.append(.pong(Data(payload)))
            default:
                break // Binär/Fragmente werden hier nicht gebraucht
            }
        }

        return frames
    }

    static func text(_ string: String) -> Data {
        encode(opcode: 0x1, payload: Array(string.utf8))
    }

    static func pong(_ data: Data) -> Data {
        encode(opcode: 0xA, payload: Array(data))
    }

    static func close() -> Data {
        encode(opcode: 0x8, payload: [])
    }

    private static func encode(opcode: UInt8, payload: [UInt8]) -> Data {
        var bytes: [UInt8] = [0x80 | opcode]
        let count = payload.count

        if count < 126 {
            bytes.append(UInt8(count))
        } else if count <= 0xFFFF {
            bytes.append(126)
            bytes.append(UInt8((count >> 8) & 0xFF))
            bytes.append(UInt8(count & 0xFF))
        } else {
            bytes.append(127)
            for shift in stride(from: 56, through: 0, by: -8) {
                bytes.append(UInt8((count >> shift) & 0xFF))
            }
        }

        bytes.append(contentsOf: payload)
        return Data(bytes)
    }

    /// Sec-WebSocket-Accept nach RFC 6455.
    static func acceptKey(for key: String) -> String {
        let magic = key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = InsecureSHA1.hash(Array(magic.utf8))
        return Data(digest).base64EncodedString()
    }
}

private enum InsecureSHA1 {
    static func hash(_ bytes: [UInt8]) -> [UInt8] {
        Array(Insecure.SHA1.hash(data: Data(bytes)))
    }
}
