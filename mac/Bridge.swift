// MIT OR Apache-2.0
import Foundation
import Darwin
import Combine
import CoreAudio

struct Endpoint: Hashable, Identifiable {
    var name: String
    var address: String
    var id: String { address }

    static func interfaces() -> [Endpoint] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var items: [Endpoint] = []
        var cursor = head
        while let item = cursor?.pointee {
            cursor = item.ifa_next
            guard let address = item.ifa_addr, address.pointee.sa_family == AF_INET,
                  item.ifa_flags & UInt32(IFF_UP | IFF_LOOPBACK) == UInt32(IFF_UP) else { continue }
            let name = String(cString: item.ifa_name)
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer, socklen_t(buffer.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buffer)
                if !items.contains(where: { $0.address == ip }) {
                    items.append(Endpoint(name: name, address: ip))
                }
            }
        }
        return items.sorted { ($0.name.hasPrefix("en") ? 0 : 1, $0.name) <
                              ($1.name.hasPrefix("en") ? 0 : 1, $1.name) }
    }
}

struct Device: Identifiable, Equatable {
    // The driver UID keeps its original spelling so DAWs and aggregate devices keep finding it.
    static let driverUID = "com.hdslave.Spante16.device"
    let name: String
    let channels: Int
    let rate: Int
    let isDriver: Bool
    let isDefault: Bool
    var id: String { name }
    var label: String { "\(name)  ·  \(channels) ch  /  \(rate) Hz" }

    // Resolve the driver's stable UID once per device scan. The helper
    // still needs the exact output name reported by this CoreAudio host.
    static func outputName(forUID uid: String) -> String? {
        var property = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        let status = withUnsafePointer(to: uid as CFString) { qualifier in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property,
                UInt32(MemoryLayout<CFString>.size), qualifier, &size, &device)
        }
        guard status == noErr, device != kAudioObjectUnknown else { return nil }
        return outputName(for: device)
    }

    static func defaultOutputName() -> String? {
        var property = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property,
            0, nil, &size, &device) == noErr, device != kAudioObjectUnknown else { return nil }
        return outputName(for: device)
    }

    private static func outputName(for device: AudioDeviceID) -> String? {
        var property = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: name))
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    static func table(_ text: String, driverName: String? = nil, defaultName: String? = nil) -> [Device] {
        let devices: [Device] = text.split(separator: "\n").compactMap {
            let row = $0.split(separator: "\t")
            guard row.count == 3, let n = Int(row[0]), let rate = Int(row[1]), n >= 2 else { return nil }
            let name = String(row[2])
            return Device(name: name, channels: n, rate: rate,
                          isDriver: name == driverName && (n == 16 || n == 22) && rate == 48000,
                          isDefault: name == defaultName)
        }
        let groups = Dictionary(grouping: devices, by: { $0.name })
        return devices.filter { groups[$0.name]?.count == 1 }
    }
}

struct Meter {
    var left = 0, right = 0, under = 0, overflow = 0, missing = 0, late = 0, resets = 0
    var quantum = 0, ppm = 0, catchup = 0, frames = 0
    var reserveMS: Int?
    var busPackets: Int?
    var busMissing = 0
    var peaks = [Double](repeating: 0, count: 16)
    var errors: Bool { under + overflow + missing + late + resets + busMissing > 0 }

    static func parse(_ line: String) -> Meter? {
        let fields = line.split(separator: " ")
        let reserveMS: Int?
        var busPackets: Int?
        var busMissing = 0
        switch (fields.first, fields.count) {
        case ("M1", 28): reserveMS = nil
        case ("M2", 29):
            guard let ms = Int(fields[28]), (2...100).contains(ms) else { return nil }
            reserveMS = ms
        case ("M3", 37):
            guard let ms = Int(fields[34]), ms == 0 || (2...100).contains(ms),
                  let received = Int(fields[35]), received >= 0,
                  let gaps = Int(fields[36]), gaps >= 0 else { return nil }
            reserveMS = ms == 0 ? nil : ms
            busPackets = received
            // A 16-channel sender has no bus timeline. Show the missing
            // port, but keep the track error counters meaningful.
            busMissing = received == 0 ? 0 : gaps
        default: return nil
        }
        let n = fields[1...11].compactMap { Int($0) }
        let channels = busPackets == nil ? 16 : 22
        let p = fields[12..<(12 + channels)].compactMap { Double($0) }
        guard n.count == 11, n.allSatisfy({ $0 >= 0 }), p.count == channels,
              p.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        return Meter(left: n[0], right: n[1], under: n[2], overflow: n[3], missing: n[4],
                     late: n[5], resets: n[6], quantum: n[7], ppm: n[8], catchup: n[9],
                     frames: n[10], reserveMS: reserveMS, busPackets: busPackets, busMissing: busMissing, peaks: p)
    }
}

