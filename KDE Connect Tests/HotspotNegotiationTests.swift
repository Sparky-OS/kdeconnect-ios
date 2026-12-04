// SPDX-License-Identifier: GPL-2.0-only OR GPL-3.0-only OR LicenseRef-KDE-Accepted-GPL
// SPDX-FileCopyrightText: 2026 Daniel Campos Ramos <Capitain_Jack@yahoo.com>
import XCTest
@testable import KDE_Connect

/// The iPhone's answers are the Android app's (row 1016): the same states, the same address for the stream
final class HotspotNegotiationTests: XCTestCase {
    private let up: [String: Any] = ["state": "up", "ssid": "test-hotspot", "security": "wpa-psk",
                                     "password": "test-pass-1016", "channel": 165, "address": "10.42.0.1"]

    func testTheRequestNamesNoCapabilityIOSCannotRead() {
        let body = HotspotNegotiation.requestBody(path: "automatic", onWiFi: true)
        XCTAssertNil(body["channels"]); XCTAssertNil(body["bands"])
        XCTAssertEqual((body["link"] as? [String: Any])?["sharedNetwork"] as? Bool, true)
        XCTAssertNil((body["link"] as? [String: Any])?["wifi"])
    }

    func testTheHotspotIsJoinedWithItsAddress() {
        XCTAssertEqual(HotspotNegotiation.onAnswer(up), .join(ssid: "test-hotspot", password: up["password"] as? String, channel: 165, address: "10.42.0.1"))
        var open = up; open["security"] = "open"; open["password"] = nil
        XCTAssertEqual(HotspotNegotiation.onAnswer(open), .join(ssid: "test-hotspot", password: nil, channel: 165, address: "10.42.0.1"))
        var secret = up; secret["password"] = nil
        XCTAssertEqual(HotspotNegotiation.onAnswer(secret), .failed(computerSays: ""))
    }

    func testTheCableIsAWorkingPath() {
        XCTAssertEqual(HotspotNegotiation.onAnswer(["state": "usb", "message": "m"]), .cable(computerSays: "m"))
        XCTAssertEqual(HotspotNegotiation.onAnswer(["state": "cable-up", "address": "172.20.10.2", "message": "m"]), .cableUp(address: "172.20.10.2", computerSays: "m"))
        XCTAssertEqual(HotspotNegotiation.onAnswer(["state": "cable-up"]), .failed(computerSays: ""))
        XCTAssertEqual(HotspotNegotiation.onAnswer(["state": "cable-absent", "message": "m"]), .cableAbsent(computerSays: "m"))
        XCTAssertEqual(HotspotNegotiation.onAnswer(["state": "no-path", "message": "m"]), .noPath(computerSays: "m"))
    }

    func testIOSSaysWhenItsSaveIsRefused() {
        XCTAssertTrue(HotspotNegotiation.saveTaken(.applied))
        XCTAssertTrue(HotspotNegotiation.saveTaken(.alreadyThere))
        XCTAssertFalse(HotspotNegotiation.saveTaken(.refused))
        XCTAssertFalse(HotspotNegotiation.saveTaken(.failed))
    }

    func testTheOtherAnswers() {
        XCTAssertEqual(HotspotNegotiation.onAnswer(["state": "shared"]), .stayShared)
        XCTAssertEqual(HotspotNegotiation.onAnswer(["state": "stopped"]), .stopped)
        XCTAssertEqual(HotspotNegotiation.onAnswer(["state": "no-compatible", "message": "x"]), .failed(computerSays: "x"))
    }
}
