import Foundation

/// A fixed-capacity history with no heap storage. The newest sample is at
/// age zero; older samples are addressed by increasing age.
public struct ThroughputRingBuffer: Hashable, Sendable {
    public static let capacity = 60

    private var storage: InlineArray<60, UInt64>
    private var nextIndex = 0
    private var filled = 0

    public init() {
        storage = InlineArray(repeating: 0)
    }

    public var count: Int { filled }

    public mutating func append(_ value: UInt64) {
        storage[nextIndex] = value
        nextIndex = (nextIndex + 1) % Self.capacity
        if filled < Self.capacity {
            filled += 1
        }
    }

    public func value(atAge age: Int) -> UInt64? {
        guard age >= 0, age < filled else { return nil }
        let index = (nextIndex - 1 - age + Self.capacity * 2) % Self.capacity
        return storage[index]
    }

    public var newest: UInt64 {
        value(atAge: 0) ?? 0
    }

    public var previous: UInt64 {
        value(atAge: 1) ?? 0
    }

    public var maximum: UInt64 {
        var result: UInt64 = 0
        for age in 0..<filled {
            result = max(result, value(atAge: age) ?? 0)
        }
        return result
    }

    public func valuesOldestFirst() -> [UInt64] {
        guard filled > 0 else { return [] }
        var values: [UInt64] = []
        values.reserveCapacity(filled)
        for age in stride(from: filled - 1, through: 0, by: -1) {
            values.append(value(atAge: age) ?? 0)
        }
        return values
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(filled)
        for age in 0..<filled {
            hasher.combine(value(atAge: age) ?? 0)
        }
    }

    public static func == (lhs: ThroughputRingBuffer, rhs: ThroughputRingBuffer) -> Bool {
        guard lhs.filled == rhs.filled else { return false }
        for age in 0..<lhs.filled where lhs.value(atAge: age) != rhs.value(atAge: age) {
            return false
        }
        return true
    }
}

/// Unwraps a hardware counter that wraps at 32 or 64 bits.
///
/// At most one wrap may occur between samples. `.w32` truncates the upper 32
/// bits; callers must reset the baseline after a pause long enough to wrap twice.
public struct MonotonicCounter: Hashable, Sendable {
    public enum Width: UInt8, Hashable, Sendable {
        case w32
        case w64
    }

    public let width: Width
    private var lastRaw: UInt64 = 0
    private var accumulated: UInt64 = 0
    private var hasSample = false

    public init(width: Width) {
        self.width = width
    }

    public var total: UInt64 { accumulated }

    mutating func resetBaseline(to raw: UInt64) {
        lastRaw = width == .w32 ? raw & 0xFFFF_FFFF : raw
        hasSample = true
    }

    @discardableResult
    public mutating func accumulate(_ raw: UInt64) -> UInt64 {
        let masked = width == .w32 ? raw & 0xFFFF_FFFF : raw
        guard hasSample else {
            lastRaw = masked
            hasSample = true
            return 0
        }

        let delta: UInt64
        if masked >= lastRaw {
            delta = masked - lastRaw
        } else if width == .w32 {
            delta = (0x1_0000_0000 - lastRaw) + masked
        } else {
            delta = (UInt64.max - lastRaw) &+ masked &+ 1
        }

        lastRaw = masked
        accumulated &+= delta
        return delta
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(width)
        hasher.combine(lastRaw)
        hasher.combine(accumulated)
        hasher.combine(hasSample)
    }
}