enum Mode: String, CaseIterable {
    case daw = "DAW · 16 channels", preview = "Stereo preview", silent = "Silent test"

    func accepts(_ device: Device) -> Bool {
        switch self {
        case .daw: return device.channels >= 16
        case .preview: return device.channels == 2
        case .silent: return device.channels >= 2
        }
    }
}

enum Input: String, CaseIterable { case auto = "Auto", manual = "Mac IP", multicast = "Multicast" }

enum StereoBus: Int, CaseIterable {
    case master = 17, fx, phones

    var label: String {
        switch self {
        case .master: return "Master"
        case .fx: return "FX return"
        case .phones: return "Phones"
        }
    }
    var argument: String {
        switch self {
        case .master: return "master"
        case .fx: return "fx"
        case .phones: return "phones"
        }
    }
}

struct Route {
    static let fixedReserves = [2, 3, 4, 5, 6, 8, 10, 12, 20]
    static let adaptiveReserve = -1
    static let adaptiveStart = 4
    static let adaptiveLimit = 8

    var mode: Mode = .daw
    var device = ""
    var ip = ""
    var input: Input = .auto
    var unit: Sampler?
    var multicast: Bool { input == .multicast }
    var reserve = 5
    var period = 0
    // DriftOS 0.0.6-alpha sends the two 16-track flows and no stereo buses.
    // Force the original path so a 22-channel driver does not wait for 5008.
    var compatibility006 = false
    var previewTrack = 0  // 0 = all strips, 1–16 = solo, 17–19 = stereo pairs.
    var previewBus: StereoBus? { compatibility006 ? nil : StereoBus(rawValue: previewTrack) }

    func usesBuses(devices: [Device]) -> Bool {
        if compatibility006 { return false }
        switch mode {
        case .silent: return true
        case .preview: return previewBus != nil
        case .daw: return devices.contains { $0.name == device && $0.channels >= 22 }
        }
    }
    var requestedPeriod: Int { mode == .preview ? 0 : period }

    func arguments(devices: [Device]) -> [String]? {
        guard let output = devices.first(where: { $0.name == device }),
              mode.accepts(output),
              input != .auto || unit != nil,
              !multicast || !ip.isEmpty else { return nil }
        var args = ["--split", "--live", "--meters", "--device-exact", "--device", device,
                    "--latency-ms", String(reserve == Self.adaptiveReserve ? Self.adaptiveStart : reserve), "--group",
                    multicast ? "239.16.0.16" : (input == .auto || ip.isEmpty ? "0.0.0.0" : ip)]
        if usesBuses(devices: devices) { args.append("--buses") }
        if reserve == Self.adaptiveReserve { args += ["--max-latency-ms", String(Self.adaptiveLimit)] }
        if input == .auto, let unit { args += ["--source", unit.ip] }
        switch mode {
        case .daw: args.append("--multichannel")
        case .silent: args.append("--silent")
        case .preview:
            args.append("--preview")
            if let bus = previewBus {
                args += ["--bus", bus.argument]
            } else if (1...16).contains(previewTrack) {
                args += ["--track", String(previewTrack)]
            } else if previewTrack != 0 { return nil }
        }
        if multicast { args += ["--interface", ip] }
        if requestedPeriod > 0 { args += ["--device-frames", String(requestedPeriod)] }
        return args
    }
}

// Process output arrives in arbitrary chunks. Bound the partial line and
// batch complete snapshots so UI work cannot hold up the receiver.
struct Lines {
    var pending = Data()
    mutating func append(_ chunk: Data) -> [String] {
        pending.append(chunk)
        var output: [String] = []
        while let end = pending.firstIndex(of: 10) {
            output.append(String(decoding: pending[..<end], as: UTF8.self))
            pending.removeSubrange(...end)
        }
        if pending.count > 8192 { pending.removeAll() }
        return output
    }
}

