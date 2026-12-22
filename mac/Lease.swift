// MIT OR Apache-2.0
import Foundation
import Darwin

// On a direct cable between the Mac and the SP-16 there is no DHCP server.
// DriftOS asks for a lease on its wired port (BusyBox udhcpc, then the
// eth0:driftnet alias) and stays at WAITING FOR IP until one answers. While
// this Mac's own wired port holds a link-local (169.254/16) address, answer
// that one request with a temporary address on the same subnet. The sampler
// then announces itself on UDP 52167 and the normal Auto connection starts.
struct LinkInterface: Equatable {
    let name: String
    let index: UInt32
    let address: [UInt8]
    let netmask: [UInt8]

    var broadcast: [UInt8] {
        zip(address, netmask).map { $0 | ~$1 }
    }
    var broadcastString: String { Self.text(broadcast) }

    static func text(_ bytes: [UInt8]) -> String {
        bytes.map(String.init).joined(separator: ".")
    }

    // A wired port that has fallen back to an IPv4 link-local address has no
    // DHCP server on its link. Never act on a normal LAN interface or loopback.
    static func eligible(address: [UInt8], netmask: [UInt8], flags: UInt32) -> Bool {
        guard address.count == 4, netmask.count == 4,
              flags & UInt32(IFF_UP) != 0, flags & UInt32(IFF_LOOPBACK) == 0 else { return false }
        guard address[0] == 169, address[1] == 254 else { return false }
        let host = zip(address, netmask).map { $0 & ~$1 }
        let isNetwork = host.allSatisfy { $0 == 0 }
        let isBroadcast = zip(address, netmask).allSatisfy { ($0 | ~$1) == $0 }
        return !isNetwork && !isBroadcast
    }

    static func linkLocal() -> LinkInterface? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return nil }
        defer { freeifaddrs(head) }
        var best: LinkInterface?
        var cursor = head
        while let item = cursor?.pointee {
            cursor = item.ifa_next
            guard let raw = item.ifa_addr, raw.pointee.sa_family == sa_family_t(AF_INET),
                  let mask = item.ifa_netmask else { continue }
            let flags = UInt32(item.ifa_flags)
            let address = Self.bytes(raw), netmask = Self.bytes(mask)
            guard eligible(address: address, netmask: netmask, flags: flags) else { continue }
            let name = String(cString: item.ifa_name)
            let index = if_nametoindex(item.ifa_name)
            guard index != 0 else { continue }
            let candidate = LinkInterface(name: name, index: index, address: address, netmask: netmask)
            if best == nil || candidate.index < best!.index { best = candidate }
        }
        return best
    }

    private static func bytes(_ raw: UnsafePointer<sockaddr>) -> [UInt8] {
        var address = raw.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        return withUnsafeBytes(of: &address) { Array($0.prefix(4)) }
    }
}

struct LeaseRequest: Equatable {
    let xid: [UInt8]
    let flags: [UInt8]
    let ciaddr: [UInt8]
    let chaddr: [UInt8]
    let type: UInt8
    let vendor: String
    var mac: String { chaddr.prefix(6).map { String(format: "%02x", $0) }.joined() }
}

// Minimal DHCP wire format for the SP-16's udhcpc: DISCOVER -> OFFER and
// REQUEST -> ACK. Kept as free functions so the smoke test can check the
// packets without opening a port.
enum DHCP {
    static let serverPort: UInt16 = 67
    static let clientPort: UInt16 = 68
    static let leaseSeconds: UInt32 = 3600

    static func parse(_ data: [UInt8]) -> LeaseRequest? {
        guard data.count >= 240, data[0] == 1, data[1] == 1, data[2] == 6,
              data[236] == 0x63, data[237] == 0x82, data[238] == 0x53, data[239] == 0x63 else { return nil }
        var type: UInt8 = 0
        var vendor = ""
        var i = 240
        while i < data.count {
            let code = data[i]
            i += 1
            if code == 0 { continue }
            if code == 255 { break }
            guard i < data.count else { break }
            let length = Int(data[i])
            i += 1
            guard i + length <= data.count else { break }
            let value = Array(data[i..<(i + length)])
            i += length
            if code == 53, let first = value.first { type = first }
            else if code == 60 { vendor = String(decoding: value, as: UTF8.self) }
        }
        guard type == 1 || type == 3 else { return nil }
        return LeaseRequest(xid: Array(data[4..<8]), flags: Array(data[10..<12]),
                            ciaddr: Array(data[12..<16]), chaddr: Array(data[28..<44]),
                            type: type, vendor: vendor)
    }

    static func offeredAddress(server: [UInt8]) -> [UInt8] {
        var address: [UInt8] = [169, 254, 43, 150]
        if address == server { address = [169, 254, 43, 151] }
        return address
    }

    static func reply(to request: LeaseRequest, type: UInt8, server: [UInt8], offered: [UInt8],
                      mask: [UInt8], broadcast: [UInt8]) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: 300)
        packet[0] = 2
        packet[1] = 1
        packet[2] = 6
        packet.replaceSubrange(4..<8, with: request.xid)
        packet.replaceSubrange(10..<12, with: request.flags)
        packet.replaceSubrange(16..<20, with: offered)
        packet.replaceSubrange(20..<24, with: server)
        packet.replaceSubrange(28..<44, with: request.chaddr)
        packet[236] = 0x63
        packet[237] = 0x82
        packet[238] = 0x53
        packet[239] = 0x63
        var i = 240
        func option(_ code: UInt8, _ value: [UInt8]) {
            packet[i] = code
            packet[i + 1] = UInt8(value.count)
            packet.replaceSubrange((i + 2)..<(i + 2 + value.count), with: value)
            i += 2 + value.count
        }
        // The same options the SP-16's hook needs; it ignores router and DNS.
        option(53, [type])
        option(54, server)
        option(51, Self.uint32(leaseSeconds))
        option(1, mask)
        option(3, server)
        option(58, Self.uint32(leaseSeconds / 2))
        option(59, Self.uint32(leaseSeconds * 7 / 8))
        option(28, broadcast)
        packet[i] = 255
        return packet
    }

    private static func uint32(_ value: UInt32) -> [UInt8] {
        [UInt8((value >> 24) & 255), UInt8((value >> 16) & 255), UInt8((value >> 8) & 255), UInt8(value & 255)]
    }
}

