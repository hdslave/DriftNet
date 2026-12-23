// MIT OR Apache-2.0
// Exercise the bundled helper with a real, silenced CoreAudio stream.
// Only loopback test tones are sent. Never change the shared device buffer.
import SwiftUI
import AppKit

@main struct Smoke {
    // This deliberately exceeds the unit's four-second lease. Audio and
    // control must stay live while the main run loop is unavailable.
    @MainActor static func holdUI() { Thread.sleep(forTimeInterval: 4.5) }

    static func checkDisplay() {
        let a = Sampler(id: "aaaaaaaaaaaaaaaa", ip: "192.168.1.7", port: 52167)
        let b = Sampler(id: "bbbbbbbbbbbbbbbb", ip: "192.168.1.8", port: 52167)
        var route = Route()
        precondition(WebDisplay.target(for: route, samplers: []) == nil)
        precondition(WebDisplay.target(for: route, samplers: [a]) == a)
        precondition(WebDisplay.target(for: route, samplers: [a, b]) == nil)
        route.unit = b
        precondition(WebDisplay.target(for: route, samplers: [a, b]) == b)
        route.input = .manual
        precondition(WebDisplay.target(for: route, samplers: [a]) == nil)
        let address = "http://192.168.1.7:8080/"
        for valid in [a.ip, a.ip + ":8080", address, " http://192.168.1.7:8080\n"] {
            precondition(WebDisplay.url(for: valid)?.absoluteString == address)
        }
        for invalid in ["", "0.0.0.0", "239.16.0.16", "256.0.0.1", "bad.local", "https://192.168.1.7",
                        a.ip + ":80", address + "input", a.ip + "@example.org", a.ip + "\0bad"] {
            precondition(WebDisplay.url(for: invalid) == nil)
        }
        let title = "<title>DriftOS · Web Display</title>"
        precondition(!WebDisplay.isDisplayPage(Data(title.utf8)))
        precondition(WebDisplay.isDisplayPage(Data((title + " X-Drift-Client <canvas").utf8)))
        precondition(WebDisplay.isDisplayPage(Data((title + " X-Drift-Client X-Drift-Code <canvas").utf8)))
        precondition(!WebDisplay.isDisplayPage(Data((title + " X-Drift-Client").utf8)))
        print("PASS — display selection, fixed IPv4 endpoint and display page detection")
    }