// Track each port independently. A missing half should silence only
// those eight channels, even if the outage outlasts the control timeout.
struct FlowActivity {
    var start: TimeInterval
    private var lower = -Double.infinity
    private var upper = -Double.infinity
    private var buses = -Double.infinity
    private var expectsBuses = false
    init(start: TimeInterval) { self.start = start }

    mutating func record(_ next: Meter, after previous: Meter, at now: TimeInterval) {
        if next.left > previous.left { lower = now }
        if next.right > previous.right { upper = now }
        expectsBuses = next.busPackets != nil
        if let n = next.busPackets, n > (previous.busPackets ?? 0) { buses = now }
    }

    func expired(at now: TimeInterval) -> Bool { now - max(start, lower, upper) > 7 }
    func active(at now: TimeInterval) -> Bool { now - max(lower, upper) < 0.35 }

    func missing(at now: TimeInterval) -> Int? {
        guard now - start > 0.35, active(at: now) else { return nil }
        if now - lower >= 0.35 { return 5004 }
        if now - upper >= 0.35 { return 5006 }
        if expectsBuses && now - buses >= 0.35 { return 5008 }
        return nil
    }
}

// Keep the latest meter and each port's last activity together. The pipe
// reader can keep consuming helper output while the UI is busy.
struct ReceiverUpdate {
    var meter: Meter?
    var message: String?
    var flow = FlowActivity(start: 0)

    mutating func append(_ lines: [String], at now: TimeInterval) -> Bool {
        var changed = false
        for line in lines {
            if let next = Meter.parse(line) {
                flow.record(next, after: meter ?? Meter(), at: now)
                meter = next
                changed = true
            } else if line.hasPrefix("SPante scheduler fallback") {
                message = "Real-time scheduling unavailable. Using interactive priority."
                changed = true
            } else if line.hasPrefix("Error:") || line.contains("panicked") {
                message = String(line.prefix(220))
                changed = true
            }
        }
        return changed
    }
}

@MainActor final class Bridge: ObservableObject {
    @Published var route = Route()
    @Published var samplers: [Sampler] = []
    private var discovery: Discovery?
    private var requested = false
    private var activity: NSObjectProtocol?
    private var flowStart: TimeInterval = 0
    @Published var devices: [Device] = []
    @Published var interfaces: [Endpoint] = []
    @Published var meter = Meter()
    @Published var message = ""
    @Published var running = false
    @Published var scanning = false
    @Published var receiving = false
    var eligible: [Device] { devices.filter(route.mode.accepts) }
    var canStart: Bool { !scanning && route.arguments(devices: devices) != nil }
    private var process: Process?
    @Published private(set) var missingPort: Int?
    private let helper: URL
    private var sequence = 0
    private let defaults: UserDefaults

    init(helper: URL, defaults: UserDefaults = .standard, local: Bool = false) {
        self.helper = helper
        self.defaults = defaults
        discovery = Discovery(local: local, changed: { [weak self] units in
            DispatchQueue.main.async {
                guard let self else { return }
                self.samplers = units
                if !self.running, let current = self.route.unit, !units.contains(current) {
                    self.route.unit = nil
                }
            }
        }, busy: { [weak self] unit in
            DispatchQueue.main.async {
                guard let self, self.running, self.route.input == .auto, self.route.unit == unit else { return }
                self.stop()
                self.message = "Another Mac is connected to this SP-16."
            }
        })
        route.ip = defaults.string(forKey: "interface") ?? ""
        route.compatibility006 = defaults.bool(forKey: "compatibility006")
        let reserve = defaults.integer(forKey: "reserve")
        if reserve == Route.adaptiveReserve || Route.fixedReserves.contains(reserve) { route.reserve = reserve }
    }

    var displayPeaks: [Double] {
        let channels = route.usesBuses(devices: devices) ? 22 : 16
        return meter.peaks.count == channels ? meter.peaks : Array(repeating: 0, count: channels)
    }

    var discoveryAvailable: Bool { discovery != nil }

    func select(_ unit: Sampler) {
        guard !running, !scanning, route.input == .auto, samplers.contains(unit) else { return }
        route.unit = unit
        // One click for the bundled device. A physical device or a change
        // to the shared buffer always needs an explicit Start.
        let bundled = devices.contains { $0.name == route.device && $0.isDriver }
        if route.requestedPeriod == 0 && (route.mode == .silent || (route.mode == .daw && bundled)) { start() }
    }