final class LeaseServer {
    // IP_BOUND_IF on macOS. Keeps the broadcast offer on the direct-link port,
    // never following the default route out of Wi-Fi.
    private static let boundInterfaceOption: Int32 = 25

    private let queue = DispatchQueue(label: "DriftNet.Lease", qos: .utility)
    private let note: (String) -> Void
    private var timer: DispatchSourceTimer?
    private var reader: DispatchSourceRead?
    private var fd: Int32 = -1
    private var interface: LinkInterface?
    private var pending: LinkInterface?
    private var pendingSince: TimeInterval = 0
    private var retryAfter: TimeInterval = 0
    private var offered = Set<String>()
    private var buffer = [UInt8](repeating: 0, count: 1500)

    init(note: @escaping (String) -> Void) {
        self.note = note
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + .milliseconds(500), repeating: .seconds(1), leeway: .milliseconds(150))
        source.setEventHandler { [weak self] in self?.maintain() }
        timer = source
        source.resume()
    }

    deinit {
        timer?.cancel()
        reader?.cancel()
        if fd >= 0 { Darwin.close(fd) }
    }

    private func maintain() {
        let now = ProcessInfo.processInfo.systemUptime
        guard let link = LinkInterface.linkLocal() else {
            closeSocket()
            pending = nil
            retryAfter = 0
            return
        }
        if let active = interface, active == link, fd >= 0 { return }
        if let active = interface, active != link { closeSocket() }
        if pending != link {
            pending = link
            pendingSince = now
            return
        }
        // Let the system's own DHCP attempt settle before taking over, so a
        // router on a normal LAN keeps answering.
        guard now - pendingSince >= 2, now >= retryAfter else { return }
        closeSocket()
        if !open(link) {
            closeSocket()
            retryAfter = now + 5
        }
    }

    private func open(_ link: LinkInterface) -> Bool {
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        guard socket >= 0 else { return false }
        var broadcast: Int32 = 1
        guard setsockopt(socket, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            Darwin.close(socket)
            return false
        }
        var index = link.index
        guard setsockopt(socket, IPPROTO_IP, Self.boundInterfaceOption, &index,
                         socklen_t(MemoryLayout<UInt32>.size)) == 0 else {
            Darwin.close(socket)
            return false
        }
        guard fcntl(socket, F_SETFD, FD_CLOEXEC) == 0,
              fcntl(socket, F_SETFL, O_NONBLOCK) == 0 else {
            Darwin.close(socket)
            return false
        }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = DHCP.serverPort.bigEndian
        address.sin_addr.s_addr = INADDR_ANY
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        guard bound else {
            Darwin.close(socket)
            return false
        }
        fd = socket
        interface = link
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        reader = source
        source.resume()
        return true
    }

    private func closeSocket() {
        reader?.cancel()
        reader = nil
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
        interface = nil
    }

    private func readAvailable() {
        guard fd >= 0 else { return }
        for _ in 0..<8 {
            var address = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                    recvfrom(fd, &buffer, buffer.count, 0, raw, &length)
                }
            }
            guard count > 0 else { break }
            let packet = Array(buffer[0..<count])
            if let request = DHCP.parse(packet), let response = response(to: request) {
                send(response)
            }
        }
    }

    private func response(to request: LeaseRequest) -> [UInt8]? {
        guard let link = interface else { return nil }
        let server = link.address
        let lease = DHCP.offeredAddress(server: server)
        // Only the SP-16's BusyBox udhcpc is answered. A Mac's own DHCP
        // request (or any other client) stays untouched. A renewal for the
        // address this server offered is also accepted.
        guard Self.accepts(request, known: offered.contains(request.mac), leaseMatches: request.ciaddr == lease) else {
            return nil
        }
        switch request.type {
        case 1:
            if offered.insert(request.mac).inserted {
                note("direct link \(link.name): offering the SP-16 \(LinkInterface.text(lease)) (temporary DHCP)")
            }
            return DHCP.reply(to: request, type: 2, server: server, offered: lease,
                              mask: link.netmask, broadcast: link.broadcast)
        case 3:
            return DHCP.reply(to: request, type: 5, server: server, offered: lease,
                              mask: link.netmask, broadcast: link.broadcast)
        default:
            return nil
        }
    }

    static func accepts(_ request: LeaseRequest, known: Bool, leaseMatches: Bool = false) -> Bool {
        request.vendor.hasPrefix("udhcpc") || known || (request.type == 3 && leaseMatches)
    }

    private func send(_ packet: [UInt8]) {
        guard fd >= 0 else { return }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = DHCP.clientPort.bigEndian
        inet_pton(AF_INET, "255.255.255.255", &address.sin_addr)
        withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                _ = packet.withUnsafeBytes { bytes in
                    sendto(fd, bytes.baseAddress, bytes.count, 0, raw, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }
}
