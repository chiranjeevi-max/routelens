import Foundation
@testable import RouteLensCore
import Testing

private func loadEventFixture(_ name: String) throws -> [UInt8] {
    guard let url = Bundle.module.url(forResource: name, withExtension: "bin", subdirectory: "Fixtures") else {
        Issue.record("Missing fixture \(name).bin")
        return []
    }
    return try Array(Data(contentsOf: url))
}

@Test func routeEventFixtureDecodesThroughSharedWalker() throws {
    let bytes = try loadEventFixture("rtm_add_event")
    let wallClock = Date(timeIntervalSince1970: 1_800_000_000)
    var nextSequence: UInt64 = 0

    let result = try bytes.withUnsafeBytes { raw in
        try RouteEventDecoder().decode(
            RawSpan(_unsafeBytes: raw),
            wallClock: wallClock,
            monotonic: 123,
            interfaceName: { index in index == 15 ? "en0" : nil },
            nextID: {
                nextSequence &+= 1
                return RouteEvent.ID(sequence: nextSequence)
            }
        )
    }

    #expect(result.consumed == bytes.count)
    #expect(result.events.count == 1)
    let event = try #require(result.events.first)
    #expect(event.id.sequence == 1)
    #expect(event.kind == .add)
    #expect(event.destination?.description == "10.20.0.0")
    #expect(event.gateway?.description == "192.168.1.1")
    #expect(event.interfaceIndex == 15)
    #expect(event.interfaceName == "en0")
    #expect(event.flags.contains(.up))
    #expect(event.flags.contains(.gateway))
    #expect(event.flags.contains(.static))
    #expect(event.messageLength == UInt16(bytes.count))
    #expect(event.rawMessage == bytes)
    #expect(nextSequence == 1)
}

@Test func incompleteEventTailIsLeftForTheNextRead() throws {
    let bytes = try loadEventFixture("rtm_add_event")
    let truncated = Array(bytes.dropLast())
    var nextSequence: UInt64 = 0

    let result = try truncated.withUnsafeBytes { raw in
        try RouteEventDecoder().decode(
            RawSpan(_unsafeBytes: raw),
            wallClock: Date(),
            monotonic: 0,
            interfaceName: { _ in nil },
            nextID: {
                nextSequence &+= 1
                return RouteEvent.ID(sequence: nextSequence)
            }
        )
    }

    #expect(result.events.isEmpty)
    #expect(result.consumed == 0)
    #expect(nextSequence == 0)
}

@Test func completeEventsBeforeAnIncompleteTailAreDelivered() throws {
    let bytes = try loadEventFixture("rtm_add_event")
    let batch = bytes + Array(bytes.dropLast())
    var nextSequence: UInt64 = 0

    let result = try batch.withUnsafeBytes { raw in
        try RouteEventDecoder().decode(
            RawSpan(_unsafeBytes: raw),
            wallClock: Date(),
            monotonic: 0,
            interfaceName: { index in index == 15 ? "en0" : nil },
            nextID: {
                nextSequence &+= 1
                return RouteEvent.ID(sequence: nextSequence)
            }
        )
    }

    #expect(result.events.count == 1)
    #expect(result.consumed == bytes.count)
    #expect(nextSequence == 1)
}

@Test func multicastEventUsesTheMulticastHeaderSize() throws {
    var bytes = [UInt8](repeating: 0, count: MemoryLayout<ifma_msghdr>.size)
    bytes[0] = UInt8(bytes.count)
    bytes[2] = 5
    bytes[3] = UInt8(RTM_NEWMADDR)
    bytes[12] = 15

    let result = try bytes.withUnsafeBytes { raw in
        try RouteEventDecoder().decode(
            RawSpan(_unsafeBytes: raw),
            wallClock: Date(),
            monotonic: 0,
            interfaceName: { index in index == 15 ? "en0" : nil },
            nextID: { RouteEvent.ID(sequence: 1) }
        )
    }

    #expect(result.consumed == bytes.count)
    #expect(result.events.count == 1)
    let event = try #require(result.events.first)
    #expect(event.interfaceIndex == 15)
    #expect(event.interfaceName == "en0")
    #expect(event.eventFlags.namespace == "address")
    #expect(event.messageLength == UInt16(bytes.count))
}

@Test func interfaceEventKeepsInterfaceFlagsOutOfTheRouteNamespace() throws {
    var bytes = [UInt8](repeating: 0, count: MemoryLayout<if_msghdr>.size)
    bytes[0] = UInt8(bytes.count)
    bytes[2] = 5
    bytes[3] = UInt8(RTM_IFINFO)
    bytes[8] = UInt8(IFF_UP)
    bytes[12] = 15

    let result = try bytes.withUnsafeBytes { raw in
        try RouteEventDecoder().decode(
            RawSpan(_unsafeBytes: raw),
            wallClock: Date(),
            monotonic: 0,
            interfaceName: { index in index == 15 ? "en0" : nil },
            nextID: { RouteEvent.ID(sequence: 1) }
        )
    }

    let event = try #require(result.events.first)
    #expect(event.eventFlags.namespace == "interface")
    #expect(event.flags.isEmpty)
    if case .interface(let flags) = event.eventFlags {
        #expect(flags.contains(.up))
    } else {
        Issue.record("Expected interface flags")
    }
}
