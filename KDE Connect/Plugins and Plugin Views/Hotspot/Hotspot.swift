// SPDX-License-Identifier: GPL-2.0-only OR GPL-3.0-only OR LicenseRef-KDE-Accepted-GPL
// SPDX-FileCopyrightText: 2026 Daniel Campos Ramos <Capitain_Jack@yahoo.com>
import Foundation
import Combine
#if !os(macOS)
import Network
import NetworkExtension
#endif

/// Asks the paired computer for a link before a stream (row 1016) and acts on its answer: keeps the network both are
/// on, saves the computer's hotspot (NEHotspotConfiguration; the person approves once), or takes the cable. Packets of
/// an unpaired device never reach a plugin (Device.m), and this plugin never pairs.
@objc class Hotspot: NSObject, ObservablePlugin {
    @objc weak var controlDevice: Device!
    @Published private(set) var lastAction: HotspotNegotiation.Action?
    private var onLink: ((HotspotNegotiation.Action) -> Void)?

    @objc init(controlDevice: Device) {
        self.controlDevice = controlDevice
        super.init()
    }

    /// The start of the casting: the request, then each answer to `onLink` on the main queue
    func requestLink(path: String = "automatic", onLink: @escaping (HotspotNegotiation.Action) -> Void) {
        self.onLink = onLink
#if !os(macOS)
        // whether this iPhone reaches the computer over Wi-Fi now: NWPathMonitor's first path, then the request
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            monitor.cancel()
            self?.send(HotspotNegotiation.requestBody(path: path, onWiFi: path.usesInterfaceType(.wifi)))
        }
        monitor.start(queue: DispatchQueue.global(qos: .userInitiated))
#else
        send(HotspotNegotiation.requestBody(path: path, onWiFi: true))
#endif
    }

    /// The end of the casting: the computer stops the hotspot it started; a saved network stays saved and the iPhone
    /// goes back to its own network once the hotspot is off
    func stopLink() {
        onLink = nil
        send(HotspotNegotiation.stopBody)
    }

    @objc func onDevicePacketReceived(np: NetworkPacket) {
        guard np.type.rawValue == HotspotNegotiation.answerType else { return }
        let action = HotspotNegotiation.onAnswer(np._Body as? [String: Any] ?? [:])
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if case let .join(ssid, password, _, _) = action { self.join(ssid: ssid, password: password) }
            self.lastAction = action
            self.onLink?(action)
        }
    }

    private func join(ssid: String, password: String?) {
#if !os(macOS)
        let configuration = password.map { NEHotspotConfiguration(ssid: ssid, passphrase: $0, isWEP: false) }
            ?? NEHotspotConfiguration(ssid: ssid)
        // not joinOnce: the cast runs in Flat Headset, so the network must outlive this app's time in the foreground
        configuration.joinOnce = false
        NEHotspotConfigurationManager.shared.apply(configuration) { error in
            if let error { NSLog("hotspot: the computer's network was not saved: %@", error.localizedDescription) }
        }
#endif
    }

    private func send(_ body: [String: Any]) {
        guard let device = controlDevice, device.isPaired(), device.isReachable() else { return }
        let packet = NetworkPacket(type: NetworkPacket.`Type`(rawValue: HotspotNegotiation.requestType))
        packet._Body = NSMutableDictionary(dictionary: body)
        device.send(packet, tag: Int(PACKET_TAG_NORMAL))
    }
}
