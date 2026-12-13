import Darwin
import Foundation

/// Decodes one drained batch of `PF_ROUTE` messages. The socket lifecycle stays
/// in `RouteEventMonitor`; this value is exercised directly by fixtures.
struct RouteEventDecoder {
    struct Result {
        let events: [RouteEvent]
        let consumed: Int
    }

    func decode(
        _ span: RawSpan,
        wallClock: Date,
        monotonic: UInt64,
        interfaceName: (UInt16) -> String?,
        nextID: () -> RouteEvent.ID
    ) throws -> Result {
        var events: [RouteEvent] = []
        let consumed = try RouteMessage.walk(span) { message in
            if let event = try decode(
                message,
                span: span,
                wallClock: wallClock,
                monotonic: monotonic,
                interfaceName: interfaceName,
                nextID: nextID
            ) {
                events.append(event)
            }
        }
        return Result(events: events, consumed: consumed)
    }

    private func decode(
        _ message: RouteMessage.Header,
        span: RawSpan,
        wallClock: Date,
        monotonic: UInt64,
        interfaceName: (UInt16) -> String?,
        nextID: () -> RouteEvent.ID
    ) throws -> RouteEvent? {
        let rawType = message.type
        let kind = Self.kind(for: rawType)
        var interfaceIndex: UInt16 = 0
        var flagsValue: Int32 = 0
        var addrs: Int32 = 0
        var addressOffset = 0
        var eventFlags: RouteEvent.EventFlags = .route([])

        switch rawType {
        case UInt8(RTM_ADD), UInt8(RTM_DELETE), UInt8(RTM_CHANGE), UInt8(RTM_GET), UInt8(RTM_GET2),
             UInt8(RTM_REDIRECT), UInt8(RTM_MISS), UInt8(RTM_LOSING), UInt8(RTM_RESOLVE):
            let headerSize = MemoryLayout<rt_msghdr>.size
            guard message.length >= headerSize else {
                throw RouteLensError.malformedKernelBuffer(offset: message.offset)
            }
            let header = span.unsafeLoadUnaligned(fromByteOffset: message.offset, as: rt_msghdr.self)
            interfaceIndex = header.rtm_index
            flagsValue = header.rtm_flags
            addrs = header.rtm_addrs
            addressOffset = message.offset + headerSize
            eventFlags = .route(RouteFlags(rawValue: UInt32(bitPattern: flagsValue)))

        case UInt8(RTM_IFINFO):
            let headerSize = MemoryLayout<if_msghdr>.size
            guard message.length >= headerSize else {
                throw RouteLensError.malformedKernelBuffer(offset: message.offset)
            }
            let header = span.unsafeLoadUnaligned(fromByteOffset: message.offset, as: if_msghdr.self)
            flagsValue = header.ifm_flags
            interfaceIndex = header.ifm_index
            // Interface statistics follow the fixed header; they are not
            // sockaddrs, so address decoding is skipped for this message.
            addressOffset = 0
            eventFlags = .interface(InterfaceFlags(rawValue: UInt32(bitPattern: flagsValue)))

        case UInt8(RTM_NEWADDR), UInt8(RTM_DELADDR):
            let headerSize = MemoryLayout<ifa_msghdr>.size
            guard message.length >= headerSize else {
                throw RouteLensError.malformedKernelBuffer(offset: message.offset)
            }
            let header = span.unsafeLoadUnaligned(fromByteOffset: message.offset, as: ifa_msghdr.self)
            flagsValue = header.ifam_flags
            interfaceIndex = header.ifam_index
            addrs = header.ifam_addrs
            addressOffset = message.offset + headerSize
            eventFlags = .address(UInt32(bitPattern: flagsValue))

        case UInt8(RTM_NEWMADDR), UInt8(RTM_DELMADDR):
            // ifma_msghdr is 16 bytes; ifa_msghdr is 20 and has different fields.
            let headerSize = MemoryLayout<ifma_msghdr>.size
            guard message.length >= headerSize else {
                throw RouteLensError.malformedKernelBuffer(offset: message.offset)
            }
            let header = span.unsafeLoadUnaligned(fromByteOffset: message.offset, as: ifma_msghdr.self)
            flagsValue = header.ifmam_flags
            interfaceIndex = header.ifmam_index
            addrs = header.ifmam_addrs
            addressOffset = message.offset + headerSize
            eventFlags = .address(UInt32(bitPattern: flagsValue))

        default:
            return nil
        }

        var destination: IPAddress?
        var gateway: IPAddress?

        if addressOffset > 0, addressOffset <= message.end {
            try RouteMessage.addresses(
                in: span,
                message: message,
                mask: addrs,
                start: addressOffset
            ) { address in
                guard address.length > 0 else { return }
                if address.field == 0 {
                    destination = RouteMessage.decodeIPAddress(span, at: address.offset, length: address.length)
                } else if address.field == 1 {
                    gateway = RouteMessage.decodeIPAddress(span, at: address.offset, length: address.length)
                } else if address.field == 5, destination == nil {
                    destination = RouteMessage.decodeIPAddress(span, at: address.offset, length: address.length)
                }
            }
        }

        let retainedLength = min(message.length, 256)
        var rawMessage: [UInt8] = []
        rawMessage.reserveCapacity(retainedLength)
        for index in 0..<retainedLength {
            rawMessage.append(span.unsafeLoadUnaligned(fromByteOffset: message.offset + index, as: UInt8.self))
        }

        return RouteEvent(
            id: nextID(),
            kind: kind,
            rawType: rawType,
            timestamp: wallClock,
            monotonicNanos: monotonic,
            interfaceIndex: interfaceIndex,
            interfaceName: interfaceName(interfaceIndex),
            destination: destination,
            gateway: gateway,
            eventFlags: eventFlags,
            messageLength: UInt16(clamping: message.length),
            rawMessage: rawMessage
        )
    }

    private static func kind(for type: UInt8) -> RouteEvent.Kind {
        switch type {
        case UInt8(RTM_ADD): .add
        case UInt8(RTM_DELETE): .delete
        case UInt8(RTM_CHANGE): .change
        case UInt8(RTM_IFINFO): .interfaceInfo
        case UInt8(RTM_NEWADDR): .addressAdd
        case UInt8(RTM_DELADDR): .addressDelete
        case UInt8(RTM_REDIRECT): .redirect
        case UInt8(RTM_MISS): .miss
        default: .other
        }
    }
}