    func chooseDevice() {
        let saved = defaults.string(forKey: route.mode.rawValue) ?? ""
        let candidates = eligible
        if route.mode == .daw, let bundled = candidates.first(where: { $0.isDriver }) {
            route.device = bundled.name
        } else if candidates.contains(where: { $0.name == saved }) {
            route.device = saved
        } else if route.mode == .preview {
            route.device = candidates.first(where: { $0.isDefault })?.name ?? ""
        } else if route.mode == .silent {
            route.device = candidates.first?.name ?? ""
        } else {
            // A DAW interface other than the bundled driver must be chosen explicitly.
            route.device = ""
        }
    }

    func refresh() {
        guard !running && !scanning else { return }
        scanning = true
        message = ""
        interfaces = Endpoint.interfaces()
        if !interfaces.contains(where: { $0.address == route.ip }) {
            route.ip = interfaces.count == 1 ? interfaces[0].address : ""
        }
        let path = helper
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(), output = Pipe()
            p.executableURL = path
            p.arguments = ["--list-devices", "--device-table"]
            p.standardOutput = output
            var devices: [Device] = []
            var errorText = ""
            do {
                try p.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if p.terminationStatus != 0 { errorText = "CoreAudio device search failed." }
                devices = Device.table(String(decoding: data, as: UTF8.self),
                                       driverName: Device.outputName(forUID: Device.driverUID),
                                       defaultName: Device.defaultOutputName())
            } catch { errorText = error.localizedDescription }
            DispatchQueue.main.async { [devices, errorText] in
                self.devices = devices
                self.chooseDevice()
                self.message = errorText
                self.scanning = false
            }
        }
    }

    func start() {
        guard !running, !scanning, let args = route.arguments(devices: devices) else { return }
        defaults.set(route.device, forKey: route.mode.rawValue)
        defaults.set(route.ip, forKey: "interface")
        defaults.set(route.reserve, forKey: "reserve")
        defaults.set(route.compatibility006, forKey: "compatibility006")

        let p = Process(), output = Pipe()
        p.executableURL = helper
        p.arguments = args
        p.standardOutput = output
        p.standardError = output
        message = ""
        do { try p.run() } catch { message = error.localizedDescription; return }
        sequence += 1
        let run = sequence
        process = p
        running = true
        requested = false
        flowStart = ProcessInfo.processInfo.systemUptime
        missingPort = nil
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Receiving SP-16 audio")
        meter = Meter()
        let (updates, continuation) = AsyncStream<ReceiverUpdate>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        Task { [weak self] in
            for await update in updates {
                guard let self, self.sequence == run else { return }
                self.handle(update)
            }
            guard let self, self.sequence == run else { return }
            if self.message.isEmpty { self.message = "Receiver stopped. Check the audio device and UDP ports." }
            self.stop()
        }
        DispatchQueue.global(qos: .utility).async {
            var lines = Lines()
            var update = ReceiverUpdate()
            let pipe = output.fileHandleForReading
            while true {
                let chunk = pipe.availableData
                if chunk.isEmpty { break }
                if update.append(lines.append(chunk), at: ProcessInfo.processInfo.systemUptime) {
                    continuation.yield(update)
                }
            }
            p.waitUntilExit()
            continuation.finish()
        }
    }

    private func handle(_ update: ReceiverUpdate) {
        if let diagnostic = update.message, message != diagnostic { message = diagnostic }
        if let next = update.meter {
            let now = ProcessInfo.processInfo.systemUptime
            var flow = update.flow
            flow.start = flowStart
            if route.input == .auto, let unit = route.unit {
                if !requested && next.quantum > 0 {
                    // Start the connection timeout only once the device is ready.
                    requested = true
                    flowStart = now
                    flow.start = now
                    discovery?.begin(unit, buses: route.usesBuses(devices: devices))
                } else if requested && flow.expired(at: now) {
                    stop()
                    route.unit = nil
                    message = "No audio from the SP-16. Check Ethernet and local network access, then select it again."
                    return
                }
            }
            let missing = flow.missing(at: now)
            if missing != missingPort { missingPort = missing }
            let active = flow.active(at: now) && next.frames > 0
            if receiving != active { receiving = active }
            meter = next
        }
    }

    func stop() {
        if requested { discovery?.end(); requested = false }
        if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
        sequence += 1
        if let p = process, p.isRunning { p.terminate() }
        process = nil
        running = false
        receiving = false
        missingPort = nil
        meter.peaks = Array(repeating: 0, count: meter.peaks.count)
    }
}
