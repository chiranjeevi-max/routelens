import Darwin
import Foundation

/// Enumerates process file descriptors through libproc and decodes socket
/// metadata. Processes owned by other users are counted and reported as
/// restricted rather than discarded.
public struct SocketInspector: Sendable {
    public private(set) var maximumSockets: Int
    private let initialDescriptorCapacity: Int

    public init(maximumSockets: Int = 100_000) {
        self.init(maximumSockets: max(0, maximumSockets), initialDescriptorCapacity: 256)
    }

    init(maximumSockets: Int, initialDescriptorCapacity: Int) {
        self.maximumSockets = max(0, maximumSockets)
        self.initialDescriptorCapacity = max(1, initialDescriptorCapacity)
    }

    public func scan() -> SocketInventory {
        let socketLimit = max(0, maximumSockets)
        let started = ContinuousClockValue.nanoseconds()
        let pids = listProcessIdentifiers()
        guard pids.error == nil else {
            let stats = SocketScanStats(
                processesTotal: 0,
                processesReadable: 0,
                processesDenied: 0,
                fileDescriptorsExamined: 0,
                socketsFound: 0,
                socketReadFailures: 0,
                pidListFailures: 1,
                duration: elapsed(since: started),
                hitSocketLimit: false,
                systemError: pids.error
            )
            return SocketInventory(sockets: [], restrictedProcesses: [], stats: stats, capturedAt: Date())
        }

        var entries: [SocketEntry] = []
        entries.reserveCapacity(min(socketLimit, 4_096))
        var restricted: [RestrictedProcess] = []
        restricted.reserveCapacity(128)
        var nameBuffer = [CChar](repeating: 0, count: 256)
        var pathBuffer = [CChar](repeating: 0, count: 4_096)
        // Reused across pids. A listing that fills the buffer may be
        // truncated, so it is retried at double the capacity.
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: initialDescriptorCapacity)
        let entrySize = MemoryLayout<proc_fdinfo>.size
        var readable = 0
        var denied = 0
        var descriptorsExamined = 0
        var socketsFound = 0
        var socketFailures = 0
        var hitLimit = false

        func recordDenied(_ pid: pid_t) {
            denied += 1
            if restricted.count < 128 {
                restricted.append(RestrictedProcess(pid: pid, name: processName(pid, buffer: &nameBuffer)))
            }
        }

        for pid in pids.values where pid > 0 {
            if entries.count >= socketLimit {
                hitLimit = true
                break
            }

            errno = 0
            var written: Int32 = 0
            while true {
                written = descriptors.withUnsafeMutableBytes { raw in
                    proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
                }
                guard written > 0, Int(written) >= descriptors.count * entrySize else {
                    break
                }
                descriptors = [proc_fdinfo](
                    repeating: proc_fdinfo(),
                    count: Int(written) / entrySize * 2
                )
            }
            if written <= 0 {
                if written == 0 && errno == 0 {
                    readable += 1
                    continue
                }
                recordDenied(pid)
                continue
            }
            readable += 1

            let actualCount = min(Int(written) / entrySize, descriptors.count)
            descriptorsExamined += actualCount
            let hasSockets = descriptors.prefix(actualCount).contains {
                $0.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET)
            }
            guard hasSockets else { continue }

            let path = processPath(pid, buffer: &pathBuffer)
            let process = ProcessIdentity(
                pid: pid,
                name: processName(pid, buffer: &nameBuffer) ?? path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "pid \(pid)",
                executablePath: path
            )

            for descriptor in descriptors.prefix(actualCount) where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                socketsFound += 1
                guard entries.count < socketLimit else {
                    hitLimit = true
                    break
                }

                var info = socket_fdinfo()
                let result = withUnsafeMutablePointer(to: &info) { pointer in
                    proc_pidfdinfo(
                        pid,
                        descriptor.proc_fd,
                        PROC_PIDFDSOCKETINFO,
                        pointer,
                        Int32(MemoryLayout<socket_fdinfo>.size)
                    )
                }
                guard result > 0 else {
                    socketFailures += 1
                    continue
                }

