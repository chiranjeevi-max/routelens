import Darwin
import Foundation

// Generates the deterministic binary fixtures used by KernelRouteParserTests.
// Run from the repository root:
//   swift Tools/generate-fixtures.swift
// The generated files are committed so the test suite never depends on the
// host's live routing table.

func append<T>(_ value: T, to data: inout Data) {
    withUnsafeBytes(of: value) { raw in
        data.append(contentsOf: raw)
    }
}

func appendBytes(_ bytes: [UInt8], to data: inout Data) {
    data.append(contentsOf: bytes)
}

func finalize(_ data: inout Data) {
    let length = UInt16(data.count)
    withUnsafeBytes(of: length) { raw in
        data.replaceSubrange(0..<2, with: raw)
    }
}

func ipv4(_ text: String) -> UInt32 {
    var address = in_addr()
    _ = text.withCString { inet_pton(AF_INET, $0, &address) }
    return address.s_addr
}

func ipv6(_ text: String, scope: UInt32 = 0, embeddedScope: UInt16? = nil) -> [UInt8] {
    var address = in6_addr()
    _ = text.withCString { inet_pton(AF_INET6, $0, &address) }
    var bytes = [UInt8](repeating: 0, count: 16)
    withUnsafeBytes(of: address) { raw in
        for index in 0..<16 { bytes[index] = raw[index] }
    }
    if let embeddedScope {
        bytes[2] = UInt8(embeddedScope >> 8)
        bytes[3] = UInt8(embeddedScope & 0xFF)
    }
    var sockaddr = [UInt8](repeating: 0, count: 28)
    sockaddr[0] = 28
    sockaddr[1] = UInt8(AF_INET6)
    for index in 0..<16 { sockaddr[8 + index] = bytes[index] }
    var scopeValue = scope
    withUnsafeBytes(of: &scopeValue) { raw in
        for index in 0..<4 { sockaddr[24 + index] = raw[index] }
    }
    return sockaddr
}

func ipv4Sockaddr(_ text: String) -> [UInt8] {
    var sockaddr = [UInt8](repeating: 0, count: 16)
    sockaddr[0] = 16
    sockaddr[1] = UInt8(AF_INET)
    var value = ipv4(text)
    withUnsafeBytes(of: &value) { raw in
        for index in 0..<4 { sockaddr[4 + index] = raw[index] }
    }
    return sockaddr
}

func rawNetmask(_ bytes: [UInt8]) -> [UInt8] {
    var sockaddr = [UInt8](repeating: 0, count: max(4, (bytes.count + 4 + 3) & ~3))
    sockaddr[0] = UInt8(bytes.count + 4)
    sockaddr[1] = UInt8(AF_UNSPEC)
    for (index, byte) in bytes.enumerated() { sockaddr[4 + index] = byte }
    return sockaddr
}

func linkSockaddr(index: UInt16, name: String, mac: [UInt8]) -> [UInt8] {
    let nameBytes = Array(name.utf8)
    let total = 8 + nameBytes.count + mac.count
    var sockaddr = [UInt8](repeating: 0, count: (total + 3) & ~3)
    sockaddr[0] = UInt8(total)
    sockaddr[1] = UInt8(AF_LINK)
    sockaddr[2] = UInt8(index & 0xFF)
    sockaddr[3] = UInt8(index >> 8)
    sockaddr[4] = 6
    sockaddr[5] = UInt8(nameBytes.count)
    sockaddr[6] = UInt8(mac.count)
    for (offset, byte) in nameBytes.enumerated() { sockaddr[8 + offset] = byte }
    for (offset, byte) in mac.enumerated() { sockaddr[8 + nameBytes.count + offset] = byte }
    return sockaddr
}

func routeHeader(
    type: UInt8,
    index: UInt16,
    flags: Int32,
    addresses: Int32,
    refCount: Int32 = 1,
    expire: Int32 = 0
) -> rt_msghdr2 {
    var header = rt_msghdr2()
    header.rtm_msglen = 0
    header.rtm_version = UInt8(RTM_VERSION)
    header.rtm_type = type
    header.rtm_index = index
    header.rtm_flags = flags
    header.rtm_addrs = addresses
    header.rtm_refcnt = refCount
    header.rtm_inits = 0
    header.rtm_rmx.rmx_expire = expire
    return header
}

