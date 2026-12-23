// MIT OR Apache-2.0
import Foundation
import Darwin
import SystemConfiguration

// On a direct cable between the Mac and the SP-16 there is no DHCP server.
// DriftOS asks for a lease on its wired port (BusyBox udhcpc, then the
// eth0:driftnet alias) and stays at WAITING FOR IP until one answers. While
// one of this Mac's wired ports holds a link-local (169.254/16) address,
// answer the SP-16s on that port, each with its own temporary address on the
// same subnet. The sampler then announces itself on UDP 52167 and the normal
// Auto connection starts.
struct LinkInterface: Hashable {
    let name: String
    let index: UInt32
    let address: [UInt8]
    let netmask: [UInt8]

    var broadcast: [UInt8] {
        zip(address, netmask).map { $0 | ~$1 }
    }
    var broadcastString: String { Self.text(broadcast) }

    // A host address on this link other than this Mac's own.
    func offers(_ other: [UInt8]) -> Bool {
        guard other.count == 4, other != address, other != broadcast else { return false }
        let network = zip(address, netmask).map { $0 & $1 }
        return zip(other, netmask).map { $0 & $1 } == network && other != network
    }

    static func text(_ bytes: [UInt8]) -> String {
        bytes.map(String.init).joined(separator: ".")
    }

    // A port that has fallen back to an IPv4 link-local address has no DHCP
    // server on its link. Never act on a normal LAN interface or loopback.
    static func eligible(address: [UInt8], netmask: [UInt8], flags: UInt32) -> Bool {
        guard address.count == 4, netmask.count == 4,
              flags & UInt32(IFF_UP) != 0, flags & UInt32(IFF_LOOPBACK) == 0 else { return false }
        guard address[0] == 169, address[1] == 254 else { return false }
        let host = zip(address, netmask).map { $0 & ~$1 }
        let isNetwork = host.allSatisfy { $0 == 0 }
        let isBroadcast = zip(address, netmask).allSatisfy { ($0 | ~$1) == $0 }
        return !isNetwork && !isBroadcast
    }

    // Every port with a link-local address, Wi-Fi included.
    static func linkLocal() -> [LinkInterface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var found: [LinkInterface] = []
        var cursor = head
        while let item = cursor?.pointee {
            cursor = item.ifa_next
            guard let raw = item.ifa_addr, raw.pointee.sa_family == sa_family_t(AF_INET),
                  let mask = item.ifa_netmask else { continue }
            let flags = UInt32(item.ifa_flags)
            let address = Self.bytes(raw), netmask = Self.bytes(mask)
            guard eligible(address: address, netmask: netmask, flags: flags) else { continue }
            let index = if_nametoindex(item.ifa_name)
            guard index != 0, !found.contains(where: { $0.index == index }) else { continue }
            found.append(LinkInterface(name: String(cString: item.ifa_name), index: index,
                                       address: address, netmask: netmask))
        }
        return found
    }

    // Wi-Fi reports itself as Ethernet to getifaddrs. A self-assigned address
    // there means a network without a router, not a cable to an SP-16.
    static func wired(_ type: String) -> Bool {
        type == kSCNetworkInterfaceTypeEthernet as String || type == "Bridge"
    }
    static func wiredPorts() -> Set<String> {
        let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        return Set(all.compactMap { port in
            guard let type = SCNetworkInterfaceGetInterfaceType(port), wired(type as String) else { return nil }
            return SCNetworkInterfaceGetBSDName(port) as String?
        })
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
    var requested: [UInt8]? = nil  // option 50, the address the client asks for
    var server: [UInt8]? = nil     // option 54, the server it has chosen
    var mac: String { chaddr.prefix(6).map { String(format: "%02x", $0) }.joined() }

    // DriftOS asks with BusyBox udhcpc, as many other small devices do. It
    // names itself "udhcp 1.20.2", without the last c. The maker's part of
    // the address tells an SP-16 from those: AlphaTheta (Pioneer DJ) and
    // Pioneer Corporation.
    static let samplerPrefixes: [[UInt8]] = [[0xc8, 0x3d, 0xfc], [0x74, 0x5e, 0x1c], [0x94, 0xb2, 0xcc], [0x00, 0xe0, 0x36]]
    var udhcpc: Bool { vendor.hasPrefix("udhcp ") }
    var fromSampler: Bool { udhcpc && Self.samplerPrefixes.contains(Array(chaddr.prefix(3))) }
}

// Who holds which address on one link, and what to answer. Silence leaves the
// client to another server.
struct LeaseBook {
    enum Answer: Equatable { case offer([UInt8]), ack([UInt8]), refuse }
    static let limit = 64
    private(set) var leases: [String: [UInt8]] = [:]