                if let entry = decode(process: process, fileDescriptor: descriptor.proc_fd, info: info) {
                    entries.append(entry)
                }
            }

            if hitLimit { break }
        }

        entries.sort { lhs, rhs in
            if lhs.process.pid != rhs.process.pid { return lhs.process.pid < rhs.process.pid }
            return lhs.fileDescriptor < rhs.fileDescriptor
        }

        let stats = SocketScanStats(
            processesTotal: pids.values.count,
            processesReadable: readable,
            processesDenied: denied,
            fileDescriptorsExamined: descriptorsExamined,
            socketsFound: socketsFound,
            socketReadFailures: socketFailures,
            pidListFailures: 0,
            duration: elapsed(since: started),
            hitSocketLimit: hitLimit,
            systemError: nil
        )

        return SocketInventory(
            sockets: entries,
            restrictedProcesses: restricted,
            stats: stats,
            capturedAt: Date()
        )
    }

    // MARK: - Decoding

    private func decode(process: ProcessIdentity, fileDescriptor: Int32, info: socket_fdinfo) -> SocketEntry? {
        let socket = info.psi
        let family: SocketAddressFamily
        switch socket.soi_family {
        case AF_INET: family = .ipv4
        case AF_INET6: family = .ipv6
        case AF_UNIX: family = .unix
        default: family = .other(socket.soi_family)
        }

        let receiveBuffer = socket.soi_rcv.sbi_hiwat
        let sendBuffer = socket.soi_snd.sbi_hiwat

        switch Int(socket.soi_kind) {
        case SOCKINFO_TCP:
            let tcp = socket.soi_proto.pri_tcp
            let local = endpoint(tcp.tcpsi_ini, local: true, family: family)
            let remote = endpoint(tcp.tcpsi_ini, local: false, family: family)
            return SocketEntry(
                process: process,
                fileDescriptor: fileDescriptor,
                addressFamily: family,
                transport: .tcp,
                state: TCPState(rawValue: tcp.tcpsi_state),
                local: local,
                remote: remote.host == SocketEndpoint.Host.unspecified ? nil : remote,
                receiveBufferBytes: receiveBuffer,
                sendBufferBytes: sendBuffer
            )

        case SOCKINFO_IN:
            let internet = socket.soi_proto.pri_in
            let local = endpoint(internet, local: true, family: family)
            let remote = endpoint(internet, local: false, family: family)
            let transport: SocketTransport = socket.soi_protocol == IPPROTO_UDP ? .udp : .other(socket.soi_protocol)
            return SocketEntry(
                process: process,
                fileDescriptor: fileDescriptor,
                addressFamily: family,
                transport: transport,
                state: nil,
                local: local,
                remote: remote.host == SocketEndpoint.Host.unspecified ? nil : remote,
                receiveBufferBytes: receiveBuffer,
                sendBufferBytes: sendBuffer
            )

        case SOCKINFO_UN:
            let unix = socket.soi_proto.pri_un
            let localPath = Self.unixPath(unix.unsi_addr.ua_sun)
            let remotePath = Self.unixPath(unix.unsi_caddr.ua_sun)
            return SocketEntry(
                process: process,
                fileDescriptor: fileDescriptor,
                addressFamily: .unix,
                transport: .unix,
                state: nil,
                local: SocketEndpoint(host: .unixPath(localPath)),
                remote: remotePath.isEmpty ? nil : SocketEndpoint(host: .unixPath(remotePath)),
                receiveBufferBytes: receiveBuffer,
                sendBufferBytes: sendBuffer
            )

        default:
            return nil
        }
    }

    private func endpoint(_ info: in_sockinfo, local: Bool, family: SocketAddressFamily) -> SocketEndpoint {
        // in_sockinfo stores the 16-bit port in network order in the low two
        // bytes of an int. Truncating to UInt16 reads those bytes in host order,
        // so the explicit bigEndian swap recovers the port.
        let port = UInt16(bigEndian: UInt16(truncatingIfNeeded: local ? info.insi_lport : info.insi_fport))
        let isIPv4 = (info.insi_vflag & UInt8(INI_IPV4)) != 0 || family == .ipv4

        if isIPv4 {
            let value = local ? info.insi_laddr.ina_46 : info.insi_faddr.ina_46
            let address = IPAddress(v4InIPv6: value)
            if address.isUnspecified && port == 0 {
                return .any
            }
            return SocketEndpoint(host: .ip(address), port: port)
        }

        let value = local ? info.insi_laddr.ina_6 : info.insi_faddr.ina_6
        let address = IPAddress(v6: value)
        if address.isUnspecified && port == 0 {
            return .any
        }
        return SocketEndpoint(host: .ip(address), port: port)
    }

    private static func unixPath(_ address: sockaddr_un) -> String {
        var bytes: [UInt8] = []
        withUnsafeBytes(of: address.sun_path) { raw in
            for value in raw {
                if value == 0 { break }
                bytes.append(value)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: - Process enumeration

    private func listProcessIdentifiers() -> (values: [pid_t], error: String?) {
        var capacity = 2_048
        for _ in 0..<4 {
            let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
            let suggested = Int(bytes) / MemoryLayout<pid_t>.size
            capacity = max(capacity, suggested + 64)

            var values = [pid_t](repeating: 0, count: capacity)
            let written = values.withUnsafeMutableBytes { raw in
                proc_listpids(UInt32(PROC_ALL_PIDS), 0, raw.baseAddress, Int32(raw.count))
            }
            if written > 0 {
                let count = min(Int(written) / MemoryLayout<pid_t>.size, values.count)
                return (Array(values.prefix(count)), nil)
            }
            if written == 0 && errno == 0 {
                return ([], nil)
            }
            capacity *= 2
        }
        return ([], CStringText.decode(strerror(errno)))
    }

    private func processName(_ pid: pid_t, buffer: inout [CChar]) -> String? {
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return CStringText.buffer(buffer)
    }

    private func processPath(_ pid: pid_t, buffer: inout [CChar]) -> String? {
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return CStringText.buffer(buffer)
    }

    private func elapsed(since started: UInt64) -> TimeInterval {
        let now = ContinuousClockValue.nanoseconds()
        guard now > started else { return 0 }
        return Double(now - started) / 1_000_000_000
    }
}