    // Direct-link DHCP: DriftNet answers the SP-16's udhcpc so a cable-only
    // setup gets a temporary address without a router.
    static func checkLease() {
        let up = UInt32(IFF_UP), loop = UInt32(IFF_LOOPBACK)
        precondition(LinkInterface.eligible(address: [169, 254, 251, 11], netmask: [255, 255, 0, 0], flags: up))
        precondition(!LinkInterface.eligible(address: [169, 254, 251, 11], netmask: [255, 255, 0, 0], flags: up | loop))
        precondition(!LinkInterface.eligible(address: [192, 168, 12, 100], netmask: [255, 255, 255, 0], flags: up))
        precondition(!LinkInterface.eligible(address: [169, 254, 0, 0], netmask: [255, 255, 0, 0], flags: up))
        precondition(!LinkInterface.eligible(address: [169, 254, 255, 255], netmask: [255, 255, 0, 0], flags: up))
        precondition(LinkInterface.wired("Ethernet") && LinkInterface.wired("Bridge") && !LinkInterface.wired("IEEE80211"))
        let link = LinkInterface(name: "en12", index: 1, address: [169, 254, 251, 11], netmask: [255, 255, 0, 0])
        precondition(link.broadcastString == "169.254.255.255")
        let first: [UInt8] = [0xc8, 0x3d, 0xfc, 0x03, 0x2e, 0x2a], second: [UInt8] = [0xc8, 0x3d, 0xfc, 0x03, 0x2e, 0x2b]
        func request(type: UInt8, vendor: String = "udhcp 1.20.2", mac: [UInt8] = first, ciaddr: [UInt8] = [0, 0, 0, 0],
                     requested: [UInt8]? = nil, server: [UInt8]? = nil) -> [UInt8] {
            var p = [UInt8](repeating: 0, count: 300)
            p[0] = 1; p[1] = 1; p[2] = 6
            p[4] = 0x12; p[5] = 0x34; p[6] = 0x56; p[7] = 0x78
            p.replaceSubrange(12..<16, with: ciaddr)
            p.replaceSubrange(28..<34, with: mac)
            p[236] = 0x63; p[237] = 0x82; p[238] = 0x53; p[239] = 0x63
            var i = 240
            func option(_ code: UInt8, _ value: [UInt8]) {
                p[i] = code; p[i + 1] = UInt8(value.count)
                p.replaceSubrange((i + 2)..<(i + 2 + value.count), with: value)
                i += 2 + value.count
            }
            option(53, [type])
            if let requested { option(50, requested) }
            if let server { option(54, server) }
            option(60, Array(vendor.utf8))
            p[i] = 255
            return p
        }
        func options(_ packet: [UInt8]) -> [UInt8: [UInt8]] {
            var found: [UInt8: [UInt8]] = [:]
            var i = 240
            while i < packet.count {
                let code = packet[i]; i += 1
                if code == 0 { continue }
                if code == 255 { break }
                let length = Int(packet[i]); i += 1
                found[code] = Array(packet[i..<(i + length)])
                i += length
            }
            return found
        }
        let discoverData = request(type: 1)
        guard let discover = DHCP.parse(discoverData) else { fatalError("discover did not parse") }
        precondition(discover.type == 1 && discover.vendor == "udhcp 1.20.2" && discover.mac == "c83dfc032e2a")
        precondition(discover.requested == nil && discover.server == nil)
        precondition(DHCP.parse([UInt8](repeating: 0, count: 240)) == nil)
        precondition(DHCP.parse(request(type: 2)) == nil)
        var book = LeaseBook()
        func ask(_ packet: [UInt8], on port: LinkInterface? = nil) -> LeaseBook.Answer? {
            book.answer(DHCP.parse(packet)!, on: port ?? link)
        }
        // Two SP-16s get two addresses, each always its own: when it asks
        // again and after DriftNet is reopened.
        guard case .offer(let one)? = ask(discoverData), case .offer(let two)? = ask(request(type: 1, mac: second)) else {
            fatalError("no offer")
        }
        precondition(one != two && link.offers(one) && link.offers(two) && ask(discoverData) == .offer(one))
        precondition(ask(request(type: 3, requested: one, server: link.address)) == .ack(one))
        precondition(ask(request(type: 3, requested: two, server: link.address)) == .refuse)
        precondition(ask(request(type: 3, ciaddr: one)) == .ack(one) && ask(request(type: 3, ciaddr: two)) == .refuse)
        book = LeaseBook()
        precondition(ask(request(type: 1, mac: second)) == .offer(two) && ask(discoverData) == .offer(one))
        // Another device with the same DHCP client, and a Mac, stay unanswered.
        let router: [UInt8] = [0x28, 0xcd, 0xc1, 0, 0, 1], apple: [UInt8] = [0xf4, 0x4d, 0xad, 0x05, 0xba, 0xd0]
        precondition(ask(request(type: 1, vendor: "udhcp 1.36.1", mac: router)) == nil)
        precondition(ask(request(type: 1, vendor: "Mac OS X", mac: apple)) == nil && book.leases.count == 2)
        // A router's client is the router's: its offer taken, its address renewed.
        let home: [UInt8] = [192, 168, 1, 50]
        precondition(ask(request(type: 3, ciaddr: home)) == nil && ask(request(type: 3, requested: home)) == nil)
        precondition(ask(request(type: 3, requested: home, server: [192, 168, 1, 1])) == nil && book.leases[discover.mac] == nil)
        precondition(ask(request(type: 1, requested: home)) == .offer(one))
        // An address DriftNet gave out before it was reopened stays in use, unless it is taken by now.
        book = LeaseBook()
        let before: [UInt8] = [169, 254, 43, 150]
        precondition(ask(request(type: 3, ciaddr: before)) == .ack(before) && ask(discoverData) == .offer(before))
        precondition(ask(request(type: 3, mac: second, ciaddr: before)) == .refuse)
        precondition(ask(request(type: 1, mac: second, requested: before)) == .offer(two))
        // Never this Mac's own address, and an end to the search on a small or full link.
        book = LeaseBook()
        let same = LinkInterface(name: "en12", index: 1, address: one, netmask: link.netmask)
        guard case .offer(let next)? = ask(discoverData, on: same) else { fatalError("no offer") }
        precondition(next != one && same.offers(next))
        book = LeaseBook()
        let pair = LinkInterface(name: "en12", index: 1, address: [169, 254, 5, 1], netmask: [255, 255, 255, 252])
        precondition(ask(discoverData, on: pair) == .offer([169, 254, 5, 2]) && ask(request(type: 1, mac: second), on: pair) == nil)
        book = LeaseBook()
        for n in 0..<UInt8(LeaseBook.limit) { precondition(ask(request(type: 1, mac: [0xc8, 0x3d, 0xfc, 0, 0, n])) != nil) }
        precondition(Set(book.leases.values).count == LeaseBook.limit && ask(discoverData) == nil)
        let offer = DHCP.reply(to: discover, with: .offer(one), on: link)
        precondition(offer.count == 300 && offer[0] == 2 && Array(offer[4..<8]) == Array(discoverData[4..<8]))
        precondition(Array(offer[16..<20]) == one && Array(offer[20..<24]) == link.address)
        precondition(DHCP.parse(offer) == nil)
        let offeredOptions = options(offer)
        precondition(offeredOptions[53] == [2] && offeredOptions[54] == link.address &&
                     offeredOptions[1] == link.netmask && offeredOptions[51] == [0, 0, 0x02, 0x58] &&
                     offeredOptions[3] == nil && offeredOptions[28] == link.broadcast)
        let ack = DHCP.reply(to: discover, with: .ack(one), on: link)
        precondition(options(ack)[53] == [5] && Array(ack[16..<20]) == one)
        let refusal = DHCP.reply(to: discover, with: .refuse, on: link)
        precondition(options(refusal) == [53: [6], 54: link.address] && Array(refusal[16..<24]).allSatisfy { $0 == 0 })
        // A request is matched to the port it arrived on.
        let receiver = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        defer { Darwin.close(receiver) }
        var on: Int32 = 1, address = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_len = UInt8(length)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        withUnsafeMutablePointer(to: &address) { storage in
            storage.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                precondition(setsockopt(receiver, IPPROTO_IP, IP_RECVPKTINFO, &on, 4) == 0)
                precondition(Darwin.bind(receiver, raw, length) == 0 && getsockname(receiver, raw, &length) == 0)
                precondition(sendto(receiver, discoverData, discoverData.count, 0, raw, length) == discoverData.count)
            }
        }
        let arrived = PacketInfo.receive(receiver)
        precondition(arrived?.0 == discoverData && arrived?.1 == if_nametoindex("lo0"))
        print("PASS — direct-link lease: wired ports, one address per SP-16, other clients and servers left alone, offer, acknowledgement and refusal")
        checkLeaseServer(discoverData, other: request(type: 1, mac: [0xb8, 0x27, 0xeb, 1, 2, 3]))
    }

    // The server itself, on this Mac's own network port with unprivileged UDP
    // ports. It opens once the link has settled, answers on that port, ignores
    // another maker's device, and closes when the link goes.
    static func checkLeaseServer(_ discover: [UInt8], other: [UInt8]) {
        let serverPort: UInt16 = 53067, clientPort: UInt16 = 53068
        var head: UnsafeMutablePointer<ifaddrs>?
        precondition(getifaddrs(&head) == 0)
        defer { freeifaddrs(head) }
        let wanted = UInt32(IFF_UP | IFF_RUNNING | IFF_BROADCAST)
        let name = sequence(first: head!, next: { $0.pointee.ifa_next }).first {
            $0.pointee.ifa_addr?.pointee.sa_family == sa_family_t(AF_INET) && $0.pointee.ifa_flags & wanted == wanted
        }.map { String(cString: $0.pointee.ifa_name) }
        let client = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        defer { Darwin.close(client) }
        var on: Int32 = 1, address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = clientPort.bigEndian
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(client, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        setsockopt(client, SOL_SOCKET, SO_BROADCAST, &on, 4)
        setsockopt(client, IPPROTO_IP, IP_RECVPKTINFO, &on, 4)
        var patience = timeval(tv_sec: 0, tv_usec: 300_000)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        let index = name.map { if_nametoindex($0) } ?? 0
        func ask(_ packet: [UInt8], port: UInt16 = serverPort) -> ([UInt8], UInt32)? {
            PacketInfo.broadcast(client, packet, port: port, on: index)
            return PacketInfo.receive(client)
        }
        guard bound == 0, index != 0, ask([1], port: clientPort)?.0 == [1] else {
            print("SKIP — address server: no network port here returns its own broadcasts")
            return
        }
        let link = LinkInterface(name: name!, index: index, address: [169, 254, 251, 11], netmask: [255, 255, 0, 0])
        let lock = NSLock()
        var links: [LinkInterface] = []
        func plug(_ next: [LinkInterface]) { lock.withLock { links = next } }
        let server = LeaseServer(port: serverPort, clientPort: clientPort, links: { lock.withLock { links } },
                                 wired: { [link.name] }, note: { _ in })
        func answers(within seconds: TimeInterval) -> [UInt8]? {
            let end = ProcessInfo.processInfo.systemUptime + seconds
            while ProcessInfo.processInfo.systemUptime < end {
                if let (packet, port) = ask(discover) { precondition(port == index); return packet }
            }
            return nil
        }
        precondition(ask(discover) == nil)
        plug([link])
        let offer = answers(within: 6)
        precondition(offer?.count == 300 && offer?[0] == 2 && offer?[16] == 169 && offer?[17] == 254)
        precondition(ask(other) == nil && ask(discover)?.0 == offer)
        plug([])
        Thread.sleep(forTimeInterval: 1.4)
        while PacketInfo.receive(client) != nil {}
        precondition(ask(discover) == nil)
        withExtendedLifetime(server) {}
        print("PASS — address server: opens on a settled direct link, answers the SP-16 on that port, closes with it")
    }

    // The audio stops by itself and the SP-16 comes back at once, sooner than
    // its place in the list runs out. Then Stop, and another return.
    @MainActor static func checkReturn(_ b: Bridge, sender: ControlPort, unit: Sampler, mac: Sampler, home: URL) async throws {
        let hello = Discovery.word + " SP16 " + unit.id, key = "00112233aabbccdd"
        func wait(_ seconds: Double, until done: () -> Bool) async throws -> Bool {
            let end = ProcessInfo.processInfo.systemUptime + seconds
            while !done() && ProcessInfo.processInfo.systemUptime < end { try await Task.sleep(nanoseconds: 50_000_000) }
            return done()
        }
        while sender.read() != nil {}
        b.route.unit = nil
        b.route.input = .auto
        sender.send(hello, to: mac)
        guard try await wait(5, until: { b.running && b.route.unit == unit }) else { fatalError("Not connected \(b.message)") }
        // The key arrives once the audio device is ready.
        var answered = false
        for _ in 0..<100 where !answered {
            while let (text, _, _) = sender.read() { if text == Discovery.word + " SELECT " + unit.id { answered = true } }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        precondition(answered)
        sender.send(Discovery.word + " OFFER " + unit.id + " " + key, to: mac)
        let source = Process()
        source.executableURL = home.appendingPathComponent("protocol/tx/driftnet-tx")
        source.arguments = ["-g", "127.0.0.1", "-p", "5004", "-s", "-d", "3", "-B", "-N", "-R", "-P"]
        try source.run()
        defer { if source.isRunning { source.terminate() } }
        guard try await wait(5, until: { b.receiving }) else { fatalError("No audio \(b.message)") }
        guard try await wait(14, until: { !b.running }) else { fatalError("Still running after the audio stopped") }
        precondition(b.route.unit == nil && b.message.contains("reconnects"))
        sender.send(hello, to: mac)
        guard try await wait(3, until: { b.running && b.route.unit == unit }) else { fatalError("Did not reconnect \(b.message)") }
        print("PASS — reconnected as soon as the SP-16 returned")
        b.stopByUser()
        guard try await wait(7, until: { b.samplers.isEmpty && b.route.unit == nil }) else { fatalError("Still listed") }
        sender.send(hello, to: mac)
        guard try await wait(3, until: { b.route.unit == unit }) else { fatalError("Not found again") }
        try await Task.sleep(nanoseconds: 500_000_000)
        precondition(!b.running && b.canStart)
        print("PASS — stayed stopped after Stop when the SP-16 returned, ready for Start")
    }

    // Check the driver advice and run the real removal script, through the
    // same AppleScript the app uses, on a throwaway folder. No password, no
    // change to the installed driver.
    @MainActor static func checkDriver(_ home: URL) {
        let app = "9.9.9"
        func advice(_ installed: String?, _ loaded: Int?) -> String? {
            DriverStatus(installed: installed, loaded: loaded).advice(app: app)
        }
        precondition(advice(app, 40) == nil && DriverStatus(installed: app, loaded: 40).health(app: app) == .ready)
        precondition(advice(nil, nil)!.contains("not installed") && DriverStatus().health(app: app) == .absent)
        precondition(advice(nil, 22)!.contains("removed") && advice(app, nil)!.contains("not loaded"))
        precondition(advice(app, 22)!.contains("old 22-channel") && advice("0.3.8", 22)!.contains("0.3.8"))
        for state in [DriverStatus(installed: nil, loaded: 22), DriverStatus(installed: app, loaded: nil),
                      DriverStatus(installed: app, loaded: 22), DriverStatus(installed: "0.3.8", loaded: 40)] {
            precondition(state.health(app: app) == .attention)
        }
        let files = FileManager.default
        let root = home.appendingPathComponent("out/removal's \"test\" \(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        func bundle(_ name: String, _ id: String) -> URL {
            let url = root.appendingPathComponent("Library/Audio/Plug-Ins/HAL/" + name)
            try! files.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            try! PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0)
                .write(to: url.appendingPathComponent("Contents/Info.plist"))
            return url
        }
        let ours = bundle("DriftNet.driver", "com.hdslave.DriftNet.driver"), other = bundle("Other.driver", "com.example.Other")
        let script = home.appendingPathComponent("out/DriftNet.app/Contents/Resources/remove-driver.sh").path
        let source = DriverRemoval.source(script: script, arguments: [root.path], administrator: false)
        precondition(DriverRemoval.run(source) == .removed)
        precondition(!files.fileExists(atPath: ours.path) && files.fileExists(atPath: other.path))
        guard case .failed = DriverRemoval.run(DriverRemoval.source(script: "/missing", administrator: false)) else { fatalError() }
        precondition(DriverRemoval.source(script: script).hasSuffix("with administrator privileges"))
        let live = DriverStatus.current()
        print("PASS — driver status advice and removal script; this Mac has driver", live.installed ?? "none",
              "with", live.loaded ?? 0, "channels loaded")
    }

    // Check audible preview arguments without starting playback on a real output.
    static func checkHistory() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DriftNet-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("DriftNet.log")
        let history = History(file: file)
        var m = Meter()
        m.reserveMS = 8
        history.note("start")
        for (frames, under, at) in [(0, 0, 1.0), (100, 0, 2), (200, 0, 3), (300, 1, 4), (400, 2, 4.2), (500, 2, 5.5)] {
            m.frames = frames
            m.under = under
            history.record(m, at: at)
        }
        history.finish(m, seconds: 9)
        try await Task.sleep(nanoseconds: 300_000_000)
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        precondition(lines.count == 4 && lines[1].contains("underruns 1,") && lines[2].contains("underruns 2,"))
        precondition(lines[3].contains("stop after 9 s: underruns 2, late 0, gap frames 0") && lines[3].hasSuffix("reserve 8 ms"))
        print("PASS — the log keeps each interruption once")
    }

    @MainActor static func checkPreview(_ b: Bridge, settings: UserDefaults) {
        let unit = Sampler(id: "1234567890abcdef", ip: "127.0.0.1", port: 1)
        let devices = "2\t44100\tTest headphones\n2\t48000\tTest speakers\n16\t48000\tDriftNet SP-16\n"
        b.devices = Device.table(devices, driverName: "DriftNet SP-16", defaultName: "Test speakers")
        b.route.mode = .preview
        b.samplers = [unit]
        b.chooseDevice()
        precondition(b.eligible.map(\.channels) == [2, 2] && b.route.device == "Test speakers")
        precondition(!b.canStart)
        b.select(unit)
        precondition(b.canStart && !b.running)
        b.route.period = 128
        let mix = b.route.arguments(devices: b.devices)!
        precondition(mix.contains("--live") && mix.contains("--device-exact") && mix.contains("--meters") &&
                     mix.contains("--preview") && mix.contains("--buses") && mix.contains("--stereo"))
        precondition(b.route.requestsBuses(devices: b.devices) && b.route.requestsStereo(devices: b.devices))
        precondition(mix[mix.firstIndex(of: "--device")! + 1] == "Test speakers")
        precondition(mix[mix.firstIndex(of: "--source")! + 1] == unit.ip)
        precondition(!mix.contains("--silent") && !mix.contains("--multichannel") &&
                     !mix.contains("--track") && !mix.contains("--device-frames"))
        for n in 1...16 {
            b.route.previewTrack = n
            precondition(b.route.arguments(devices: b.devices) == mix + ["--track", String(n)])
        }
        for bus in StereoBus.allCases {
            b.route.previewTrack = bus.rawValue
            let preview = b.route.arguments(devices: b.devices)!
            precondition(preview.contains("--buses") && preview.contains("--stereo") && preview.contains("--preview") &&
                         preview[preview.firstIndex(of: "--bus")! + 1] == bus.argument && !preview.contains("--track"))
        }
        precondition(StereoBus.offered(in: .stereo) == StereoBus.allCases &&
                     !StereoBus.offered(in: .buses).contains(.input) && !StereoBus.offered(in: .tracks).contains(.input))
        b.route.previewTrack = 21
        precondition(!b.canStart)
        b.route.previewTrack = 16
        b.route.device = "DriftNet SP-16"
        precondition(!b.canStart)
        b.devices = Device.table(devices, driverName: "DriftNet SP-16", defaultName: "DriftNet SP-16")
        b.chooseDevice()
        precondition(b.route.device.isEmpty && !b.canStart)
        settings.set("Test headphones", forKey: Mode.preview.rawValue)
        b.chooseDevice()
        precondition(b.route.device == "Test headphones" && b.canStart)
        b.route.mode = .daw
        b.chooseDevice()
        let daw = b.route.arguments(devices: b.devices)!
        precondition(b.route.device == "DriftNet SP-16" && daw.contains("--multichannel") &&
                     !daw.contains("--track") && !daw.contains("--preview") && daw.contains("--device-frames"))
        precondition(!daw.contains("--buses") && !daw.contains("--stereo") && !b.route.requestsBuses(devices: b.devices))
        b.devices = Device.table("22\t48000\tDriftNet SP-16\n", driverName: "DriftNet SP-16")
        b.chooseDevice()
        let daw22 = b.route.arguments(devices: b.devices)!
        precondition(b.devices.first?.isDriver == true && daw22.contains("--buses") && !daw22.contains("--stereo"))
        precondition(b.route.requestsBuses(devices: b.devices) && !b.route.requestsStereo(devices: b.devices))
        precondition(b.displayPeaks.count == 22)
        b.devices = Device.table("40\t48000\tDriftNet SP-16\n", driverName: "DriftNet SP-16")
        b.chooseDevice()
        let daw40 = b.route.arguments(devices: b.devices)!
        precondition(b.devices.first?.isDriver == true && b.route.device == "DriftNet SP-16")
        precondition(daw40.contains("--buses") && daw40.contains("--stereo") && daw40.contains("--multichannel"))
        precondition(b.route.requestsBuses(devices: b.devices) && b.route.requestsStereo(devices: b.devices))
        precondition(b.displayPeaks.count == 40)
        b.route.mode = .silent
        b.chooseDevice()
        b.route.reserve = 5
        let silent = b.route.arguments(devices: b.devices)!
        precondition(silent.contains("--silent") && !silent.contains("--track") && !silent.contains("--preview"))
        precondition(silent.contains("--buses") && silent.contains("--stereo"))
        let clocked = Set(b.route.arguments(devices: b.devices, clocked: true)!)
        precondition(clocked.isSuperset(of: ["--null", "--meters", "--split", "--stereo"]))
        precondition(clocked.isDisjoint(with: ["--live", "--silent", "--device", "--device-exact"]))
        // A fixed choice is a minimum that grows before it runs short.
        precondition(silent[silent.firstIndex(of: "--latency-ms")! + 1] == "5")
        precondition(silent[silent.firstIndex(of: "--max-latency-ms")! + 1] == "20")
        b.route.reserve = 100
        let long = b.route.arguments(devices: b.devices)!
        precondition(long[long.firstIndex(of: "--max-latency-ms")! + 1] == "100")
        b.route.reserve = Route.adaptiveReserve
        let adaptive = b.route.arguments(devices: b.devices)!
        precondition(adaptive[adaptive.firstIndex(of: "--latency-ms")! + 1] == "8")
        precondition(adaptive[adaptive.firstIndex(of: "--max-latency-ms")! + 1] == "20")
        // DriftOS 0.0.6-alpha sends 16 tracks and no stereo buses. The
        // compatibility toggle must force the original path even with a
        // 22-channel driver selected.
        let mixed = Device.table("2\t48000\tTest headphones\n22\t48000\tDriftNet SP-16\n",
                                 driverName: "DriftNet SP-16", defaultName: "Test headphones")
        var compat = Route(device: "DriftNet SP-16", input: .manual)
        compat.compatibility006 = true
        precondition(!compat.usesBuses(devices: mixed))
        let compatDAW = compat.arguments(devices: mixed)!
        precondition(compatDAW.contains("--multichannel") && !compatDAW.contains("--buses") && !compatDAW.contains("--stereo"))
        // With a 40-channel driver the pairs stay in place. Each carries
        // the mono track on both channels, and no extra flow is requested.
        let stereoDriver = Device.table("40\t48000\tDriftNet SP-16\n", driverName: "DriftNet SP-16")
        let compat40 = compat.arguments(devices: stereoDriver)!
        precondition(compat40.contains("--buses") && compat40.contains("--stereo"))
        precondition(!compat.requestsBuses(devices: stereoDriver) && !compat.requestsStereo(devices: stereoDriver))
        compat.mode = .silent
        let compatSilent = compat.arguments(devices: mixed)!
        precondition(compatSilent.contains("--silent") && !compatSilent.contains("--buses") && !compatSilent.contains("--stereo"))
        compat.mode = .preview
        compat.device = "Test headphones"
        for bus in [StereoBus.master, .input] {
            compat.previewTrack = bus.rawValue
            precondition(compat.previewBus == nil && compat.arguments(devices: mixed) == nil)
        }
        compat.previewTrack = 3
        let compatTrack = compat.arguments(devices: mixed)!
        precondition(compatTrack.contains("--track") && !compatTrack.contains("--buses") &&
                     !compatTrack.contains("--bus") && !compatTrack.contains("--stereo"))
        compat.compatibility006 = false
        let stereoTrack = compat.arguments(devices: mixed)!
        precondition(stereoTrack.contains("--track") && stereoTrack.contains("--stereo") && stereoTrack.contains("--buses"))
        compat.previewTrack = StereoBus.master.rawValue
        let master = compat.arguments(devices: mixed)!
        precondition(master.contains("--buses") && master.contains("--stereo"))
        compat.previewTrack = StereoBus.input.rawValue
        let input = compat.arguments(devices: mixed)!
        precondition(input.contains("--stereo") && input[input.firstIndex(of: "--bus")! + 1] == "input")
        let vb = Sampler(id: unit.id, ip: unit.ip, port: 2, vban: true)
        b.samplers = [unit, vb]
        b.route = Route()
        b.route.unit = unit
        b.route.compatibility006 = true
        b.choose(transport: .vban)
        precondition(b.matchingSamplers == [vb] && b.route.unit == nil && !b.canStart)
        precondition(!b.route.legacy && b.eligible.allSatisfy { $0.channels >= 40 })
        b.route.mode = .preview
        b.devices = Device.table(devices, driverName: "DriftNet SP-16", defaultName: "Test speakers")
        b.chooseDevice()
        b.select(unit)
        precondition(!b.canStart)
        b.select(vb)
        let autoVban = b.route.arguments(devices: b.devices)!
        precondition(autoVban[autoVban.firstIndex(of: "--latency-ms")! + 1] == "10")
        b.route.reserve = 2
        precondition(b.route.startReserve == 10)
        b.route.reserve = Route.adaptiveReserve
        precondition(autoVban.contains("--vban") && autoVban.contains("--stereo") &&
                     autoVban.contains("--source") && !autoVban.contains("--repair") &&
                     !autoVban.contains("--vban-identify"))
        b.route.input = .manual
        precondition(b.route.arguments(devices: b.devices)!.contains("--vban-identify"))
        b.route.streamName = "Stream1"
        let named = b.route.arguments(devices: b.devices)!
        precondition(named.contains("--vban-stream=Stream1") && !named.contains("--vban-identify"))
        precondition(b.route.previewBuses(devices: b.devices) == [.master])
        precondition(b.route.previewPairs == 1...4)
        b.route.previewTrack = 5
        precondition(!b.canStart)
        b.route.previewTrack = 0
        b.route.streamName = String(repeating: "a", count: 17)
        precondition(!b.canStart)
        b.choose(transport: .driftnet)
        precondition(b.route.legacy && b.matchingSamplers == [unit] && b.route.unit == nil)
        print("PASS — VBAN selection, matching peers, stream names and return to native routing")
        let found = Sampler(id: "0000000000000000", ip: "169.254.43.150", port: 52167)
        let second = Sampler(id: "1111111111111111", ip: "169.254.43.151", port: 52167)
        b.route = Route()
        b.devices = Device.table(devices, driverName: "DriftNet SP-16", defaultName: "Test speakers")
        b.route.mode = .preview
        b.chooseDevice()
        b.samplers = [found]
        b.autoSelectIfPossible()
        precondition(b.route.unit == found && !b.running)
        b.route.unit = nil
        b.samplers = [found, second]
        b.autoSelectIfPossible()
        precondition(b.route.unit == nil)
        b.samplers = [found]
        b.route.input = .manual
        b.autoSelectIfPossible()
        precondition(b.route.unit == nil)
        b.route.input = .auto
        b.samplers = []
        b.route = Route()
        b.devices = []
        print("PASS — automatic SP-16 selection with one unit; no guess with several or a manual route")
        b.route = Route()
        b.devices = []
        b.samplers = []
        print("PASS — stereo preview, explicit start, mix, 16 stereo solos and separate 16-, 22- and 40-channel routes, dry input preview")
    }

    // One of two SP-16s drops out: DriftNet waits for that one.
    @MainActor static func checkDropout(_ b: Bridge) {
        let first = Sampler(id: "0000000000000000", ip: "169.254.43.150", port: 52167)
        let second = Sampler(id: "1111111111111111", ip: "169.254.43.151", port: 52167)
        // A restart gives it a new ID, a new lease a new address, or both.
        let restarted = Sampler(id: "2222222222222222", ip: first.ip, port: 40000)
        let readdressed = Sampler(id: first.id, ip: "169.254.9.8", port: 52167)
        let moved = Sampler(id: "3333333333333333", ip: "169.254.9.9", port: 40000)
        b.route.mode = .preview
        func appears(_ units: [Sampler]) -> Sampler? {
            b.route.unit = nil
            b.samplers = units
            b.autoSelectIfPossible()
            return b.route.unit
        }
        precondition(appears([first, second]) == nil && appears([first]) == first)
        // However routing ends (lost, refused, no audio, Stop), the other one is no substitute.
        for end in [{ b.stop(lost: true) }, { b.stop() }, { b.stopByUser() }] {
            b.samplers = [first, second]
            b.select(first)
            b.running = true
            end()
            precondition(appears([second]) == nil && appears([second, moved]) == moved)
            precondition(appears([restarted, second]) == restarted && appears([second, readdressed]) == readdressed)
        }
        precondition(b.stopped)
        // The user's own choice counts from then on.
        b.samplers = [first, second]
        b.route.unit = nil
        b.select(second)
        precondition(!b.stopped && appears([second]) == second)
        // A new address that shows up before the silence counts as lost.
        b.samplers = [first, second]
        b.route.unit = nil
        b.select(first)
        b.running = true
        b.remember()
        b.samplers = [first, second, moved]
        b.stop(lost: true)
        precondition(appears([second, moved]) == moved)
        b.stopByUser()
        b.choose(transport: .vban)
        precondition(!b.stopped)
        print("PASS — the SP-16 in use is picked up again, never another one in its place")
    }

    @MainActor static func main() async throws {
        // Keep the results so far if a check below stops the process.
        setvbuf(stdout, nil, _IOLBF, 0)
        _ = NSApplication.shared
        checkDisplay()
        checkLease()
        var flow = FlowActivity(start: 0)
        flow.record(Meter(left: 1, right: 1), after: Meter(), at: 0)
        flow.record(Meter(left: 1, right: 2), after: Meter(left: 1, right: 1), at: 1)
        precondition(flow.missing(at: 1) == 5004)
        precondition(!flow.expired(at: 7.5) && flow.expired(at: 8.1))
        flow.record(Meter(left: 2, right: 3), after: Meter(left: 1, right: 2), at: 8.5)
        precondition(flow.missing(at: 8.5) == nil)
        var stereo = FlowActivity(start: 0)
        stereo.record(Meter(left: 1, right: 1, busPackets: 1, stereoPackets: 1), after: Meter(), at: 0)
        stereo.record(Meter(left: 2, right: 2, busPackets: 2, stereoPackets: 1),
                      after: Meter(left: 1, right: 1, busPackets: 1, stereoPackets: 1), at: 0.5)
        precondition(stereo.missing(at: 0.5) == 5010)
        stereo.record(Meter(left: 3, right: 3, busPackets: 2, stereoPackets: 2),
                      after: Meter(left: 2, right: 2, busPackets: 2, stereoPackets: 1), at: 0.9)
        precondition(stereo.missing(at: 0.9) == 5008)
        // A track preview plays no bus. It must still notice the other ports.
        precondition(stereo.missing(at: 0.9, needsBuses: false) == nil)
        precondition(stereo.missing(at: 1.3, needsBuses: false) == nil) // nothing arrives at all: not a missing port
        stereo.record(Meter(left: 4, right: 4, busPackets: 3, stereoPackets: 3),
                      after: Meter(left: 3, right: 3, busPackets: 2, stereoPackets: 2), at: 1.0)
        precondition(stereo.missing(at: 1.0) == nil)
        // A mono-layout sender never uses UDP 5010 or 5012.
        var mono = FlowActivity(start: 0)
        mono.record(Meter(left: 1, right: 1, busPackets: 1, stereoPackets: 0), after: Meter(), at: 0)
        mono.record(Meter(left: 2, right: 2, busPackets: 2, stereoPackets: 0),
                    after: Meter(left: 1, right: 1, busPackets: 1, stereoPackets: 0), at: 0.5)
        precondition(mono.missing(at: 0.5) == 5010)
        precondition(Meter(stereoPackets: 1).stereoLayout && !Meter(stereoPackets: 0).stereoLayout && !Meter().stereoLayout)
        var update = ReceiverUpdate()
        func meterLine(_ lower: Int, _ upper: Int) -> String {
            "M1 \(lower) \(upper) 0 0 0 0 0 128 0 0 64" + String(repeating: " 0", count: 16)
        }
        let (updates, mailbox) = AsyncStream<ReceiverUpdate>.makeStream(bufferingPolicy: .bufferingNewest(1))
        precondition(update.append(["DriftNet scheduler fallback", meterLine(1, 1)], at: 0))
        mailbox.yield(update)
        precondition(update.append([meterLine(1, 2)], at: 1))
        mailbox.yield(update)
        mailbox.finish()
        var snapshots = 0
        for await latest in updates {
            snapshots += 1
            precondition(latest.meter?.right == 2 && latest.message != nil)
            precondition(latest.flow.missing(at: 1) == 5004)
        }
        precondition(snapshots == 1)
        print("PASS — stalled UI receives the newest meter, port activity and helper diagnostic")
        let mock = Device.table("2\t48000\tStereo\n16\t48000\tLoop\n")
        var config = Route(device: "Stereo", input: .manual)
        precondition(config.arguments(devices: mock) == nil)
        config.device = "Loop"
        let args = config.arguments(devices: mock)!
        precondition(args.contains("--multichannel") && args.contains("--device-exact"))
        precondition(!args.contains("--silent") && !args.contains("--device-frames"))
        config.input = .multicast
        precondition(config.arguments(devices: mock) == nil)
        config.ip = "10.0.1.5"
        let group = config.arguments(devices: mock)!
        precondition(group.contains("239.16.0.16") && group.contains("10.0.1.5"))
        precondition(Device.table("16\t48000\tLoop\n16\t48000\tLoop\n").isEmpty)
        var lines = Lines()
        precondition(lines.append(Data("M1 a".utf8)).isEmpty)
        precondition(lines.append(Data("b\nc\nd".utf8)) == ["M1 ab", "c"])
        precondition(Meter.parse("M1 garbage") == nil)
        let meter = " 0 0 0 0 0 0 0 128 0 0 64" + String(repeating: " 0", count: 16)
        precondition(Meter.parse("M1" + meter)?.reserveMS == nil)
        precondition(Meter.parse("M2" + meter + " 6")?.reserveMS == 6)
        precondition(Meter.parse("M2" + meter) == nil && Meter.parse("M2" + meter + " 101") == nil)
        let extendedMeter = "M3" + meter + String(repeating: " 0.75", count: 6)
        precondition(Meter.parse(extendedMeter + " 0 88 48")?.busMissing == 48)
        precondition(Meter.parse(extendedMeter + " 4 0 4800")?.errors == false)
        precondition(Meter.parse(extendedMeter + " 4 12 0")?.peaks.count == 22)
        precondition(Meter.parse(extendedMeter + " 4 -1 0") == nil && Meter.parse(extendedMeter + " 0 1") == nil)
        let stereoMeter = "M4" + meter + String(repeating: " 0.75", count: 22) + " 0.5 0.25"
        precondition(stereoMeter.split(separator: " ").count + 5 == 57)
        precondition(Meter.parse(stereoMeter + " 4 90 0 90 0")?.peaks.count == 40)
        precondition(Meter.parse(stereoMeter + " 4 90 0 90 0")?.peaks.allSatisfy({ $0 == 0 || $0 == 0.75 || $0 == 0.5 || $0 == 0.25 }) == true)
        precondition(Meter.parse(stereoMeter + " 4 90 0 90 0")?.peaks[38...] == [0.5, 0.25])
        precondition(Meter.parse(stereoMeter + " 4 90 0 90 0")?.stereoPackets == 90)
        precondition(Meter.parse(stereoMeter + " 4 91 0 90 0")?.busPackets == 91)
        precondition(Meter.parse(stereoMeter + " 0 90 0 90 0")?.reserveMS == nil)
        precondition(Meter.parse(stereoMeter + " 6 90 0 90 0")?.reserveMS == 6)
        precondition(Meter.parse(stereoMeter + " 4 90 0 90 96")?.stereoMissing == 96)
        let repairMeter = "M6" + stereoMeter.dropFirst(2) + " 4 90 0 90 0"
        precondition(Meter.parse(repairMeter + " 7 3")?.repaired == 7 && Meter.parse(repairMeter + " 7 3")?.pauses == 3)
        precondition(Meter.parse(repairMeter + " 7 3")?.errors == false)
        for bad in ["", " 7", " -1 0", " 7 -1", " x 0", " 7 7 7"] { precondition(Meter.parse(repairMeter + bad) == nil) }
        precondition(Meter.parse(stereoMeter + " 4 90 0 90 96")?.errors == true)
        // Nothing counted on UDP 5010 or 5012 means the mono layout, not
        // missing audio. Gaps without packets mean a stereo sender whose
        // 5010 and 5012 are blocked: tracks 9–16 are silent.
        precondition(Meter.parse(stereoMeter + " 4 90 0 0 0").map { !$0.stereoLayout && !$0.errors } == true)
        precondition(Meter.parse(stereoMeter + " 4 90 0 0 4800").map { $0.stereoLayout && $0.errors && $0.stereoMissing == 4800 } == true)
        // The former 38-peak line is no longer accepted.
        precondition(Meter.parse("M4" + meter + String(repeating: " 0.75", count: 22) + " 4 90 0 90 0") == nil)
        precondition(Meter.parse(stereoMeter + " 4 0 4800 0 4800")?.busMissing == 0)
        for bad in [" 4 90 0 -1 0", " 4 90 0 90", " 4 90 0 90 0 0", " 1 90 0 90 0", " 101 90 0 90 0"] {
            precondition(Meter.parse(stereoMeter + bad) == nil)
        }
        precondition(Meter.parse("M3" + meter + String(repeating: " 0.75", count: 22) + " 4 90 0") == nil)
        precondition(Route().reserve == Route.adaptiveReserve)
        let home = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let key = "DriftNetTest-" + UUID().uuidString
        let settings = UserDefaults(suiteName: key)!
        defer { settings.removePersistentDomain(forName: key) }
        let helper = home.appendingPathComponent("out/DriftNet.app/Contents/MacOS/driftnet-rx")
        // 0.3.8 saved its 5 ms default on every start. Move it to Adaptive once.
        settings.set(5, forKey: "reserve")
        let b = Bridge(helper: helper, defaults: settings, local: true)
        precondition(b.route.reserve == Route.adaptiveReserve)
        settings.set(5, forKey: "reserve")
        precondition(Bridge(helper: helper, defaults: settings, local: true).route.reserve == 5)
        settings.set(8, forKey: "reserve")
        settings.removeObject(forKey: "adaptiveDefault")
        precondition(Bridge(helper: helper, defaults: settings, local: true).route.reserve == 8)
        // What the Mac learned raises the start until another value is chosen.
        settings.set(11, forKey: "neededReserve")
        let taught = Bridge(helper: helper, defaults: settings, local: true)
        precondition(taught.route.reserve == 8 && taught.route.startReserve == 11)
        taught.choose(reserve: 8)
        precondition(taught.route.startReserve == 11)
        taught.choose(reserve: 10)
        precondition(taught.route.startReserve == 10 && settings.integer(forKey: "neededReserve") == 0)
        precondition(taught.route.fixedReserves.first == 2)
        taught.choose(reserve: 2)
        precondition(taught.route.startReserve == 2)
        precondition(Bridge(helper: helper, defaults: settings, local: true).route.startReserve == 2)
        settings.set(9, forKey: "vbanNeededReserve")
        taught.choose(transport: .vban)
        precondition(taught.route.fixedReserves.first == 4 && !taught.route.fixedReserves.contains(2))
        precondition(taught.route.reserve == Route.adaptiveReserve && taught.route.startReserve == 10)
        taught.choose(reserve: 2)
        precondition(taught.route.reserve == Route.adaptiveReserve && taught.route.learned == 9)
        settings.set(true, forKey: "vban")
        settings.set(2, forKey: "vbanReserve")
        let upgraded = Bridge(helper: helper, defaults: settings, local: true)
        precondition(upgraded.route.vban && upgraded.route.startReserve == 10)
        taught.choose(reserve: 4)
        precondition(taught.route.startReserve == 4 && settings.integer(forKey: "vbanNeededReserve") == 0)
        precondition(settings.integer(forKey: "reserve") == 2)
        settings.set(12, forKey: "vbanNeededReserve")
        let reopened = Bridge(helper: helper, defaults: settings, local: true)
        precondition(reopened.route.reserve == 4 && reopened.route.startReserve == 12)
        reopened.choose(transport: .driftnet)
        precondition(reopened.route.startReserve == 2)
        reopened.choose(transport: .vban)
        precondition(reopened.route.reserve == 4 && reopened.route.startReserve == 12)
        reopened.choose(reserve: Route.adaptiveReserve)
        precondition(reopened.route.startReserve == 10)
        reopened.choose(transport: .driftnet)
        precondition(reopened.route.startReserve == 2)
        print("PASS — separate saved reserves, legacy 2 ms migration and VBAN Adaptive at 10 ms")
        settings.removeObject(forKey: "vban")
        settings.removeObject(forKey: "vbanReserve")
        settings.removeObject(forKey: "vbanNeededReserve")
        settings.set(3, forKey: "reserve")
        precondition(Bridge(helper: helper, defaults: settings, local: true).route.startReserve == 8)
        settings.removeObject(forKey: "reserve")
        try await checkHistory()
        checkPreview(b, settings: settings)
        checkDropout(Bridge(helper: helper, defaults: settings, local: true))
        checkDriver(home)
        let table = "16\t48000\tOther 16\n16\t48000\tOTHER 16\n16\t48000\tDriftNet SP-16\n"
        for name in ["Other 16", "OTHER 16", "DriftNet SP-16"] {
            b.devices = Device.table(table, driverName: name)
            b.chooseDevice()
            precondition(b.route.device == name && b.devices.filter(\.isDriver).count == 1)
            var testRoute = b.route
            testRoute.input = .manual
            let args = testRoute.arguments(devices: b.devices)!
            precondition(args[args.firstIndex(of: "--device")! + 1] == name)
        }
        b.devices = Device.table("32\t96000\tDriftNet SP-16\n16\t48000\tOther 16\n", driverName: "Other 16")
        b.chooseDevice()
        precondition(b.route.device == "Other 16")
        for channels in [16, 22, 40] {
            b.devices = Device.table("\(channels)\t48000\tDriftNet SP-16\n", driverName: "DriftNet SP-16")
            b.chooseDevice()
            precondition(b.route.device == "DriftNet SP-16" && b.devices.first?.isDriver == true)
        }
        for unknown in [Device.table(table), Device.table(table + table, driverName: "DriftNet SP-16"),
                        Device.table("16\t44100\tDriftNet SP-16\n", driverName: "DriftNet SP-16"),
                        Device.table("40\t44100\tDriftNet SP-16\n", driverName: "DriftNet SP-16"),
                        Device.table("38\t48000\tDriftNet SP-16\n", driverName: "DriftNet SP-16"),
                        Device.table("32\t48000\tDriftNet SP-16\n", driverName: "DriftNet SP-16")] {
            b.devices = unknown
            b.chooseDevice()
            precondition(b.route.device.isEmpty)
        }
        // A unit that announces itself in both words is answered in the
        // current one; a unit of an earlier release only in its own.
        precondition(Discovery.choose(nil, heard: Discovery.olderWord) == Discovery.olderWord)
        precondition(Discovery.choose(Discovery.olderWord, heard: Discovery.word) == Discovery.word)
        precondition(Discovery.choose(Discovery.word, heard: Discovery.olderWord) == Discovery.word)
        precondition(Discovery.choose(nil, heard: Discovery.word) == Discovery.word)
        // Settings of the app's earlier ID come over once, never over newer ones.
        let older = "DriftNetTest-older-" + UUID().uuidString, newer = "DriftNetTest-newer-" + UUID().uuidString
        let olderSettings = UserDefaults(suiteName: older)!, newerSettings = UserDefaults(suiteName: newer)!
        defer { olderSettings.removePersistentDomain(forName: older); newerSettings.removePersistentDomain(forName: newer) }
        olderSettings.set(12, forKey: "reserve")
        olderSettings.set("en8", forKey: "interface")
        olderSettings.synchronize()
        newerSettings.set("en9", forKey: "interface")
        Bridge.carryOver(from: older, into: newerSettings)
        precondition(newerSettings.integer(forKey: "reserve") == 12 && newerSettings.string(forKey: "interface") == "en9")
        // Only once: a setting removed later is not brought back.
        newerSettings.removeObject(forKey: "reserve")
        Bridge.carryOver(from: older, into: newerSettings)
        precondition(newerSettings.object(forKey: "reserve") == nil)
        print("PASS — the greeting word for current and earlier SP-16 releases, settings carried over once")
        print("PASS — the driver found by its ID among similar names, exact output and format selection")
        // --older-word: the SP-16 of an earlier release, which knows only the older word.
        b.route.mode = .silent
        let vban = CommandLine.arguments.contains("--vban")
        if vban { b.choose(transport: .vban) }
        let olderWord = CommandLine.arguments.contains("--older-word")
        let word = vban ? Discovery.vbanWord : olderWord ? Discovery.olderWord : Discovery.word
        let alternateWord = vban ? Discovery.word : Discovery.vbanWord
        let sender = ControlPort(port: 0, local: true)!
        let other = ControlPort(port: 0, local: true)!
        let mac = Sampler(id: "", ip: "127.0.0.1", port: ControlPort.service)
        let unit = Sampler(id: "1234567890abcdef", ip: mac.ip, port: sender.port, vban: vban)
        let keyText = "fedcba0987654321"
        precondition(b.discoveryAvailable && b.route.input == .auto)
        sender.send(word + " SP16 bad", to: mac)
        sender.send(word + " SP16 " + unit.id, to: mac)
        sender.send(word + " SP16 " + unit.id, to: mac)
        var advertised = Set([unit])
        if !olderWord {
            sender.send(alternateWord + " SP16 " + unit.id, to: mac)
            advertised.insert(Sampler(id: unit.id, ip: unit.ip, port: unit.port, vban: !vban))
        }
        let requested = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("--") }) ?? "adaptive"
        let reserve = requested == "adaptive" ? Route.adaptiveReserve : Int(requested) ?? 0
        guard reserve == Route.adaptiveReserve || (b.route.minimumReserve...100).contains(reserve) else { exit(1) }
        print("Testing reserve", requested)
        // CI uses 100 ms on shared runners. Use the learned floor for
        // off-menu test values so SwiftUI always has a valid selection.
        if reserve == Route.adaptiveReserve || b.route.fixedReserves.contains(reserve) {
            b.route.reserve = reserve
            b.route.learned = 0
        } else {
            b.route.reserve = reserve >= b.route.adaptiveStart ? Route.adaptiveReserve : b.route.minimumReserve
            b.route.learned = reserve
        }
        precondition(b.route.startReserve == (reserve == Route.adaptiveReserve ? b.route.adaptiveStart : reserve))
        b.refresh()
        for _ in 0..<100 where b.scanning { try await Task.sleep(nanoseconds: 50_000_000) }
        guard !b.devices.isEmpty else { fatalError("No outputs \(b.message)") }
        print("Devices", b.devices.map { $0.label })
        if b.eligible.isEmpty { precondition(!b.canStart) }
        b.chooseDevice()
        b.interfaces = [Endpoint(name: "Loopback", address: "127.0.0.1")]
        b.route.ip = "127.0.0.1"
        for _ in 0..<160 where !(Set(b.samplers) == advertised && b.route.unit == unit && b.running) {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        // One compatible SP-16 on the link is selected and started without
        // a click; its SELECT challenge follows as soon as the receiver runs.
        precondition(Set(b.samplers) == advertised && b.matchingSamplers == [unit] &&
                     b.route.unit == unit && b.running &&
                     b.route.arguments(devices: b.devices)!.contains("--source"))
        defer { b.stop() }
        for _ in 0..<100 where b.meter.quantum == 0 && b.running { try await Task.sleep(nanoseconds: 50_000_000) }
        guard b.running && b.meter.quantum > 0 else { fatalError("No callback \(b.message)") }
        precondition(b.meter.reserveMS == b.route.startReserve)
        func awaitPacket(_ expected: String) async throws {
            for _ in 0..<60 {
                if let (msg, ip, port) = sender.read(), msg == expected && ip == mac.ip && port == mac.port { return }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            fatalError("Missing control packet: \(expected)")
        }
        try await awaitPacket(word + " SELECT " + unit.id)
        let offer = word + " OFFER " + unit.id + " " + keyText
        other.send(offer, to: mac)
        sender.send(word + " OFFER " + unit.id + " bad", to: mac)
        if !olderWord { sender.send(alternateWord + " OFFER " + unit.id + " " + keyText, to: mac) }
        try await Task.sleep(nanoseconds: 250_000_000)
        precondition(sender.read() == nil && other.read() == nil)
        sender.send(offer, to: mac)
        if !vban {
            try await awaitPacket(word + " BUSES " + keyText)
            try await awaitPacket(word + " STEREO " + keyText)
            try await awaitPacket(word + " NATIVE " + keyText)
            try await awaitPacket(word + " REPAIR " + keyText)
        }
        try await awaitPacket(word + " PLAY " + keyText)
        print("PASS — automatic discovery, selection, challenge and source filtering")
        let source = Process()
        source.executableURL = home.appendingPathComponent("protocol/tx/driftnet-tx")
        // Default: 16 stereo tracks, the buses and the dry input at the SP-16's
        // own 44.1 kHz (-N). --stereo48 sends them at 48 kHz, as for 0.4.0.
        // --bus-source sends 0.3.8-era mono tracks and buses, --legacy-source
        // tracks alone.
        let legacy = CommandLine.arguments.contains("--legacy-source")
        let busSource = CommandLine.arguments.contains("--bus-source")
        let stereoSource = !legacy && !busSource
        precondition(!legacy || !busSource)
        source.arguments = ["-g", "127.0.0.1", "-p", "5004", "-s", "-d", "19"]
        if !legacy { source.arguments?.append("-B") }
        let native = stereoSource && !CommandLine.arguments.contains("--stereo48")
        if stereoSource { source.arguments?.append(native ? "-N" : "-S") }
        // 48-frame packets: 1000 a second at 48 kHz, 918.75 at 44.1 kHz. The
        // sender's outages last nine seconds.
        let gapPackets = native ? 8269 : 9000
        let fullRun = native ? 12800 : 14000
        if !CommandLine.arguments.contains("--ordinary-source") { source.arguments?.append("-R") }
        // --flow-gap drops UDP 5006, --bus-gap UDP 5008 and --stereo-gap
        // UDP 5010 and 5012, each from second 4 to 13.
        let busGap = CommandLine.arguments.contains("--bus-gap")
        let stereoGap = CommandLine.arguments.contains("--stereo-gap")
        let flowGap = CommandLine.arguments.contains("--flow-gap")
        let gap = flowGap || busGap || stereoGap
        precondition(!legacy || !gap)
        precondition([flowGap, busGap, stereoGap].filter { $0 }.count <= 1 && (!stereoGap || stereoSource))
        // Repair packets as from DriftOS. --loss drops one packet every 50
        // ticks, each flow in turn.
        let loss = CommandLine.arguments.contains("--loss")
        precondition(!loss || (stereoSource && !gap))
        if vban {
            precondition(native && !gap && !loss)
            source.arguments = ["-g", "127.0.0.1", "-V", "-d", "19", "-R"]
        } else if native && !gap { source.arguments?.append("-P") }
        if loss { source.arguments? += ["-X", "50"] + (native ? [] : ["-P"]) }
        if gap { source.arguments?.append(busGap ? "-H" : stereoGap ? "-K" : "-G") }
        // Every test channel carries a tone at 0.8: true L/R tracks in the
        // stereo layout, or the mono track on both channels of its pair.
        // Inputs 39–40 (the dry input) exist only in the stereo layout.
        func expected(_ index: Int, _ value: Double) -> Bool {
            let live = value > 0.79 && value < 0.81
            if index >= 38 { return stereoSource ? live : value == 0 }
            if index >= 32 { return legacy ? value == 0 : live }
            return live
        }
        // The stereo layout carries four tracks per flow: UDP 5006 holds
        // tracks 5–8 (inputs 9–16). The mono layout puts tracks 9–16 there.
        let muted = busGap ? 32..<40 : stereoGap ? 16..<32 : stereoSource ? 8..<16 : 16..<32
        let gapPort = busGap ? 5008 : stereoGap ? 5010 : 5006
        let idlePort: Int? = legacy ? 5008 : busSource ? 5010 : nil
        try source.run()
        defer { if source.isRunning { source.terminate() } }
        var renderedView: NSView?
        var captured = false
        var maxPeaks = [Double](repeating: 0, count: 40)
        // End the measurement while the source is still running. A stopped
        // transmitter intentionally drains the last partial device buffer.
        let start = ProcessInfo.processInfo.systemUptime
        let stall = CommandLine.arguments.contains("--stall-ui")
        // A 4.5 s UI hold consumes half the 9 s outage. Observe at the
        // meter's 50 ms cadence in the combined trial so we can still
        // check 60 surviving snapshots outside the hold.
        let stepsPerSecond = gap && stall ? 20 : 10
        var step = 0, surviving = 0, lastSurvivingPacket = 0
        while ProcessInfo.processInfo.systemUptime - start < 15.1 {
            step += 1
            try await Task.sleep(nanoseconds: UInt64(1_000_000_000 / stepsPerSecond))
            if gap && b.missingPort == gapPort && b.receiving && b.meter.left > lastSurvivingPacket &&
                b.meter.peaks.count == 40 && b.meter.peaks.enumerated().allSatisfy({ index, value in
                    muted.contains(index) ? value == 0 : expected(index, value)
                }) {
                surviving += 1
                lastSurvivingPacket = b.meter.left
            }
            maxPeaks = zip(maxPeaks, b.meter.peaks).map(max)
            if step == 5 * stepsPerSecond && stall {
                while sender.read() != nil {}
                holdUI()
                var count = 0
                while let (msg, _, _) = sender.read() {
                    if msg == word + " PLAY " + keyText { count += 1 }
                }
                precondition(count >= 4)
                print("PASS — UI held for 4.5 seconds with", count, "renewals")
            }
            if step == 3 * stepsPerSecond && b.receiving {
                let view = NSHostingView(rootView: Content(bridge: b).environment(\.colorScheme, .dark))
                renderedView = view
                view.appearance = NSAppearance(named: .darkAqua)
                view.frame = CGRect(origin: .zero, size: view.fittingSize)
                view.layoutSubtreeIfNeeded()
                if let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: image)
                    try image.representation(using: .png, properties: [:])?
                        .write(to: home.appendingPathComponent("out/DriftNet.png"))
                    captured = true
                }
                let panel = NSHostingView(rootView: DriverPanel(bridge: b) {}.environment(\.colorScheme, .dark)
                    .background(Color(white: 0.16)))
                panel.appearance = NSAppearance(named: .darkAqua)
                panel.frame = CGRect(origin: .zero, size: panel.fittingSize)
                panel.layoutSubtreeIfNeeded()
                if let image = panel.bitmapImageRepForCachingDisplay(in: panel.bounds) {
                    panel.cacheDisplay(in: panel.bounds, to: image)
                    try image.representation(using: .png, properties: [:])?
                        .write(to: home.appendingPathComponent("out/AudioDriver.png"))
                }
            }
        }
        let report = b.meter
        print("Scheduler", b.message.isEmpty ? "no fallback reported" : b.message)
        let stillSending = source.isRunning
        defer { withExtendedLifetime(renderedView) {} }
        print("Pairs", min(report.left, report.right), "frames", report.frames, "quantum", report.quantum,
              "under", report.under, "overflow", report.overflow, "missing", report.missing, "late", report.late,
              "resets", report.resets, "extra ms", report.catchup, "peak ppm", report.ppm,
              "reserve", report.reserveMS ?? reserve, "ms")
        print("Bus packets", report.busPackets ?? 0, "bus gaps", report.busMissing,
              "stereo packets", report.stereoPackets ?? 0, "stereo gaps", report.stereoMissing)
        // Keep the report if a check below stops the process.
        fflush(stdout)
        precondition(maxPeaks.count == 40 && report.peaks.count == 40)
        // Every tick that reached the Mac also brought its other packets. A
        // sender that was slow to launch sends fewer ticks, not fewer flows.
        let ticks = max(report.left, report.right)
        precondition(ticks >= fullRun)
        if legacy {
            precondition(report.busPackets == 0 && report.stereoPackets == 0 && b.missingPort == 5008)
            print("PASS — legacy sender kept all 16 tracks active on both sides of each pair and the bus channels silent")
        } else {
            precondition((report.busPackets ?? 0) >= (busGap ? ticks - gapPackets - 100 : ticks - 50))
        }
        if busSource {
            precondition(report.stereoPackets == 0 && !report.stereoLayout && b.missingPort == 5010)
            print("PASS — mono-layout sender kept each track on both channels of its pair, all three buses and a silent dry input")
        } else if stereoSource {
            // Two flows, one packet each per millisecond.
            precondition(report.stereoLayout && (report.stereoPackets ?? 0) >= 2 * (stereoGap ? ticks - gapPackets - 100 : ticks - 50))
            precondition(report.stereoMissing == (stereoGap ? 2 * gapPackets * 48 : 0) || (gap && !stereoGap))
        }
        precondition(report.busMissing == (busGap ? gapPackets * 48 : 0))
        // Each fifth loss or so hits the repair packet itself. Without --loss
        // a shared virtual machine that stalls can still drop a few packets.
        print("Repaired", report.repaired)
        precondition(loss ? report.repaired > fullRun / 100 : report.repaired < fullRun / 100)
        if loss { print("PASS — rebuilt", report.repaired, "lost packets") }
        print("All 40 peaks", maxPeaks)
        print("Rendered window", captured)
        guard stillSending && b.running && b.receiving && min(report.left, report.right) >= (flowGap ? 4000 : fullRun) && report.frames > 0 &&
              maxPeaks.enumerated().allSatisfy(expected) else { print("Lost stream", b.running, b.message); b.stop(); exit(1) }
        if gap {
            precondition(surviving >= 60 && b.missingPort == idlePort)
            precondition(report.missing == (flowGap ? gapPackets * 48 : 0) && report.resets == 0)
            precondition(report.peaks.enumerated().allSatisfy(expected))
            let lost = busGap ? "bus and dry input flow (UDP 5008)" : stereoGap ? "tracks 9–16 flows (UDP 5010 and 5012)" :
                stereoSource ? "tracks 5–8 flow (UDP 5006)" : "tracks 9–16 flow (UDP 5006)"
            print("PASS — the other flows continued during a nine-second outage of the \(lost), then all 40 channels recovered")
        }
        var renewals = 0
        while let (text, _, _) = sender.read() {
            if text == word + " PLAY " + keyText { renewals += 1 }
        }
        precondition(renewals >= (stall ? 3 : 10))
        b.stop()
        try await awaitPacket(word + " STOP " + keyText)
        print("PASS — renewals", renewals, "and explicit disconnect")
        source.waitUntilExit()
        try await Task.sleep(nanoseconds: 300_000_000)
        precondition(!b.running && !b.receiving)
        b.route.input = .manual
        if vban {
            precondition(Bridge(helper: helper, defaults: settings, local: true).route.vban)
            b.choose(transport: .driftnet)
            precondition(!b.route.vban && b.route.unit == nil)
        }
        // Keep the real receiver restart and meter check on the development Mac
        // without reopening CoreAudio while a system audio tap may be changing.
        b.smokeClockedOutput = ProcessInfo.processInfo.environment["DRIFTNET_SMOKE_CLOCKED_RESTART"] == "1"
            && !CommandLine.arguments.contains("--coreaudio-restart")
        let restartOutput = b.smokeClockedOutput ? "clocked receiver output" : "CoreAudio"
        print("Restart output:", restartOutput)
        let restartAt = ProcessInfo.processInfo.systemUptime
        b.start()
        for _ in 0..<100 where b.meter.quantum == 0 && b.running { try await Task.sleep(nanoseconds: 50_000_000) }
        let restartMS = Int((ProcessInfo.processInfo.systemUptime - restartAt) * 1000)
        guard b.running && !b.receiving && b.meter.quantum > 0 else {
            fatalError("\(restartOutput) restart failed after \(restartMS) ms, running \(b.running), quantum \(b.meter.quantum) \(b.message)")
        }
        print("Restart callback ready in", restartMS, "ms")
        b.stop()
        print("PASS — selection, meter activity, stop and restart")
        if !CommandLine.arguments.contains(where: { $0.hasPrefix("--") }) {
            try await checkReturn(b, sender: sender, unit: unit, mac: mac, home: home)
        }
        if gap && report.under == 0 && report.overflow == 0 && report.late == 0 && report.catchup == 0 {
            print("PASS — no extra clock correction during the flow outage")
        } else {
            if report.errors { print("FAIL — discontinuous playout"); exit(2) }
            print("PASS — continuous playout")
        }
        print("PASS — smoke test complete")
    }
}
