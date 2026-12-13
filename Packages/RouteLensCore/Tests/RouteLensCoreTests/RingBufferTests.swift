import RouteLensCore
import Testing

@Test func ringBufferKeepsNewestSixty() {
    var buffer = ThroughputRingBuffer()
    for value in 0..<70 {
        buffer.append(UInt64(value))
    }
    #expect(buffer.count == 60)
    #expect(buffer.newest == 69)
    #expect(buffer.previous == 68)
    #expect(buffer.value(atAge: 59) == 10)
    #expect(buffer.value(atAge: 60) == nil)
    #expect(buffer.maximum == 69)
    let values = buffer.valuesOldestFirst()
    #expect(values.count == 60)
    #expect(values.first == 10)
    #expect(values.last == 69)
}

@Test func ringBufferStartsEmpty() {
    let buffer = ThroughputRingBuffer()
    #expect(buffer.count == 0)
    #expect(buffer.newest == 0)
    #expect(buffer.value(atAge: 0) == nil)
    #expect(buffer.valuesOldestFirst().isEmpty)
}

@Test func counterUnwraps32BitWrap() {
    var counter = MonotonicCounter(width: .w32)
    #expect(counter.accumulate(0xFFFF_FFF0) == 0)
    #expect(counter.accumulate(0x10) == 32)
    #expect(counter.total == 32)
}

@Test func counterUnwraps64BitWrap() {
    var counter = MonotonicCounter(width: .w64)
    #expect(counter.accumulate(UInt64.max - 4) == 0)
    #expect(counter.accumulate(3) == 8)
    #expect(counter.total == 8)
}

@Test func counterIgnoresHighBitsFor32BitHardware() {
    var counter = MonotonicCounter(width: .w32)
    #expect(counter.accumulate(0x1_0000_0010) == 0)
    #expect(counter.accumulate(0x1_0000_0020) == 16)
}

@Test func rateTrackerComputesPerSecondDeltas() {
    var tracker = InterfaceRateTracker()
    let first = tracker.sample(
        raw: InterfaceRawCounters(
            receivedBytes: 1_000, sentBytes: 2_000,
            receivedPackets: 10, sentPackets: 20,
            receiveErrors: 0, sendErrors: 0,
            inputDrops: 0, collisions: 0
        ),
        at: 0
    )
    #expect(first.rates.receiveBytesPerSecond == 0)

    let second = tracker.sample(
        raw: InterfaceRawCounters(
            receivedBytes: 6_000, sentBytes: 2_500,
            receivedPackets: 60, sentPackets: 25,
            receiveErrors: 1, sendErrors: 0,
            inputDrops: 1, collisions: 0
        ),
        at: 1_000_000_000
    )
    #expect(second.rates.receiveBytesPerSecond == 5_000)
    #expect(second.rates.transmitBytesPerSecond == 500)
    #expect(second.rates.receivePacketsPerSecond == 50)
    #expect(second.rates.transmitPacketsPerSecond == 5)
    #expect(second.counters.receivedBytes == 5_000)
    #expect(second.counters.receiveErrors == 1)
    #expect(second.history.receiveBytes.newest == 5_000)
}

@Test func rateTrackerHandles32BitWrap() {
    var tracker = InterfaceRateTracker()
    _ = tracker.sample(
        raw: InterfaceRawCounters(
            receivedBytes: 0xFFFF_F000, sentBytes: 0,
            receivedPackets: 0, sentPackets: 0,
            receiveErrors: 0, sendErrors: 0,
            inputDrops: 0, collisions: 0
        ),
        at: 0
    )
    let second = tracker.sample(
        raw: InterfaceRawCounters(
            receivedBytes: 0x1_0000_0100, sentBytes: 0,
            receivedPackets: 0, sentPackets: 0,
            receiveErrors: 0, sendErrors: 0,
            inputDrops: 0, collisions: 0
        ),
        at: 1_000_000_000
    )
    #expect(second.rates.receiveBytesPerSecond == 0x1100)
}

@Test func rateTrackerResetsAfterLongGap() {
    var tracker = InterfaceRateTracker()
    _ = tracker.sample(
        raw: InterfaceRawCounters(
            receivedBytes: 1_000, sentBytes: 0,
            receivedPackets: 0, sentPackets: 0,
            receiveErrors: 0, sendErrors: 0,
            inputDrops: 0, collisions: 0
        ),
        at: 0
    )
    let second = tracker.sample(
        raw: InterfaceRawCounters(
            receivedBytes: 2_000, sentBytes: 0,
            receivedPackets: 0, sentPackets: 0,
            receiveErrors: 0, sendErrors: 0,
            inputDrops: 0, collisions: 0
        ),
        at: 1_000_000_000
    )
    #expect(second.counters.receivedBytes == 1_000)

    let third = tracker.sample(
        raw: InterfaceRawCounters(
            receivedBytes: 3_000, sentBytes: 0,
            receivedPackets: 0, sentPackets: 0,
            receiveErrors: 0, sendErrors: 0,
            inputDrops: 0, collisions: 0
        ),
        at: 4_000_000_000
    )
    #expect(third.rates == .zero)
    #expect(third.counters.receivedBytes == 1_000)
    #expect(third.history.receiveBytes.newest == 0)
}
