// MIT OR Apache-2.0
import Foundation
import Darwin

struct Sampler: Identifiable, Hashable {
    let id: String
    let ip: String
    let port: UInt16
    var vban = false
    var label: String { "SP-16   ·   \(ip)" }
}

// Only control messages ever pass through here. Keep the socket on a
// utility queue so a hidden window or a busy UI cannot starve renewals.
final class ControlPort {
#if SMOKE
    // Lets the test run next to an open DriftNet.
    static let service = ProcessInfo.processInfo.environment["DRIFTNET_SMOKE_PORT"].flatMap(UInt16.init) ?? 52167
#else
    static let service: UInt16 = 52167
#endif
    fileprivate let fd: Int32
    let port: UInt16
    private var buffer = [UInt8](repeating: 0, count: 96)

    init?(port: UInt16 = service, local: Bool = false) {
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        guard socket >= 0 else { return nil }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = local ? INADDR_LOOPBACK.bigEndian : 0
        var length = socklen_t(addr.sin_len)
        let ok = withUnsafeMutablePointer(to: &addr) { storage in
            storage.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(socket, $0, length) == 0 && getsockname(socket, $0, &length) == 0
            }
        }
        guard ok, fcntl(socket, F_SETFD, FD_CLOEXEC) == 0,
              fcntl(socket, F_SETFL, O_NONBLOCK) == 0 else { Darwin.close(socket); return nil }
        self.fd = socket
        self.port = UInt16(bigEndian: addr.sin_port)
    }

    deinit { Darwin.close(fd) }

    func send(_ text: String, to peer: Sampler) {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = peer.port.bigEndian
        guard inet_pton(AF_INET, peer.ip, &addr.sin_addr) == 1 else { return }
        let length = socklen_t(addr.sin_len)
        text.utf8CString.withUnsafeBytes { data in
            withUnsafePointer(to: &addr) { storage in
                storage.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    _ = sendto(fd, data.baseAddress, data.count - 1, 0, $0, length)
                }
            }
        }
    }

    func read() -> (String, String, UInt16)? {
        var addr = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = withUnsafeMutablePointer(to: &addr) { storage in
            storage.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                recvfrom(fd, &buffer, 96, 0, $0, &length)
            }
        }
        guard count >= 0 else { return nil }
        var ip = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &addr.sin_addr, &ip, socklen_t(ip.count)) != nil else { return nil }
        return (String(decoding: buffer.prefix(count), as: UTF8.self), String(cString: ip), UInt16(bigEndian: addr.sin_port))
    }
}

final class Discovery {
    // The first word of every control message. Releases before 0.5.1 used
    // the older one; a unit that announces only that one is answered in it.
    static let word = "DRIFTNET1"
    static let vbanWord = "DRIFTNETVBAN1"
    static let olderWord = "SPANTE1"

    // The word to use with a unit that has announced itself in `heard`,
    // given the one chosen so far. The current word wins once heard.
    static func choose(_ chosen: String?, heard: String) -> String {
        chosen == word || heard == word ? word : heard
    }

    private let queue = DispatchQueue(label: "DriftNet.Discovery", qos: .utility)
    private let socket: ControlPort
    private let timer: DispatchSourceTimer
    private let reader: DispatchSourceRead
    private let changed: ([Sampler]) -> Void
    private let busy: (Sampler) -> Void
    private var seen = [Sampler: TimeInterval]()
    private var words = [Sampler: String]()
    private var published = [Sampler]()
    private var selected: Sampler?
    private var key: String?
    private var wantsBuses = false
    private var wantsStereo = false
    private var nextSend: TimeInterval = 0

    init?(local: Bool, changed: @escaping ([Sampler]) -> Void, busy: @escaping (Sampler) -> Void) {
        guard let socket = ControlPort(local: local) else { return nil }
        self.socket = socket
        self.changed = changed
        self.busy = busy
        timer = DispatchSource.makeTimerSource(queue: queue)
        reader = DispatchSource.makeReadSource(fileDescriptor: socket.fd, queue: queue)
        reader.setEventHandler { [weak self] in self?.receive() }
        // Keep the descriptor open until Dispatch stops observing it.
        reader.setCancelHandler { withExtendedLifetime(socket) {} }
        timer.setEventHandler { [weak self] in
            self?.tick(at: ProcessInfo.processInfo.systemUptime)
        }
        scheduleTick()
        reader.resume()
        timer.resume()
    }