    mutating func answer(_ request: LeaseRequest, on link: LinkInterface) -> Answer? {
        guard request.fromSampler, leases[request.mac] != nil || leases.count < Self.limit else { return nil }
        if request.type == 1 {
            guard let lease = address(for: request, on: link) else { return nil }
            leases[request.mac] = lease
            return .offer(lease)
        }
        if let server = request.server {
            // It took another server's offer: a router is back on this link.
            guard server == link.address else { leases[request.mac] = nil; return nil }
            guard let lease = leases[request.mac], (request.requested ?? request.ciaddr) == lease else { return .refuse }
            return .ack(lease)
        }
        // A renewal, or a return with an address from before. One from another
        // network is that network's server's to answer.
        let wanted = request.ciaddr == [0, 0, 0, 0] ? request.requested ?? [] : request.ciaddr
        guard link.offers(wanted) else { return nil }
        guard free(wanted, for: request.mac) else { return .refuse }
        leases[request.mac] = wanted
        return .ack(wanted)
    }

    private func free(_ address: [UInt8], for mac: String) -> Bool {
        !leases.contains { $0.value == address && $0.key != mac }
    }

    // The same SP-16 gets the same address each time, also after DriftNet is
    // reopened. Self-assigned hosts stay out of the first and last 256.
    private func address(for request: LeaseRequest, on link: LinkInterface) -> [UInt8]? {
        if let held = leases[request.mac] { return held }
        if let wanted = request.requested, link.offers(wanted), free(wanted, for: request.mac) { return wanted }
        func number(_ bytes: [UInt8]) -> UInt32 { bytes.reduce(0) { $0 << 8 | UInt32($1) } }
        let hosts = ~number(link.netmask), network = number(link.address) & ~hosts
        let (first, count): (UInt32, UInt32) = hosts >= 0xffff ? (256, hosts - 511) : (1, hosts - 1)
        var hash: UInt32 = 2_166_136_261
        for byte in request.chaddr.prefix(6) { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        for step in 0..<min(count, UInt32(2 * Self.limit)) {
            let value = network | (first + (hash % count + step) % count)
            let candidate = [24, 16, 8, 0].map { UInt8(value >> $0 & 255) }
            if link.offers(candidate) && free(candidate, for: request.mac) { return candidate }
        }
        return nil
    }
}

// Minimal DHCP wire format for the SP-16's udhcpc: DISCOVER -> OFFER and
// REQUEST -> ACK or NAK. Kept as free functions so the smoke test can check the
// packets without opening a port.
enum DHCP {
    static let serverPort: UInt16 = 67
    static let clientPort: UInt16 = 68
    // A client looks for another server only once its lease runs out, so keep
    // it short for a router that starts later. Each renewal (every half) makes
    // the SP-16 run its hook, so not too short either.
    static let leaseSeconds: UInt32 = 600

    static func parse(_ data: [UInt8]) -> LeaseRequest? {
        guard data.count >= 240, data[0] == 1, data[1] == 1, data[2] == 6,
              data[236] == 0x63, data[237] == 0x82, data[238] == 0x53, data[239] == 0x63 else { return nil }
        var type: UInt8 = 0
        var vendor = ""
        var requested: [UInt8]?, server: [UInt8]?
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
            else if code == 50, length == 4 { requested = value }
            else if code == 54, length == 4 { server = value }
        }
        guard type == 1 || type == 3 else { return nil }
        return LeaseRequest(xid: Array(data[4..<8]), flags: Array(data[10..<12]),
                            ciaddr: Array(data[12..<16]), chaddr: Array(data[28..<44]),
                            type: type, vendor: vendor, requested: requested, server: server)
    }

