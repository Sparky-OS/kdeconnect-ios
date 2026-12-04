// SPDX-License-Identifier: GPL-3.0-only
#if !os(macOS)
import SwiftUI

struct VirtualMonitorView: View {
    @ObservedObject var plugin: VirtualMonitor
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var missingReceiver = false
    /// the link the computer negotiated for this cast (row 1016): its sentence while the link is made
    @State private var linkSays: String?
    @State private var casting = false

    private var hotspot: Hotspot? { plugin.controlDevice?._plugins[.hotspot] as? Hotspot }

    private func openReceiver() {
        // A fixed launch command only. No peer identity, pin, password or session is exported.
        openURL(URL(string: "flatheadset://catch")!) { accepted in
            missingReceiver = !accepted
            casting = accepted
        }
    }

    private func say(_ key: String) -> String { NSLocalizedString(key, tableName: "VirtualMonitor", comment: "") }

    /// Catch asks the computer for its link first, when it can negotiate one; the receiver opens once the computer
    /// answers on that link (on the computer's hotspot or the cable, at its address)
    private func catchWithLink() {
        guard let hotspot else { openReceiver(); return }
        linkSays = say("hs_asking")
        hotspot.requestLink { action in
            switch action {
            case .stayShared, .reached:
                linkSays = nil
                openReceiver()
            case let .join(_, _, channel, _):
                // iOS asks the person once; the receiver opens when the computer answers on its hotspot
                linkSays = String(format: say("hs_saving"), channel)
            case let .cableUp(_, says):
                linkSays = says
            case let .cable(says):
                linkSays = says + " " + say("hs_cable")
            case let .cableAbsent(says), let .noPath(says), let .failed(says):
                linkSays = says
            case let .notSaved(channel):
                linkSays = String(format: say("hs_not_saved"), channel, say("vm_catch"))
            case .notReached:
                linkSays = String(format: say("hs_not_reached"), say("vm_catch"))
            case .stopped:
                linkSays = nil
            }
        }
    }

    private var statusKey: LocalizedStringKey {
        switch plugin.availability {
        case .available: return "vm_ready"
        case .unavailable: return "vm_unavailable"
        case .untrusted: return "vm_untrusted"
        case .invalid: return "vm_invalid"
        case .timedOut: return "vm_timeout"
        default: return "vm_waiting"
        }
    }
    var body: some View {
        Section {
            Text(statusKey, tableName: "VirtualMonitor")
            Text("vm_shared_pairing", tableName: "VirtualMonitor").font(.footnote)
            Button { plugin.refresh() } label: { Text("vm_refresh", tableName: "VirtualMonitor") }
            if let linkSays { Text(linkSays).font(.footnote) }
            Button {
                guard plugin.canOpenReceiver() else { plugin.suspend(); return }
                catchWithLink()
            } label: { Text("vm_catch", tableName: "VirtualMonitor") }
            .disabled(plugin.availability != .available)
        } header: { Text("vm_title", tableName: "VirtualMonitor") }
        .onAppear { plugin.refresh() }
        .onDisappear { plugin.suspend() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                // back from Flat Headset: the cast has ended, and the computer is told (its hotspot stops)
                if casting { casting = false; hotspot?.stopLink(); linkSays = nil }
                plugin.refresh()
            } else { plugin.suspend() }
        }
        .alert(Text("vm_title", tableName: "VirtualMonitor"), isPresented: $missingReceiver) {
            Button(role: .cancel) {} label: { Text("vm_back", tableName: "VirtualMonitor") }
        } message: { Text("vm_missing", tableName: "VirtualMonitor") }
    }
}
#endif
