import Darwin
import Foundation

/// Decodes the variable-length route messages returned by `sysctl` into
/// `RouteEntry` and `NeighborEntry` values. `RouteMessage` owns framing and
/// the 4-byte inter-record padding; the sysctl dump is expected to be
/// self-contained, so a trailing partial frame is an error here, whereas the
/// live socket retains it for the next read.
public enum KernelRouteParser {
    static let routeHeaderSize = MemoryLayout<rt_msghdr2>.size
    static let neighborHeaderSize = MemoryLayout<rt_msghdr>.size

    public static func parseRouteDump(
        _ span: RawSpan,
        interfaceNames: [UInt16: String] = [:]
    ) throws -> [RouteEntry] {
        var routes: [RouteEntry] = []
        var seen: Set<RouteEntry.ID> = []
        // The dump can repeat a display identity with different volatile
        // metrics. This ID is a UI key, not a kernel uniqueness guarantee;
        // keep the first occurrence and let the UI show the resulting row.
        let consumed = try RouteMessage.walk(span) { message in
            guard message.type == UInt8(RTM_GET2)
                || message.type == UInt8(RTM_ADD)
                || message.type == UInt8(RTM_CHANGE) else { return }
            guard message.length >= routeHeaderSize else {
                throw RouteLensError.malformedKernelBuffer(offset: message.offset)
            }
            let header = span.unsafeLoadUnaligned(fromByteOffset: message.offset, as: rt_msghdr2.self)
            if let route = try decodeRoute(
                span,
                message: message,
                header: header,
                interfaceNames: interfaceNames
            ), seen.insert(route.id).inserted {
                routes.append(route)
            }
        }
        guard consumed == span.byteCount else {
            throw RouteLensError.malformedKernelBuffer(offset: consumed)
        }
        return routes
    }

    public static func parseNeighborDump(
        _ span: RawSpan,
        interfaceNames: [UInt16: String] = [:],
        now: Date = Date()
    ) throws -> [NeighborEntry] {
        var neighbors: [NeighborEntry] = []
        var seen: Set<NeighborEntry.ID> = []
        let consumed = try RouteMessage.walk(span) { message in
            guard message.type == UInt8(RTM_GET)
                || message.type == UInt8(RTM_ADD)
                || message.type == UInt8(RTM_CHANGE) else { return }
            guard message.length >= neighborHeaderSize else {
                throw RouteLensError.malformedKernelBuffer(offset: message.offset)
            }
            let header = span.unsafeLoadUnaligned(fromByteOffset: message.offset, as: rt_msghdr.self)
            if let neighbor = try decodeNeighbor(
                span,
                message: message,
                header: header,
                interfaceNames: interfaceNames,
                now: now
            ), seen.insert(neighbor.id).inserted {
                neighbors.append(neighbor)
            }
        }
        guard consumed == span.byteCount else {
            throw RouteLensError.malformedKernelBuffer(offset: consumed)
        }
        return neighbors
    }

    // MARK: - Route decoding

