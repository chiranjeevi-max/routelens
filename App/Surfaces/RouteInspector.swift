import RouteLensCore
import RouteLensPresentation
import SwiftUI

struct RouteInspector: View {
    let route: RouteEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            InspectorSection("Path") {
                DetailGrid(items: [
                    .init("Family", route.family == .v4 ? "IPv4" : "IPv6", mono: true),
                    .init("Destination", route.destinationText, mono: true),
                    .init("Gateway", route.gatewayText, mono: true),
                    .init("Interface", route.interfaceText, mono: false),
                    .init("Prefix", route.prefixLength.map { "/\($0)" } ?? "—", mono: true),
                    .init("Metric", route.hopCount.map { String($0) } ?? "—", mono: true),
                    .init("MTU", route.mtu.map { String($0) } ?? "—", mono: true),
                    .init("Refs", "\(route.refCount)", mono: true),
                    .init("Expires", Format.expiry(route.expireAt), mono: false),
                    .init("Raw Flags", "0x\(String(UInt32(bitPattern: route.rawFlags), radix: 16))", mono: true)
                ])
            }

            InspectorSection("Flags") {
                FlagChips(names: route.flags.decodedNames, rawValue: UInt32(bitPattern: route.rawFlags))
            }

            if let cidr = route.cidr {
                InspectorSection("CIDR Math") {
                    DetailGrid(items: [
                        .init("Network", cidr.networkAddress.description, mono: true),
                        .init("Subnet Mask", cidr.subnetMask.description, mono: true),
                        .init("Last Address", cidr.lastAddress.description, mono: true),
                        .init("Broadcast", cidr.broadcastAddress?.description ?? "—", mono: true),
                        .init("Usable", cidr.hostRange.map { "\($0.first) – \($0.last)" } ?? "—", mono: true),
                        .init("Addresses", cidr.addressCountText, mono: true)
                    ])
                }
            }

            InspectorCopyActions()
        }
    }
}
