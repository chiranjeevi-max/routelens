import Darwin
import Foundation
import RouteLensCore
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

private func loadFixture(_ name: String) throws -> [UInt8] {
    guard let url = Bundle.module.url(forResource: name, withExtension: "bin", subdirectory: "Fixtures") else {
        Issue.record("Missing fixture \(name).bin")
        return []
    }
    return try Array(Data(contentsOf: url))
}

private func parseRoutes(_ name: String, names: [UInt16: String] = [15: "en0"]) throws -> [RouteEntry] {
    let bytes = try loadFixture(name)
    return try bytes.withUnsafeBytes { raw in
        try KernelRouteParser.parseRouteDump(
            RawSpan(_unsafeBytes: raw),
            interfaceNames: names
        )
    }
}

@Test func ipv4DefaultRoute() throws {
    let routes = try parseRoutes("ipv4_default_route")
    #expect(routes.count == 1)
    let route = try #require(routes.first)
    #expect(route.family == .v4)
    #expect(route.destination.description == "0.0.0.0")
    #expect(route.prefixLength == 0)
    #expect(route.gateway?.description == "192.168.1.1")
    #expect(route.interfaceName == "en0")
    #expect(route.isDefault)
    #expect(route.flags.contains(.up))
    #expect(route.flags.contains(.gateway))
    #expect(route.flags.contains(.static))
    #expect(route.destinationText == "0.0.0.0/0")
}

@Test func ipv6LinkLocalExplicitScope() throws {
    let routes = try parseRoutes("ipv6_linklocal")
    let route = try #require(routes.first)
    #expect(route.family == .v6)
    #expect(route.destination.description == "fe80::1%4")
    #expect(route.destination.effectiveScopeID == 4)
    #expect(route.prefixLength == 64)
    #expect(route.gateway == nil)
    #expect(route.interfaceName == "en0")
}

@Test func ipv6LinkLocalEmbeddedKAMEScope() throws {
    let routes = try parseRoutes("ipv6_kame_scope")
    let route = try #require(routes.first)
    #expect(route.family == .v6)
    #expect(route.destination.description == "fe80::1%4")
    #expect(route.destination.effectiveScopeID == 4)
    #expect(route.prefixLength == 64)
}

@Test func misalignedSockaddrPadding() throws {
    let routes = try parseRoutes("misaligned_padding", names: [12: "en1"])
    let route = try #require(routes.first)
    #expect(route.destination.description == "10.1.0.0")
    #expect(route.prefixLength == 8)
    #expect(route.gateway?.description == "192.168.50.1")
    #expect(route.interfaceName == "en1")
}

@Test func afLinkNeighborGateway() throws {
    let bytes = try loadFixture("neighbor_af_link")
    let neighbors = try bytes.withUnsafeBytes { raw in
        try KernelRouteParser.parseNeighborDump(
            RawSpan(_unsafeBytes: raw),
            interfaceNames: [1: "lo0", 15: "en0"],
            now: fixedNow
        )
    }
    #expect(neighbors.count == 1)
    let neighbor = try #require(neighbors.first)
    #expect(neighbor.address.description == "192.168.1.20")
    #expect(neighbor.linkLayerAddress == "3c:22:fb:aa:bb:cc")
    #expect(neighbor.interfaceIndex == 15)
    #expect(neighbor.interfaceName == "en0")
    #expect(neighbor.state == .reachable)
    #expect(neighbor.flags.contains(.linkInfo))
}

@Test func duplicateRouteMessagesAreDeduplicated() throws {
    let bytes = try loadFixture("ipv4_default_route")
    let duplicated = bytes + bytes
    let routes = try duplicated.withUnsafeBytes { raw in
        try KernelRouteParser.parseRouteDump(
            RawSpan(_unsafeBytes: raw),
            interfaceNames: [15: "en0"]
        )
    }
    #expect(routes.count == 1)
}

@Test func sockaddrOverrunIsRejected() throws {
    var bytes = try loadFixture("ipv4_default_route")
    bytes[MemoryLayout<rt_msghdr2>.size] = 200
    #expect(throws: RouteLensError.self) {
        try bytes.withUnsafeBytes { raw in
            try KernelRouteParser.parseRouteDump(
                RawSpan(_unsafeBytes: raw),
                interfaceNames: [15: "en0"]
            )
        }
    }
}

@Test func truncatedMessageIsRejected() throws {
    let bytes = try loadFixture("ipv4_default_route")
    let truncated = Array(bytes.dropLast())
    #expect(throws: RouteLensError.self) {
        try truncated.withUnsafeBytes { raw in
            try KernelRouteParser.parseRouteDump(RawSpan(_unsafeBytes: raw))
        }
    }
}
