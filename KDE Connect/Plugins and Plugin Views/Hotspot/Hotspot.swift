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
    /// one number per cast: a save's result or a wait that arrives after the cast ended (or a newer one began) is dropped
    private var cast = 0

    @objc init(controlDevice: Device) {
        self.controlDevice = controlDevice
        super.init()
    }

    /// The start of the casting: the request, then each answer to `onLink` on the main queue
    func requestLink(path: String = "automatic", onLink: @escaping (HotspotNegotiation.Action) -> Void) {
        cast += 1
        self.onLink = onLink
#if !os(macOS)
        // whether this iPhone reaches the computer over Wi-Fi now: NWPathMonitor's first path, then the request
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] current in
            monitor.cancel()
            self?.send(HotspotNegotiation.requestBody(path: path, onWiFi: current.usesInterfaceType(.wifi)))
        }
        monitor.start(queue: DispatchQueue.global(qos: .userInitiated))
#else
        send(HotspotNegotiation.requestBody(path: path, onWiFi: true))
#endif
    }

    /// The end of the casting: the computer stops the hotspot it started; a saved network stays saved and the iPhone
    /// goes back to its own network once the hotspot is off
    func stopLink() {
        cast += 1
        onLink = nil
        send(HotspotNegotiation.stopBody)
    }

    @objc func onDevicePacketReceived(np: NetworkPacket) {
        guard np.type.rawValue == HotspotNegotiation.answerType else { return }
        let action = HotspotNegotiation.onAnswer(np._Body as? [String: Any] ?? [:])
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // the answer's sentence first, then the save or the wait: the stream opens only once the computer answers
            self.tell(action)
            switch action {
            case let .join(ssid, password, channel, address):
                self.join(ssid: ssid, password: password, channel: channel, address: address)
            case let .cableUp(address, _):
                self.reach(address)
            default:
                break
            }
        }
    }

    private func tell(_ action: HotspotNegotiation.Action) {
        lastAction = action
        onLink?(action)
    }

    /// Saves the computer's hotspot; a refusal or an error is said at once (Apple: "A value of
    /// NEHotspotConfigurationError.userDenied indicates the user refuses to accept the new configuration"), otherwise
    /// the stream waits for the computer on that network
    private func join(ssid: String, password: String?, channel: Int, address: String) {
#if !os(macOS)
        let configuration = password.map { NEHotspotConfiguration(ssid: ssid, passphrase: $0, isWEP: false) }
            ?? NEHotspotConfiguration(ssid: ssid)
        // not joinOnce: the cast runs in Flat Headset, so the network must outlive this app's time in the foreground
        configuration.joinOnce = false
        let thisCast = cast
        NEHotspotConfigurationManager.shared.apply(configuration) { [weak self] error in
            let nsError = error as NSError?
            let code = nsError.flatMap {
                $0.domain == NEHotspotConfigurationErrorDomain ? NEHotspotConfigurationError(rawValue: $0.code) : nil
            }
            let saved: HotspotNegotiation.Saved = nsError == nil ? .applied
                : code == .alreadyAssociated ? .alreadyThere
                : code == .userDenied ? .refused : .failed
            if saved == .failed, let nsError {
                NSLog("hotspot: the computer's network was not saved: %@", nsError.localizedDescription)
            }
            DispatchQueue.main.async {
                guard let self, thisCast == self.cast else { return }
                if HotspotNegotiation.saveTaken(saved) {
                    self.reach(address)
                } else {
                    self.tell(.notSaved(channel: channel))
                }
            }
        }
#else
        reach(address)
#endif
    }

    /// The stream goes to the computer once it answers at its address on the new link. Apple: "joining a Wi-Fi network
    /// doesn't guarantee that the network is fully operational ... If you plan to connect to a service on that
    /// network, use an API that waits for connectivity" (NWConnection). KDE Connect's port, tried each second for
    /// `HotspotNegotiation.linkWait`, as the Android app does; then the person is told
    private func reach(_ address: String) {
#if !os(macOS)
        guard !address.isEmpty, let port = NWEndpoint.Port(rawValue: HotspotNegotiation.kdeConnectPort) else {
            tell(.notReached)
            return
        }
        let thisCast = cast
        let deadline = Date().addingTimeInterval(HotspotNegotiation.linkWait)
        func attempt() {
            guard thisCast == self.cast else { return }
            let connection = NWConnection(host: NWEndpoint.Host(address), port: port, using: .tcp)
            var done = false
            func finish(_ reached: Bool) {
                guard !done else { return }
                done = true
                connection.cancel()
                guard thisCast == self.cast else { return }
                if reached {
                    self.tell(.reached(address: address))
                } else if Date() < deadline {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { attempt() }
                } else {
                    self.tell(.notReached)
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting: finish(false)
                default: break
                }
            }
            connection.start(queue: .main)
            // one try lasts at most 2 s
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { finish(false) }
        }
        attempt()
#else
        tell(.reached(address: address))
#endif
    }

    private func send(_ body: [String: Any]) {
        guard let device = controlDevice, device.isPaired(), device.isReachable() else { return }
        let packet = NetworkPacket(type: NetworkPacket.`Type`(rawValue: HotspotNegotiation.requestType))
        packet._Body = NSMutableDictionary(dictionary: body)
        device.send(packet, tag: Int(PACKET_TAG_NORMAL))
    }
}
