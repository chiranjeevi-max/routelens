import Testing
@testable import RouteLensCore

@Suite
struct IPAddressTests {
    @Test func ipv4InitializationClearsUnusedStorage() {
        let bytes = InlineArray<16, UInt8>(repeating: 0xFF)
        let address = IPAddress(family: .v4, bytes: bytes)

        #expect(address.description == "255.255.255.255")
        for index in 4..<16 {
            #expect(address.bytes[index] == 0)
        }
        #expect(address == IPAddress(v4: 0xFFFF_FFFF))
    }

    @Test func linkLocalEmbeddedScopeIsCanonicalized() throws {
        var bytes = InlineArray<16, UInt8>(repeating: 0)
        bytes[0] = 0xFE
        bytes[1] = 0x80
        bytes[3] = 4
        bytes[15] = 1

        let embedded = IPAddress(family: .v6, bytes: bytes)
        #expect(embedded.scopeID == 4)
        #expect(embedded.bytes[2] == 0)
        #expect(embedded.bytes[3] == 0)
        #expect(embedded.description == "fe80::1%4")

        let explicit = IPAddress(family: .v6, bytes: bytes, scopeID: 7)
        #expect(explicit.scopeID == 7)
        #expect(explicit.description == "fe80::1%7")

        let parsed = try #require(IPAddress(parsing: "fe80::1%4"))
        #expect(embedded == parsed)
    }
}
