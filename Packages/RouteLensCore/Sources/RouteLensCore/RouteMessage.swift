import Darwin
import Foundation

/// The variable-length message stream shared by the routing sysctl dump and the
/// live `PF_ROUTE` socket. The frame walk, sockaddr alignment, and address
/// decoding live here; callers only choose which message types they care about.
enum RouteMessage {
    struct Header {
        let offset: Int
        let length: Int
        let type: UInt8

        var end: Int { offset + length }
    }

    struct Address {
        let field: Int
        let offset: Int
        let length: Int
    }

    /// Walks the packed message stream and returns the number of bytes consumed.
    /// A trailing partial message is left unconsumed so a socket reader can
    /// prepend it to the next read; a frame shorter than four bytes is
    /// corruption and throws.
    static func walk(_ span: RawSpan, _ body: (Header) throws -> Void) throws -> Int {
        var offset = 0
        while offset < span.byteCount {
            guard offset + 4 <= span.byteCount else { break }
            let length = Int(span.unsafeLoadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard length >= 4 else {
                throw RouteLensError.malformedKernelBuffer(offset: offset)
            }
            guard offset + length <= span.byteCount else { break }
            let type = span.unsafeLoadUnaligned(fromByteOffset: offset + 3, as: UInt8.self)
            try body(Header(offset: offset, length: length, type: type))
            offset += length
        }
        return offset
    }

    /// Visits the present sockaddr records in ascending `RTA_*` bit order. A
    /// zero-length record still occupies four bytes; a record that would run
    /// past the message is corruption and throws.
    static func addresses(
        in span: RawSpan,
        message: Header,
        mask: Int32,
        start: Int,
        _ body: (Address) -> Void
    ) throws {
        var cursor = start
        for field in 0..<8 {
            let bit = Int32(1) << Int32(field)
            guard mask & bit != 0 else { continue }
            guard cursor + 4 <= message.end else {
                throw RouteLensError.malformedKernelBuffer(offset: cursor)
            }
            let length = Int(span.unsafeLoadUnaligned(fromByteOffset: cursor, as: UInt8.self))
            let stride = max(4, (length + 3) & ~3)
            guard cursor + stride <= message.end else {
                throw RouteLensError.malformedKernelBuffer(offset: cursor)
            }
            body(Address(field: field, offset: cursor, length: length))
            cursor += stride
        }
    }

    static func decodeIPAddress(_ span: RawSpan, at offset: Int, length: Int) -> IPAddress? {
        guard length >= 2 else { return nil }
        let family = span.unsafeLoadUnaligned(fromByteOffset: offset + 1, as: UInt8.self)

        switch family {
        case UInt8(AF_INET):
            guard length >= 8 else { return nil }
            let networkOrder = span.unsafeLoadUnaligned(fromByteOffset: offset + 4, as: UInt32.self)
            return IPAddress(v4: networkOrder)

        case UInt8(AF_INET6):
            guard length >= 28 else { return nil }
            var storage = InlineArray<16, UInt8>(repeating: 0)
            for index in 0..<16 {
                storage[index] = span.unsafeLoadUnaligned(fromByteOffset: offset + 8 + index, as: UInt8.self)
            }
            var address = in6_addr()
            withUnsafeMutableBytes(of: &address) { raw in
                withUnsafeBytes(of: storage) { source in
                    raw.copyBytes(from: source)
                }
            }
            let explicitScope = span.unsafeLoadUnaligned(fromByteOffset: offset + 24, as: UInt32.self)
            return IPAddress(v6: address, scopeID: explicitScope)

        default:
            return nil
        }
    }

    static func decodeNetmask(_ span: RawSpan, at offset: Int, length: Int, family: IPAddress.Family?) -> IPAddress? {
        guard length >= 2 else { return nil }
        let addressFamily = span.unsafeLoadUnaligned(fromByteOffset: offset + 1, as: UInt8.self)

        if addressFamily == UInt8(AF_INET6), length >= 24 {
            var storage = InlineArray<16, UInt8>(repeating: 0)
            for index in 0..<16 {
                storage[index] = span.unsafeLoadUnaligned(fromByteOffset: offset + 8 + index, as: UInt8.self)
            }
            return IPAddress(family: .v6, bytes: storage)
        }

        if addressFamily == UInt8(AF_INET), length >= 8 {
            let networkOrder = span.unsafeLoadUnaligned(fromByteOffset: offset + 4, as: UInt32.self)
            return IPAddress(v4: networkOrder)
        }

        // Legacy route messages carry a raw mask beginning after the sockaddr
        // header, with `sa_family` set to AF_UNSPEC. The mask width is inferred
        // from the route family.
        let maskFamily = family ?? (length > 8 ? .v6 : .v4)
        let limit = maskFamily == .v4 ? 4 : 16
        var storage = InlineArray<16, UInt8>(repeating: 0)
        let available = min(limit, max(0, length - 4))
        for index in 0..<available {
            storage[index] = span.unsafeLoadUnaligned(fromByteOffset: offset + 4 + index, as: UInt8.self)
        }
        return IPAddress(family: maskFamily, bytes: storage)
    }

    static func decodeLinkAddress(_ span: RawSpan, at offset: Int, length: Int) -> (name: String, mac: String?, index: UInt16)? {
        guard length >= 8 else { return nil }
        let index = span.unsafeLoadUnaligned(fromByteOffset: offset + 2, as: UInt16.self)
        let nameLength = Int(span.unsafeLoadUnaligned(fromByteOffset: offset + 5, as: UInt8.self))
        let addressLength = Int(span.unsafeLoadUnaligned(fromByteOffset: offset + 6, as: UInt8.self))
        guard nameLength <= 64, addressLength <= 32, 8 + nameLength + addressLength <= length else {
            return nil
        }

        var name = ""
        if nameLength > 0 {
            var characters: [UInt8] = []
            characters.reserveCapacity(nameLength)
            for index in 0..<nameLength {
                characters.append(span.unsafeLoadUnaligned(fromByteOffset: offset + 8 + index, as: UInt8.self))
            }
            name = String(decoding: characters, as: UTF8.self)
        }

        var mac: String?
        if addressLength > 0 {
            var octets: [UInt8] = []
            octets.reserveCapacity(addressLength)
            for index in 0..<addressLength {
                octets.append(span.unsafeLoadUnaligned(fromByteOffset: offset + 8 + nameLength + index, as: UInt8.self))
            }
            mac = HexText.colonHex(octets)
        }

        return (name, mac, index)
    }

    static func resolvePrefixLength(netmask: IPAddress?, flags: Int32, family: IPAddress.Family) -> Int? {
        if let netmask, let prefix = CIDR.prefixLength(fromMask: netmask) {
            return prefix
        }
        if flags & Int32(RTF_HOST) != 0 {
            return family == .v4 ? 32 : 128
        }
        return nil
    }
}