    private static func decodeRoute(
        _ span: RawSpan,
        message: RouteMessage.Header,
        header: rt_msghdr2,
        interfaceNames: [UInt16: String]
    ) throws -> RouteEntry? {
        var destination: IPAddress?
        var gateway: IPAddress?
        var gatewayLinkName: String?
        var netmask: IPAddress?

        try RouteMessage.addresses(
            in: span,
            message: message,
            mask: header.rtm_addrs,
            start: message.offset + routeHeaderSize
        ) { address in
            switch address.field {
            case 0:
                destination = RouteMessage.decodeIPAddress(span, at: address.offset, length: address.length)
            case 1:
                if let value = RouteMessage.decodeIPAddress(span, at: address.offset, length: address.length) {
                    gateway = value
                } else if let link = RouteMessage.decodeLinkAddress(span, at: address.offset, length: address.length) {
                    gatewayLinkName = link.name
                }
            case 2, 3:
                if netmask == nil {
                    if address.length == 0 {
                        netmask = IPAddress.any(destination?.family ?? .v4)
                    } else {
                        netmask = RouteMessage.decodeNetmask(
                            span,
                            at: address.offset,
                            length: address.length,
                            family: destination?.family
                        )
                    }
                }
            case 4:
                if gatewayLinkName == nil,
                   let link = RouteMessage.decodeLinkAddress(span, at: address.offset, length: address.length),
                   !link.name.isEmpty {
                    gatewayLinkName = link.name
                }
            default:
                break
            }
        }

        guard let destination else { return nil }
        let prefixLength = RouteMessage.resolvePrefixLength(
            netmask: netmask,
            flags: header.rtm_flags,
            family: destination.family
        )
        let interfaceName = interfaceNames[header.rtm_index] ?? gatewayLinkName
        let flags = RouteFlags(rawValue: UInt32(bitPattern: header.rtm_flags))
        let expireAt = header.rtm_rmx.rmx_expire > 0
            ? Date(timeIntervalSince1970: TimeInterval(header.rtm_rmx.rmx_expire))
            : nil
        let mtu = header.rtm_inits & UInt32(RTV_MTU) != 0 && header.rtm_rmx.rmx_mtu > 0
            ? header.rtm_rmx.rmx_mtu
            : nil
        let hopCount = header.rtm_inits & UInt32(RTV_HOPCOUNT) != 0 && header.rtm_rmx.rmx_hopcount > 0
            ? header.rtm_rmx.rmx_hopcount
            : nil
        let packets = header.rtm_rmx.rmx_pksent > 0 ? header.rtm_rmx.rmx_pksent : nil
        let isDefault = prefixLength == 0 && destination.isUnspecified

        return RouteEntry(
            family: destination.family,
            destination: destination,
            gateway: gateway,
            netmask: netmask,
            prefixLength: prefixLength,
            interfaceIndex: header.rtm_index,
            interfaceName: interfaceName,
            flags: flags,
            refCount: header.rtm_refcnt,
            expireAt: expireAt,
            mtu: mtu,
            hopCount: hopCount,
            packetsSent: packets,
            isDefault: isDefault
        )
    }

    // MARK: - Neighbor decoding

    private static func decodeNeighbor(
        _ span: RawSpan,
        message: RouteMessage.Header,
        header: rt_msghdr,
        interfaceNames: [UInt16: String],
        now: Date
    ) throws -> NeighborEntry? {
        var address: IPAddress?
        var linkAddress: String?
        var linkAddressHidden = false
        var linkName: String?
        var linkIndex: UInt16?

        try RouteMessage.addresses(
            in: span,
            message: message,
            mask: header.rtm_addrs,
            start: message.offset + neighborHeaderSize
        ) { record in
            guard record.length > 0 else { return }
            if record.field == 0 {
                address = RouteMessage.decodeIPAddress(span, at: record.offset, length: record.length)
            } else if record.field == 1,
                      let link = RouteMessage.decodeLinkAddress(span, at: record.offset, length: record.length) {
                // macOS redacts link-layer addresses to this sentinel for
                // unentitled processes. Do not present it as a real MAC.
                if link.mac == "02:00:00:00:00:00" {
                    linkAddress = nil
                    linkAddressHidden = true
                } else {
                    linkAddress = link.mac
                }
                linkName = link.name
                if link.index != 0 {
                    linkIndex = link.index
                }
            }
        }

        guard let address else { return nil }
        let flags = RouteFlags(rawValue: UInt32(bitPattern: header.rtm_flags))
        guard flags.contains(.linkInfo) || linkAddress != nil else { return nil }

        let expireAt = header.rtm_rmx.rmx_expire > 0
            ? Date(timeIntervalSince1970: TimeInterval(header.rtm_rmx.rmx_expire))
            : nil
        let state: NeighborEntry.State
        if flags.contains(.static) {
            state = .permanent
        } else if let expireAt {
            state = expireAt > now ? .reachable : .stale
        } else if linkAddress == nil {
            state = .incomplete
        } else {
            state = .reachable
        }

        let interfaceIndex = linkIndex ?? header.rtm_index
        let interfaceName: String?
        if let linkName, !linkName.isEmpty {
            interfaceName = linkName
        } else {
            interfaceName = interfaceNames[interfaceIndex] ?? interfaceNames[header.rtm_index]
        }

        return NeighborEntry(
            address: address,
            interfaceIndex: interfaceIndex,
            interfaceName: interfaceName,
            linkLayerAddress: linkAddress,
            linkLayerAddressHidden: linkAddressHidden,
            flags: flags,
            state: state,
            expireAt: expireAt,
            isRouter: flags.contains(.router)
        )
    }
}