    static func reply(to request: LeaseRequest, with answer: LeaseBook.Answer, on link: LinkInterface) -> [UInt8] {
        let type: UInt8, lease: [UInt8]?
        switch answer {
        case .offer(let address): (type, lease) = (2, address)
        case .ack(let address): (type, lease) = (5, address)
        case .refuse: (type, lease) = (6, nil)
        }
        var packet = [UInt8](repeating: 0, count: 300)
        packet[0] = 2
        packet[1] = 1
        packet[2] = 6
        packet.replaceSubrange(4..<8, with: request.xid)
        packet.replaceSubrange(10..<12, with: request.flags)
        if let lease {
            packet.replaceSubrange(16..<20, with: lease)
            packet.replaceSubrange(20..<24, with: link.address)
        }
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
        // What the SP-16's hook reads. This Mac is no router, so name none.
        option(53, [type])
        option(54, link.address)
        if lease != nil {
            option(51, Self.uint32(leaseSeconds))
            option(1, link.netmask)
            option(58, Self.uint32(leaseSeconds / 2))
            option(59, Self.uint32(leaseSeconds * 7 / 8))
            option(28, link.broadcast)
        }
        packet[i] = 255
        return packet
    }

    private static func uint32(_ value: UInt32) -> [UInt8] {
        [UInt8((value >> 24) & 255), UInt8((value >> 16) & 255), UInt8((value >> 8) & 255), UInt8(value & 255)]
    }
}

// One socket hears every port. macOS delivers a broadcast to a socket bound to
// another interface too, so each request is matched to the port it came in on
// and answered there, never through the default route.
final class LeaseServer {
    private let queue = DispatchQueue(label: "DriftNet.Lease", qos: .utility)
    private let note: (String) -> Void
    private let port: UInt16, clientPort: UInt16
    private let links: () -> [LinkInterface], wired: () -> Set<String>
    private let timer: DispatchSourceTimer
    private var reader: DispatchSourceRead?
    private var fd: Int32 = -1
    private var since = [LinkInterface: TimeInterval]()
    private var settled = Set<LinkInterface>()
    private var serving = [UInt32: LinkInterface]()
    private var books = [UInt32: LeaseBook]()
    private var retryAfter: TimeInterval = 0
    private var ignored = Set<String>()

    // The smoke test brings its own links and unprivileged ports.
    init(port: UInt16 = DHCP.serverPort, clientPort: UInt16 = DHCP.clientPort,
         links: @escaping () -> [LinkInterface] = LinkInterface.linkLocal,
         wired: @escaping () -> Set<String> = LinkInterface.wiredPorts, note: @escaping (String) -> Void) {
        (self.port, self.clientPort, self.links, self.wired, self.note) = (port, clientPort, links, wired, note)
        timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(500), repeating: .seconds(1), leeway: .milliseconds(150))
        timer.setEventHandler { [weak self] in self?.maintain() }
        timer.resume()
    }

    deinit {
        timer.cancel()
        reader?.cancel()
    }

    private func maintain() {
        let now = ProcessInfo.processInfo.systemUptime
        since = Dictionary(uniqueKeysWithValues: links().map { ($0, since[$0] ?? now) })
        // Let the system's own DHCP attempt settle before taking over, so a
        // router on a normal LAN keeps answering: two of this timer's rounds.
        let ready = Set(since.filter { now - $0.value >= 1.5 }.keys)
        if ready != settled {
            // Ask for the port types only then: a new adapter is known by now.
            let names = ready.isEmpty ? [] : wired()
            settled = ready
            serving = Dictionary(uniqueKeysWithValues: ready.filter { names.contains($0.name) }.map { ($0.index, $0) })
            books = books.filter { serving[$0.key] != nil }
        }
        if serving.isEmpty {
            closeSocket()
            retryAfter = 0
        } else if fd < 0 && now >= retryAfter && !open() {
            retryAfter = now + 5
        }
    }

