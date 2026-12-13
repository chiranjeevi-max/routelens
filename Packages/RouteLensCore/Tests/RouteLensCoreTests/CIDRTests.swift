import Foundation
import RouteLensCore
import Testing

@Test func cidrIpv4Math() throws {
    let address = try #require(IPAddress(parsing: "192.168.1.42"))
    let cidr = try #require(CIDR(address: address, prefixLength: 24))
    #expect(cidr.description == "192.168.1.42/24")
    #expect(cidr.networkAddress.description == "192.168.1.0")
    #expect(cidr.broadcastAddress?.description == "192.168.1.255")
    #expect(cidr.hostRange?.first.description == "192.168.1.1")
    #expect(cidr.hostRange?.last.description == "192.168.1.254")
    #expect(cidr.addressCountText == "256")
    #expect(cidr.subnetMask.description == "255.255.255.0")
}

@Test func cidrEdgePrefixes() throws {
    let address = try #require(IPAddress(parsing: "10.0.0.5"))
    let slash31 = try #require(CIDR(address: address, prefixLength: 31))
    #expect(slash31.networkAddress.description == "10.0.0.4")
    #expect(slash31.hostRange?.first.description == "10.0.0.4")
    #expect(slash31.hostRange?.last.description == "10.0.0.5")

    let slash32 = try #require(CIDR(address: address, prefixLength: 32))
    #expect(slash32.hostRange?.first.description == "10.0.0.5")
    #expect(slash32.hostRange?.last.description == "10.0.0.5")
}

@Test func cidrIpv6Math() throws {
    let address = try #require(IPAddress(parsing: "2001:db8::42"))
    let cidr = try #require(CIDR(address: address, prefixLength: 64))
    #expect(cidr.networkAddress.description == "2001:db8::")
    #expect(cidr.broadcastAddress == nil)
    #expect(cidr.addressCountText == "18446744073709551616")
}

@Test func prefixLengthFromMask() throws {
    let mask = try #require(IPAddress(parsing: "255.255.255.0"))
    #expect(CIDR.prefixLength(fromMask: mask) == 24)
    let discontinuous = try #require(IPAddress(parsing: "255.0.255.0"))
    #expect(CIDR.prefixLength(fromMask: discontinuous) == nil)
    let ipv6 = try #require(IPAddress(parsing: "ffff:ffff:ffff:ffff::"))
    #expect(CIDR.prefixLength(fromMask: ipv6) == 64)
}

@Test func ipAddressParsingAndScope() throws {
    let v4 = try #require(IPAddress(parsing: "203.0.113.9"))
    #expect(v4.family == .v4)
    #expect(v4.description == "203.0.113.9")
    #expect(v4.isLoopback == false)

    let v6 = try #require(IPAddress(parsing: "fe80::1%4"))
    #expect(v6.family == .v6)
    #expect(v6.effectiveScopeID == 4)
    #expect(v6.isLinkLocal)
    #expect(v6.description == "fe80::1%4")

    let loopback = try #require(IPAddress(parsing: "::1"))
    #expect(loopback.isLoopback)
}

@Test func cidrParsingRequiresValidPrefix() {
    #expect(CIDR(parsing: "192.168.1.1/24") != nil)
    #expect(CIDR(parsing: "192.168.1.1/33") == nil)
    #expect(CIDR(parsing: "not-an-address/24") == nil)
}
