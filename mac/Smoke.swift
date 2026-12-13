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
        precondition(!WebDisplay.isPairingPage(Data(title.utf8)))
        precondition(WebDisplay.isPairingPage(Data((title + " X-Drift-Client X-Drift-Code").utf8)))
        print("PASS — display selection, fixed IPv4 endpoint and pairing page detection")
    }

    // Check audible preview arguments without starting playback on a real output.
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
                     mix.contains("--preview"))
        precondition(mix[mix.firstIndex(of: "--device")! + 1] == "Test speakers")
        precondition(mix[mix.firstIndex(of: "--source")! + 1] == unit.ip)
        precondition(!mix.contains("--silent") && !mix.contains("--multichannel") &&
                     !mix.contains("--track") && !mix.contains("--device-frames"))
        for n in 1...16 {
            b.route.previewTrack = n
            precondition(b.route.arguments(devices: b.devices) == mix + ["--track", String(n)])
        }
        b.route.previewTrack = 17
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
        b.route.mode = .silent
        b.chooseDevice()
        let silent = b.route.arguments(devices: b.devices)!
        precondition(silent.contains("--silent") && !silent.contains("--track") && !silent.contains("--preview"))
        precondition(!silent.contains("--max-latency-ms"))
        b.route.reserve = Route.adaptiveReserve
        let adaptive = b.route.arguments(devices: b.devices)!
        precondition(adaptive[adaptive.firstIndex(of: "--latency-ms")! + 1] == "4")
        precondition(adaptive[adaptive.firstIndex(of: "--max-latency-ms")! + 1] == "8")
        b.route = Route()
        b.devices = []
        b.samplers = []
        print("PASS — stereo preview, explicit start, mix, 16 solos and separate DAW and silent routes")
    }

    @MainActor static func main() async throws {
        _ = NSApplication.shared
        checkDisplay()
        var flow = FlowActivity(start: 0)
        flow.record(Meter(left: 1, right: 1), after: Meter(), at: 0)
        flow.record(Meter(left: 1, right: 2), after: Meter(left: 1, right: 1), at: 1)
        precondition(flow.missing(at: 1) == 5004)
        precondition(!flow.expired(at: 7.5) && flow.expired(at: 8.1))
        flow.record(Meter(left: 2, right: 3), after: Meter(left: 1, right: 2), at: 8.5)
        precondition(flow.missing(at: 8.5) == nil)
        var update = ReceiverUpdate()
        func meterLine(_ lower: Int, _ upper: Int) -> String {
            "M1 \(lower) \(upper) 0 0 0 0 0 128 0 0 64" + String(repeating: " 0", count: 16)
        }
        let (updates, mailbox) = AsyncStream<ReceiverUpdate>.makeStream(bufferingPolicy: .bufferingNewest(1))
        precondition(update.append(["SPante scheduler fallback", meterLine(1, 1)], at: 0))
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
        let home = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let key = "DriftNetTest-" + UUID().uuidString
        let settings = UserDefaults(suiteName: key)!
        defer { settings.removePersistentDomain(forName: key) }
        let helper = home.appendingPathComponent("out/DriftNet.app/Contents/MacOS/spante-rx")
        let b = Bridge(helper: helper, defaults: settings, local: true)
        checkPreview(b, settings: settings)
        let table = "16\t48000\tSpante 16\n16\t48000\tSPante 16\n16\t48000\tDriftNet SP-16\n"
        for name in ["Spante 16", "SPante 16", "DriftNet SP-16"] {
            b.devices = Device.table(table, driverName: name)
            b.chooseDevice()
            precondition(b.route.device == name && b.devices.filter(\.isDriver).count == 1)
            var testRoute = b.route
            testRoute.input = .manual
            let args = testRoute.arguments(devices: b.devices)!
            precondition(args[args.firstIndex(of: "--device")! + 1] == name)
        }
        b.devices = Device.table("32\t96000\tDriftNet SP-16\n16\t48000\tSpante 16\n", driverName: "Spante 16")
        b.chooseDevice()
        precondition(b.route.device == "Spante 16")
        for unknown in [Device.table(table), Device.table(table + table, driverName: "DriftNet SP-16"),
                        Device.table("16\t44100\tDriftNet SP-16\n", driverName: "DriftNet SP-16"),
                        Device.table("32\t48000\tDriftNet SP-16\n", driverName: "DriftNet SP-16")] {
            b.devices = unknown
            b.chooseDevice()
            precondition(b.route.device.isEmpty)
        }
        print("PASS — current DriftNet SP-16 and legacy SPante 16 names, exact output and format selection")
        let sender = ControlPort(port: 0, local: true)!
        let other = ControlPort(port: 0, local: true)!
        let mac = Sampler(id: "", ip: "127.0.0.1", port: ControlPort.service)
        let unit = Sampler(id: "1234567890abcdef", ip: mac.ip, port: sender.port)
        let keyText = "fedcba0987654321"
        precondition(b.discoveryAvailable && b.route.input == .auto)
        sender.send("SPANTE1 SP16 bad", to: mac)
        sender.send("SPANTE1 SP16 " + unit.id, to: mac)
        sender.send("SPANTE1 SP16 " + unit.id, to: mac)
        b.refresh()
        for _ in 0..<100 where b.scanning { try await Task.sleep(nanoseconds: 50_000_000) }
        guard !b.devices.isEmpty else { fatalError("No outputs \(b.message)") }
        print("Devices", b.devices.map { $0.label })
        if b.eligible.isEmpty { precondition(!b.canStart) }
        let requested = CommandLine.arguments.dropFirst().first ?? "5"
        let reserve = requested == "adaptive" ? Route.adaptiveReserve : Int(requested) ?? 0
        guard reserve == Route.adaptiveReserve || (2...100).contains(reserve) else { exit(1) }
        print("Testing reserve", requested)
        b.route.reserve = reserve
        b.route.mode = .silent
        b.chooseDevice()
        b.interfaces = [Endpoint(name: "Loopback", address: "127.0.0.1")]
        b.route.ip = "127.0.0.1"
        for _ in 0..<60 where b.samplers.isEmpty { try await Task.sleep(nanoseconds: 50_000_000) }
        precondition(b.samplers == [unit] && !b.canStart && sender.read() == nil)
        b.select(unit)
        precondition(b.running && b.route.arguments(devices: b.devices)!.contains("--source"))
        defer { b.stop() }
        for _ in 0..<100 where b.meter.quantum == 0 && b.running { try await Task.sleep(nanoseconds: 50_000_000) }
        guard b.running && b.meter.quantum > 0 else { fatalError("No callback \(b.message)") }
        precondition(b.meter.reserveMS == (reserve == Route.adaptiveReserve ? Route.adaptiveStart : nil))
        func awaitPacket(_ expected: String) async throws {
            for _ in 0..<60 {
                if let (msg, ip, port) = sender.read(), msg == expected && ip == mac.ip && port == mac.port { return }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            fatalError("Missing control packet: \(expected)")
        }
        try await awaitPacket("SPANTE1 SELECT " + unit.id)
        let offer = "SPANTE1 OFFER " + unit.id + " " + keyText
        other.send(offer, to: mac)
        sender.send("SPANTE1 OFFER " + unit.id + " bad", to: mac)
        try await Task.sleep(nanoseconds: 250_000_000)
        precondition(sender.read() == nil && other.read() == nil)
        sender.send(offer, to: mac)
        try await awaitPacket("SPANTE1 PLAY " + keyText)
        print("PASS — automatic discovery, selection, challenge and source filtering")
        let source = Process()
        source.executableURL = home.appendingPathComponent("SPante/tx/spante-tx")
        source.arguments = ["-g", "127.0.0.1", "-p", "5004", "-s", "-d", "19"]
        if !CommandLine.arguments.contains("--ordinary-source") { source.arguments?.append("-R") }
        let gap = CommandLine.arguments.contains("--flow-gap")
        if gap { source.arguments?.append("-G") }
        try source.run()
        defer { if source.isRunning { source.terminate() } }
        var renderedView: NSView?
        var captured = false
        var maxPeaks = [Double](repeating: 0, count: 16)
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
            if gap && b.missingPort == 5006 && b.receiving && b.meter.left > lastSurvivingPacket &&
                b.meter.peaks.prefix(8).allSatisfy({ $0 > 0.79 }) &&
                b.meter.peaks.suffix(8).allSatisfy({ $0 == 0 }) {
                surviving += 1
                lastSurvivingPacket = b.meter.left
            }
            maxPeaks = zip(maxPeaks, b.meter.peaks).map(max)
            if step == 5 * stepsPerSecond && stall {
                while sender.read() != nil {}
                holdUI()
                var count = 0
                while let (msg, _, _) = sender.read() {
                    if msg == "SPANTE1 PLAY " + keyText { count += 1 }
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
        print("All 16 peaks", maxPeaks)
        print("Rendered window", captured)
        guard stillSending && b.running && b.receiving && min(report.left, report.right) >= (gap ? 5900 : 14900) && report.frames > 0 &&
              maxPeaks.allSatisfy({ $0 > 0.79 && $0 < 0.81 }) else { print("Lost stream", b.running, b.message); b.stop(); exit(1) }
        if gap {
            precondition(surviving >= 60 && b.missingPort == nil)
            precondition(report.missing == 9000 * 48 && report.resets == 0)
            precondition(report.peaks.allSatisfy({ $0 > 0.79 }))
            print("PASS — lower tracks continued during a nine-second upper flow outage, then all 16 recovered")
        }
        var renewals = 0
        while let (text, _, _) = sender.read() {
            if text == "SPANTE1 PLAY " + keyText { renewals += 1 }
        }
        precondition(renewals >= (stall ? 3 : 10))
        b.stop()
        try await awaitPacket("SPANTE1 STOP " + keyText)
        print("PASS — renewals", renewals, "and explicit disconnect")
        source.waitUntilExit()
        try await Task.sleep(nanoseconds: 300_000_000)
        precondition(!b.running && !b.receiving)
        b.route.input = .manual
        b.start()
        try await Task.sleep(nanoseconds: 500_000_000)
        guard b.running && !b.receiving && b.meter.quantum > 0 else { fatalError("Restart failed \(b.message)") }
        b.stop()
        print("PASS — selection, meter activity, stop and restart")
        if gap && report.under == 0 && report.overflow == 0 && report.late == 0 && report.catchup == 0 {
            print("PASS — no extra clock correction during the flow outage")
            return
        }
        if report.errors { print("FAIL — discontinuous playout"); exit(2) }
        print("PASS — continuous playout")
    }
}
