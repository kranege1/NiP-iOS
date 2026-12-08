//
//  AppCoreTests.swift
//  NiPTests
//

import XCTest
@testable import NiP

@MainActor
final class AppCoreTests: XCTestCase {
    func testAppRoleURLs() throws {
        let base = try XCTUnwrap(URL(string: "http://192.168.1.10:8080"))

        XCTAssertEqual(AppRole.player.url(base: base).absoluteString, "http://192.168.1.10:8080")
        XCTAssertEqual(AppRole.admin.url(base: base).absoluteString, "http://192.168.1.10:8080?admin=1")
        XCTAssertEqual(AppRole.screen.url(base: base).absoluteString, "http://192.168.1.10:8080/screen.html")
    }

    func testWebAssetsMimeTypesAndTraversalGuard() {
        XCTAssertEqual(WebAssets.mimeType(for: "index.html"), "text/html; charset=utf-8")
        XCTAssertEqual(WebAssets.mimeType(for: "app.js"), "text/javascript; charset=utf-8")
        XCTAssertEqual(WebAssets.mimeType(for: "styles.css"), "text/css; charset=utf-8")
        XCTAssertEqual(WebAssets.mimeType(for: "spr.mp3"), "audio/mpeg")
        XCTAssertEqual(WebAssets.mimeType(for: "unknown.bin"), "application/octet-stream")

        XCTAssertNil(WebAssets.url(for: ""))
        XCTAssertNil(WebAssets.url(for: "../Info.plist"))
    }

    func testTermPoolLoadsAndFiltersAreas() {
        XCTAssertFalse(TermPool.all.isEmpty)
        XCTAssertFalse(TermPool.areas.isEmpty)

        if let firstArea = TermPool.areas.first {
            let filtered = TermPool.terms(in: [firstArea])
            XCTAssertFalse(filtered.isEmpty)
            XCTAssertTrue(filtered.allSatisfy { $0.area == firstArea })
        }

        let random = TermPool.random(in: [], excluding: [])
        XCTAssertNotNil(random)
    }

    func testPersistedRoomCodableRoundTrip() throws {
        let room = PersistedRoom(
            players: [
                .init(key: "p1", name: "Anna", color: "#ff9500", points: 5, isBot: false)
            ],
            points: ["Anna": 5],
            question: "Was ist ein Quokka?",
            area: "Natur",
            roundActive: true,
            answers: [.init(name: "Anna", text: "Ein Musikinstrument")],
            submitted: ["Anna"],
            realAnswer: "Ein Kurzschwanzkänguru",
            shuffled: nil,
            answersFinalized: false,
            votes: [:],
            votingActive: false,
            phase: "question"
        )

        let data = try JSONEncoder().encode(room)
        let decoded = try JSONDecoder().decode(PersistedRoom.self, from: data)

        XCTAssertEqual(decoded.players.count, 1)
        XCTAssertEqual(decoded.players.first?.name, "Anna")
        XCTAssertEqual(decoded.points["Anna"], 5)
        XCTAssertEqual(decoded.question, "Was ist ein Quokka?")
        XCTAssertEqual(decoded.phase, "question")
    }
}
