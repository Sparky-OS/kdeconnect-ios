// SPDX-License-Identifier: GPL-2.0-only OR GPL-3.0-only OR LicenseRef-KDE-Accepted-GPL
// SPDX-FileCopyrightText: 2026 Daniel Campos Ramos <Capitain_Jack@yahoo.com>
import Foundation

/// The iPhone's half of the link negotiation with Sparky Stereo OS (row 1016): the same request and the same answer
/// as the Android app's (kdeconnect.hotspot.request, kdeconnect.hotspot). Foundation only, so it is tested wherever
/// Swift runs. Daniel, 2026-12-01: "our programs negotiate, not the link"; "\"Where a side cannot report something\"
/// is where we say - no compatible wifi, please connect usb cable".
///
/// What iOS lets an app read of its Wi-Fi (Apple, TN3111 "iOS Wi-Fi API overview": "iOS does not have a
/// general-purpose API for Wi-Fi scanning and configuration"): no channel, no band and no link rate. So the request
/// names no capability and no link sample, and the computer answers with the cable (an iPhone's Personal Hotspot
/// over USB, which the computer takes as the link), or the network both are on when the person chose it. Saving the
/// computer's hotspot is NEHotspotConfiguration (the Hotspot Configuration entitlement), approved once by the person.
enum HotspotNegotiation {
    static let requestType = "kdeconnect.hotspot.request"
    static let answerType = "kdeconnect.hotspot"

    /// The request: the person's path ("automatic", "shared", "hotspot" or "usb"), whether this iPhone reached the
    /// computer over Wi-Fi, and nothing it cannot read
    static func requestBody(path: String, onWiFi: Bool) -> [String: Any] {
        ["action": "start", "path": path, "link": ["sharedNetwork": onWiFi]]
    }

    static let stopBody: [String: Any] = ["action": "stop"]

    /// How long the iPhone waits for the computer at its address on the new link, as the Android app waits
    static let linkWait: TimeInterval = 90
    /// Where the computer is reached on that link: KDE Connect's port, as the Android app checks
    static let kdeConnectPort: UInt16 = 1716

    /// What iOS said of the save (NEHotspotConfigurationManager.apply's error): none, the configuration already there
    /// (alreadyAssociated), the person's refusal (userDenied), or another error
    enum Saved: Equatable { case applied, alreadyThere, refused, failed }

    /// Apple: "A successful configuration doesn't mean the device has joined that Wi-Fi network", so an applied or
    /// existing save goes on to wait for the computer at its address; a refusal or another error is said at once
    static func saveTaken(_ saved: Saved) -> Bool { saved == .applied || saved == .alreadyThere }

    enum Action: Equatable {
        /// the computer's hotspot: saved with NEHotspotConfiguration (the person approves once); the stream goes to
        /// the computer's address on it
        case join(ssid: String, password: String?, channel: Int, address: String)
        /// the network both are on is kept
        case stayShared
        /// no Wi-Fi both can use, and the computer can take the link over the cable: Personal Hotspot over USB
        case cable(computerSays: String)
        /// the cable carries the link: the stream goes to the computer's address on it
        case cableUp(address: String, computerSays: String)
        case cableAbsent(computerSays: String)
        /// neither a Wi-Fi both can use nor the cable
        case noPath(computerSays: String)
        case failed(computerSays: String)
        case stopped
        /// after a join or the cable: the computer answered at its address on the new link; the stream goes there
        case reached(address: String)
        /// iOS did not save the computer's hotspot: the person refused it, or iOS could not (said at once)
        case notSaved(channel: Int)
        /// the computer did not answer at its address on the new link within `linkWait`
        case notReached
    }

    static func onAnswer(_ answer: [String: Any]) -> Action {
        let says = answer["message"] as? String ?? ""
        let address = answer["address"] as? String ?? ""
        switch answer["state"] as? String {
        case "up":
            guard let ssid = answer["ssid"] as? String else { return .failed(computerSays: says) }
            let open = (answer["security"] as? String) == "open"
            let password = answer["password"] as? String
            if !open && password == nil { return .failed(computerSays: says) }
            let channel = (answer["channel"] as? NSNumber)?.intValue ?? (answer["channel"] as? Int) ?? 0
            return .join(ssid: ssid, password: open ? nil : password, channel: channel, address: address)
        case "shared": return .stayShared
        case "usb": return .cable(computerSays: says)
        case "cable-up": return address.isEmpty ? .failed(computerSays: says) : .cableUp(address: address, computerSays: says)
        case "cable-absent": return .cableAbsent(computerSays: says)
        case "no-path": return .noPath(computerSays: says)
        case "stopped": return .stopped
        default: return .failed(computerSays: says)
        }
    }
}