    deinit {
        reader.cancel()
        timer.cancel()
    }

    private func scheduleTick() {
        let leeway = DispatchTimeInterval.milliseconds(selected == nil ? 80 : 20)
        timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1), leeway: leeway)
    }

    func begin(_ unit: Sampler, buses: Bool, stereo: Bool = false) {
        queue.async {
            self.selected = unit
            self.wantsBuses = buses
            self.wantsStereo = stereo
            self.key = nil
            self.nextSend = 0
            self.tick(at: ProcessInfo.processInfo.systemUptime)
        }
    }

    // `lost`: its audio stopped by itself. Drop the unit from the list, so that
    // its next announcement counts as a return however soon it comes.
    func end(lost: Bool = false) {
        queue.sync {
            let now = ProcessInfo.processInfo.systemUptime
            if let peer = selected {
                if let key { socket.send(say("STOP " + key, to: peer), to: peer) }
                if lost { seen[peer] = nil } else if key != nil { seen[peer] = now }
            }
            selected = nil
            key = nil
            scheduleTick()
            if lost { tick(at: now) }
        }
    }

    private func say(_ message: String, to peer: Sampler) -> String {
        (peer.vban ? Self.vbanWord : words[peer] ?? Self.word) + " " + message
    }

    private static func token(_ s: String) -> Bool {
        s.utf8.count == 16 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private func receive() {
        let now = ProcessInfo.processInfo.systemUptime
        for n in 0..<24 {
            guard let (text, ip, port) = socket.read() else { break }
            if n == 23 {
                // A burst must leave room for lease renewals and Stop.
                // Balance the suspension even if Discovery is torn down.
                let source = reader
                source.suspend()
                queue.asyncAfter(deadline: .now() + .milliseconds(80)) { source.resume() }
            }
            let parts = text.components(separatedBy: " ")
            guard parts.count >= 3, parts[0] == Self.word || parts[0] == Self.olderWord || parts[0] == Self.vbanWord,
                  Self.token(parts[2]), port > 0 else { continue }
            let peer = Sampler(id: parts[2], ip: ip, port: port, vban: parts[0] == Self.vbanWord)
            if parts[1] == "SP16", parts.count == 3 {
                if seen.count < 32 || seen[peer] != nil {
                    seen[peer] = now
                    words[peer] = Self.choose(words[peer], heard: parts[0])
                }
                // If the link was interrupted, repeat the challenge for
                // this exact sender. A reboot requires a fresh selection.
                if peer == selected && key != nil {
                    key = nil
                    nextSend = 0
                }
            } else if peer == selected && key == nil {
                if parts[1] == "OFFER", parts.count == 4, Self.token(parts[3]) {
                    key = parts[3]
                    nextSend = 0
                } else if parts[1] == "BUSY", parts.count == 3 {
                    selected = nil
                    scheduleTick()
                    busy(peer)
                }
            }
        }
        tick(at: now)
    }

    private func tick(at now: TimeInterval) {
        if let peer = selected, now >= nextSend {
            if wantsBuses, let key { socket.send(say("BUSES " + key, to: peer), to: peer) }
            // NATIVE asks for the SP-16's own 44.1 kHz samples. A sender that
            // does not know it goes by STEREO.
            if wantsStereo, let key {
                socket.send(say("STEREO " + key, to: peer), to: peer)
                socket.send(say("NATIVE " + key, to: peer), to: peer)
                // And for one extra packet a tick that can replace a lost one.
                socket.send(say("REPAIR " + key, to: peer), to: peer)
            }
            socket.send(say(key.map { "PLAY " + $0 } ?? "SELECT " + peer.id, to: peer), to: peer)
            nextSend = now + 0.7
            // An incoming datagram can trigger this send ahead of the
            // periodic tick. Give the next renewal its own deadline.
            scheduleTick()
        }
        seen = seen.filter { $0.key == selected || now - $0.value < 4.0 }
        words = words.filter { seen[$0.key] != nil }
        let devices = seen.keys.sorted {
            ($0.ip, $0.id, $0.port, $0.vban ? 1 : 0) < ($1.ip, $1.id, $1.port, $1.vban ? 1 : 0)
        }
        if devices != published {
            published = devices
            changed(devices)
        }
    }
}