func makeRouteMessage(
    type: UInt8,
    index: UInt16,
    flags: Int32,
    destination: [UInt8],
    gateway: [UInt8]?,
    netmask: [UInt8]?,
    legacyHeader: Bool = false
) -> Data {
    var data = Data()
    if legacyHeader {
        var header = rt_msghdr()
        header.rtm_msglen = 0
        header.rtm_version = UInt8(RTM_VERSION)
        header.rtm_type = type
        header.rtm_index = index
        header.rtm_flags = flags
        header.rtm_addrs = RTA_DST | (gateway == nil ? 0 : RTA_GATEWAY)
        header.rtm_rmx.rmx_expire = 0
        append(header, to: &data)
    } else {
        var addressMask: Int32 = RTA_DST
        if gateway != nil { addressMask |= RTA_GATEWAY }
        if netmask != nil { addressMask |= RTA_NETMASK }
        let header = routeHeader(
            type: type,
            index: index,
            flags: flags,
            addresses: addressMask
        )
        append(header, to: &data)
    }

    appendBytes(destination, to: &data)
    if let gateway { appendBytes(gateway, to: &data) }
    if let netmask { appendBytes(netmask, to: &data) }

    finalize(&data)
    return data
}

let outputDirectory = URL(fileURLWithPath: "Packages/RouteLensCore/Tests/RouteLensCoreTests/Fixtures")
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let defaultRoute = makeRouteMessage(
    type: UInt8(RTM_GET2),
    index: 15,
    flags: 0x4001_0803,
    destination: ipv4Sockaddr("0.0.0.0"),
    gateway: ipv4Sockaddr("192.168.1.1"),
    netmask: [0, 0, 0, 0]
)
try defaultRoute.write(to: outputDirectory.appendingPathComponent("ipv4_default_route.bin"))

let ipv6Route = makeRouteMessage(
    type: UInt8(RTM_GET2),
    index: 15,
    flags: 0x4001_0803,
    destination: ipv6("fe80::1", scope: 4),
    gateway: linkSockaddr(index: 15, name: "en0", mac: [0x3C, 0x22, 0xFB, 0xAA, 0xBB, 0xCC]),
    netmask: ipv6("ffff:ffff:ffff:ffff::")
)
try ipv6Route.write(to: outputDirectory.appendingPathComponent("ipv6_linklocal.bin"))

let kameRoute = makeRouteMessage(
    type: UInt8(RTM_GET2),
    index: 15,
    flags: 0x4001_0803,
    destination: ipv6("fe80::1", embeddedScope: 4),
    gateway: linkSockaddr(index: 15, name: "en0", mac: [0x3C, 0x22, 0xFB, 0xAA, 0xBB, 0xCC]),
    netmask: ipv6("ffff:ffff:ffff:ffff::")
)
try kameRoute.write(to: outputDirectory.appendingPathComponent("ipv6_kame_scope.bin"))

let alignedRoute = makeRouteMessage(
    type: UInt8(RTM_GET2),
    index: 12,
    flags: 0x0000_0803,
    destination: ipv4Sockaddr("10.1.0.0"),
    gateway: ipv4Sockaddr("192.168.50.1"),
    netmask: rawNetmask([0xFF])
)
try alignedRoute.write(to: outputDirectory.appendingPathComponent("misaligned_padding.bin"))

let neighborRoute = makeRouteMessage(
    type: UInt8(RTM_GET),
    index: 1,
    flags: 0x0000_0403,
    destination: ipv4Sockaddr("192.168.1.20"),
    gateway: linkSockaddr(index: 15, name: "en0", mac: [0x3C, 0x22, 0xFB, 0xAA, 0xBB, 0xCC]),
    netmask: nil,
    legacyHeader: true
)
try neighborRoute.write(to: outputDirectory.appendingPathComponent("neighbor_af_link.bin"))

let eventRoute = makeRouteMessage(
    type: UInt8(RTM_ADD),
    index: 15,
    flags: 0x0000_0803,
    destination: ipv4Sockaddr("10.20.0.0"),
    gateway: ipv4Sockaddr("192.168.1.1"),
    netmask: nil,
    legacyHeader: true
)
try eventRoute.write(to: outputDirectory.appendingPathComponent("rtm_add_event.bin"))

print("Wrote fixtures to \(outputDirectory.path)")