    private func open() -> Bool {
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        guard socket >= 0 else { return false }
        var on: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = INADDR_ANY
        guard setsockopt(socket, SOL_SOCKET, SO_BROADCAST, &on, size) == 0,
              setsockopt(socket, IPPROTO_IP, IP_RECVPKTINFO, &on, size) == 0,
              fcntl(socket, F_SETFD, FD_CLOEXEC) == 0, fcntl(socket, F_SETFL, O_NONBLOCK) == 0,
              withUnsafePointer(to: &address, { pointer in
                  pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                      Darwin.bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
                  }
              }) else {
            Darwin.close(socket)
            return false
        }
        fd = socket
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        // Keep the descriptor open until Dispatch stops observing it.
        source.setCancelHandler { Darwin.close(socket) }
        reader = source
        source.resume()
        return true
    }

    private func closeSocket() {
        reader?.cancel()
        reader = nil
        fd = -1
    }

    private func readAvailable() {
        for _ in 0..<8 {
            guard fd >= 0, let (packet, index) = PacketInfo.receive(fd) else { break }
            guard let link = serving[index], let request = DHCP.parse(packet) else { continue }
            let before = books[index]?.leases[request.mac]
            if let answer = books[index, default: LeaseBook()].answer(request, on: link) {
                if case .offer(let address) = answer, address != before {
                    note("direct link \(link.name): offering the SP-16 \(LinkInterface.text(address)) (temporary DHCP)")
                }
                PacketInfo.broadcast(fd, DHCP.reply(to: request, with: answer, on: link),
                                     port: clientPort, on: index)
            } else if request.udhcpc && !request.fromSampler && ignored.count < 16 && ignored.insert(request.mac).inserted {
                // Only the maker's part: enough to explain a missing answer.
                note("direct link \(link.name): left a DHCP request from another device (\(request.mac.prefix(6))) unanswered")
            }
        }
    }
}

// Datagrams with the port they arrived on or leave by (IP_PKTINFO). The control
// data is one cmsghdr (12 bytes) and an in_pktinfo that begins with that port.
enum PacketInfo {
    private static let header = MemoryLayout<cmsghdr>.size

    static func receive(_ fd: Int32) -> ([UInt8], UInt32)? {
        var data = [UInt8](repeating: 0, count: 1500)
        var control = [UInt8](repeating: 0, count: 64)
        var used = 0
        let count = data.withUnsafeMutableBytes { bytes in
            control.withUnsafeMutableBytes { info -> Int in
                var part = iovec(iov_base: bytes.baseAddress, iov_len: bytes.count)
                return withUnsafeMutablePointer(to: &part) { parts in
                    var message = msghdr()
                    message.msg_iov = parts
                    message.msg_iovlen = 1
                    message.msg_control = info.baseAddress
                    message.msg_controllen = socklen_t(info.count)
                    let count = recvmsg(fd, &message, 0)
                    used = Int(message.msg_controllen)
                    return count
                }
            }
        }
        guard count >= 0 else { return nil }
        let index = control.withUnsafeBytes { info -> UInt32 in
            guard used >= header + MemoryLayout<in_pktinfo>.size else { return 0 }
            let head = info.loadUnaligned(as: cmsghdr.self)
            guard head.cmsg_level == IPPROTO_IP, head.cmsg_type == IP_PKTINFO else { return 0 }
            return info.loadUnaligned(fromByteOffset: header, as: in_pktinfo.self).ipi_ifindex
        }
        return (Array(data.prefix(count)), index)
    }

    @discardableResult
    static func broadcast(_ fd: Int32, _ packet: [UInt8], port: UInt16, on index: UInt32) -> Bool {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = INADDR_BROADCAST.bigEndian
        var control = [UInt8](repeating: 0, count: header + MemoryLayout<in_pktinfo>.size)
        control.withUnsafeMutableBytes { info in
            info.storeBytes(of: cmsghdr(cmsg_len: socklen_t(info.count), cmsg_level: IPPROTO_IP, cmsg_type: IP_PKTINFO),
                            as: cmsghdr.self)
            info.storeBytes(of: in_pktinfo(ipi_ifindex: index, ipi_spec_dst: in_addr(), ipi_addr: in_addr()),
                            toByteOffset: header, as: in_pktinfo.self)
        }
        var bytes = packet
        return bytes.withUnsafeMutableBytes { data in
            control.withUnsafeMutableBytes { info in
                withUnsafeMutablePointer(to: &address) { target in
                    var part = iovec(iov_base: data.baseAddress, iov_len: data.count)
                    return withUnsafeMutablePointer(to: &part) { parts in
                        var message = msghdr()
                        message.msg_name = UnsafeMutableRawPointer(target)
                        message.msg_namelen = socklen_t(MemoryLayout<sockaddr_in>.size)
                        message.msg_iov = parts
                        message.msg_iovlen = 1
                        message.msg_control = info.baseAddress
                        message.msg_controllen = socklen_t(info.count)
                        return sendmsg(fd, &message, 0) == data.count
                    }
                }
            }
        }
    }
}
