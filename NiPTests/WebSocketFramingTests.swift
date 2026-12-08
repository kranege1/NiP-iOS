//
//  WebSocketFramingTests.swift
//  NiPTests
//

import XCTest
@testable import NiP

@MainActor
final class WebSocketFramingTests: XCTestCase {
    func testAcceptKeyMatchesRFC6455Vector() {
        let key = "dGhlIHNhbXBsZSBub25jZQ=="
        XCTAssertEqual(WebSocketFraming.acceptKey(for: key), "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
    }

    func testTextRoundTripShortPayload() {
        let original = "Hallo NiP! 🎲"
        var buffer = Array(WebSocketFraming.text(original))
        let frames = WebSocketFraming.drain(buffer: &buffer)

        XCTAssertTrue(buffer.isEmpty)
        XCTAssertEqual(frames.count, 1)
        guard case .text(let decoded) = frames.first else {
            return XCTFail("Expected .text frame")
        }
        XCTAssertEqual(decoded, original)
    }

    func testTextRoundTripExtended16BitPayload() {
        let original = String(repeating: "a", count: 300)
        var buffer = Array(WebSocketFraming.text(original))
        let frames = WebSocketFraming.drain(buffer: &buffer)

        XCTAssertTrue(buffer.isEmpty)
        XCTAssertEqual(frames.count, 1)
        guard case .text(let decoded) = frames.first else {
            return XCTFail("Expected .text frame")
        }
        XCTAssertEqual(decoded, original)
    }

    func testIncompleteFrameRemainsInBuffer() {
        let full = Array(WebSocketFraming.text("Testnachricht"))
        var partial = Array(full.dropLast(3))
        let frames = WebSocketFraming.drain(buffer: &partial)

        XCTAssertTrue(frames.isEmpty)
        XCTAssertEqual(partial.count, full.count - 3)
    }

    func testMaskedClientTextFrameDecoding() {
        let payload = Array("42[\"ping\"]".utf8)
        let mask: [UInt8] = [0x12, 0x34, 0x56, 0x78]
        var bytes: [UInt8] = [0x81, 0x80 | UInt8(payload.count)]
        bytes.append(contentsOf: mask)
        for (index, byte) in payload.enumerated() {
            bytes.append(byte ^ mask[index % 4])
        }

        let frames = WebSocketFraming.drain(buffer: &bytes)
        XCTAssertTrue(bytes.isEmpty)
        XCTAssertEqual(frames.count, 1)
        guard case .text(let decoded) = frames.first else {
            return XCTFail("Expected .text frame")
        }
        XCTAssertEqual(decoded, "42[\"ping\"]")
    }

    func testControlFramesPongAndClose() {
        var pongBuffer = Array(WebSocketFraming.pong(Data("ok".utf8)))
        let pongFrames = WebSocketFraming.drain(buffer: &pongBuffer)
        XCTAssertEqual(pongFrames.count, 1)
        guard case .pong(let data) = pongFrames.first else {
            return XCTFail("Expected .pong frame")
        }
        XCTAssertEqual(String(data: data, encoding: .utf8), "ok")

        var closeBuffer = Array(WebSocketFraming.close())
        let closeFrames = WebSocketFraming.drain(buffer: &closeBuffer)
        XCTAssertEqual(closeFrames.count, 1)
        guard case .close = closeFrames.first else {
            return XCTFail("Expected .close frame")
        }
    }
}
