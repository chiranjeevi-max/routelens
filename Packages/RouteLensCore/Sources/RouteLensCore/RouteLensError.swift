import Darwin
import Foundation

public enum RouteLensError: Error, Sendable, Equatable, LocalizedError {
    case sysctlFailed(mib: [Int32], code: Int32)
    case routeSocket(code: Int32)
    case malformedKernelBuffer(offset: Int)
    case bufferTooSmall(expected: Int, actual: Int)
    case captureFailed(source: String, message: String)

    public var errorDescription: String? {
        switch self {
        case let .sysctlFailed(mib, code):
            return "sysctl \(mib) failed: \(Self.errnoText(code))"
        case let .routeSocket(code):
            return "PF_ROUTE socket failed: \(Self.errnoText(code))"
        case let .malformedKernelBuffer(offset):
            return "Malformed kernel message at byte \(offset)"
        case let .bufferTooSmall(expected, actual):
            return "Kernel buffer shrank from \(expected) to \(actual) bytes"
        case let .captureFailed(source, message):
            return "\(source): \(message)"
        }
    }

    private static func errnoText(_ code: Int32) -> String {
        CStringText.decode(strerror(code))
    }
}

enum Sysctl {
    /// Reads a sysctl MIB into a kernel-sized byte buffer. The buffer is
    /// allocated once at the size the kernel reported; no intermediate copy is
    /// made between the syscall and the parser.
    static func read(_ mib: [Int32], retries: Int = 4) throws -> [UInt8] {
        var name = mib
        var size = 0
        guard sysctl(&name, u_int(name.count), nil, &size, nil, 0) == 0 else {
            throw RouteLensError.sysctlFailed(mib: mib, code: errno)
        }
        guard size > 0 else { return [] }

        for _ in 0..<max(retries, 1) {
            var buffer = [UInt8](repeating: 0, count: size)
            var actual = size
            let result = buffer.withUnsafeMutableBytes { raw in
                sysctl(&name, u_int(name.count), raw.baseAddress, &actual, nil, 0)
            }
            if result == 0 {
                guard actual <= buffer.count else {
                    throw RouteLensError.bufferTooSmall(expected: actual, actual: buffer.count)
                }
                if actual < buffer.count {
                    buffer.removeLast(buffer.count - actual)
                }
                return buffer
            }
            if errno == ENOMEM {
                size = actual
                continue
            }
            throw RouteLensError.sysctlFailed(mib: mib, code: errno)
        }
        throw RouteLensError.sysctlFailed(mib: mib, code: ENOMEM)
    }
}

enum ContinuousClockValue {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// Nanoseconds from `mach_continuous_time`, which keeps counting while the
    /// machine sleeps. Used for event ordering and throughput intervals.
    static func nanoseconds() -> UInt64 {
        let ticks = mach_continuous_time()
        let info = timebase
        let numer = UInt64(info.numer)
        let denom = UInt64(info.denom)
        if numer == denom { return ticks }
        let quotient = ticks / denom
        let remainder = ticks % denom
        return quotient * numer + (remainder * numer) / denom
    }

    static func wallClock() -> Date {
        Date(timeIntervalSince1970: Double(clock_gettime_nsec_np(CLOCK_REALTIME)) / 1_000_000_000)
    }
}
