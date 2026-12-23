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
    // DAWs and aggregate devices find the device by this ID.
    static let driverUID = "com.hdslave.DriftNet.device"
    let name: String
    let channels: Int
    let rate: Int
    let isDriver: Bool
    let isDefault: Bool
    var id: String { name }
    var label: String { "\(name)  ·  \(channels) ch  /  \(rate) Hz" }

    static func id(forUID uid: String) -> AudioDeviceID? {
        var property = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        let status = withUnsafePointer(to: uid as CFString) { qualifier in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property,
                UInt32(MemoryLayout<CFString>.size), qualifier, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    // Resolve the driver's stable UID once per device scan. The helper
    // still needs the exact output name reported by this CoreAudio host.
    static func outputName(forUID uid: String) -> String? { id(forUID: uid).flatMap(outputName) }

    static func inputChannels(of device: AudioDeviceID) -> Int? {
        var property = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &property, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<AudioBufferList>.size) else { return nil }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, raw) == noErr else { return nil }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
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
                          isDriver: name == driverName && [16, 22, 40].contains(n) && rate == 48000,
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
    var stereoPackets: Int?
    var stereoMissing = 0
    // Lost packets rebuilt exactly from the repair packets. Not an error.
    var repaired = 0
    // Times the SP-16's own audio stood still. Nothing on the Mac can cover that.
    var pauses = 0
    var peaks = [Double](repeating: 0, count: 16)
    var errors: Bool { under + overflow + missing + late + resets + busMissing + stereoMissing > 0 }
    // The receiver counts packets and gaps on UDP 5010 and 5012 only for a
    // stereo-layout sender (four L/R tracks per flow). Both stay zero for
    // mono tracks on 5004 and 5006. Gaps alone mean 5010 and 5012 are blocked.
    var stereoLayout: Bool { (stereoPackets ?? 0) > 0 || stereoMissing > 0 }

    static func parse(_ line: String) -> Meter? {
        let fields = line.split(separator: " ")
        let reserveMS: Int?
        var busPackets: Int?
        var busMissing = 0
        var stereoPackets: Int?
        var stereoMissing = 0
        var repaired = 0
        var pauses = 0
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
        case ("M4", 57), ("M6", 59):
            if fields.count == 59 {
                guard let rebuilt = Int(fields[57]), rebuilt >= 0,
                      let stops = Int(fields[58]), stops >= 0 else { return nil }
                repaired = rebuilt
                pauses = stops
            }
            guard let ms = Int(fields[52]), ms == 0 || (2...100).contains(ms),
                  let received = Int(fields[53]), received >= 0,
                  let gaps = Int(fields[54]), gaps >= 0,
                  let stereo = Int(fields[55]), stereo >= 0,
                  let stereoGaps = Int(fields[56]), stereoGaps >= 0 else { return nil }
            reserveMS = ms == 0 ? nil : ms
            busPackets = received
            busMissing = received == 0 ? 0 : gaps
            // A sender without STEREO TRACKS uses the mono layout: the
            // receiver counts nothing on UDP 5010 or 5012, and each pair
            // carries the mono track on both channels, which is not an error.
            stereoPackets = stereo
            stereoMissing = stereoGaps
        default: return nil
        }
        let n = fields[1...11].compactMap { Int($0) }
        let channels = stereoPackets != nil ? 40 : busPackets != nil ? 22 : 16
        let p = fields[12..<(12 + channels)].compactMap { Double($0) }
        guard n.count == 11, n.allSatisfy({ $0 >= 0 }), p.count == channels,
              p.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        return Meter(left: n[0], right: n[1], under: n[2], overflow: n[3], missing: n[4],
                     late: n[5], resets: n[6], quantum: n[7], ppm: n[8], catchup: n[9],
                     frames: n[10], reserveMS: reserveMS, busPackets: busPackets, busMissing: busMissing,
                     stereoPackets: stereoPackets, stereoMissing: stereoMissing,
                     repaired: repaired, pauses: pauses, peaks: p)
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

enum AudioTransport: String, CaseIterable {
    case driftnet = "DriftNet"
    case vban = "VBAN / Emberline"
}

enum Input: String, CaseIterable { case auto = "Auto", manual = "Mac IP", multicast = "Multicast" }

// The receiver's output layout. Stereo uses 40 channels: track t on
// 2t−1 (left) and 2t (right), then master, FX return, headphones and the
// SP-16's dry input.
enum Layout: Int {
    case tracks = 16, buses = 22, stereo = 40
    var channels: Int { rawValue }
}

enum StereoBus: Int, CaseIterable {
    case master = 17, fx, phones, input

    var label: String {
        switch self {
        case .master: return "Master"
        case .fx: return "FX return"
        case .phones: return "Phones"
        case .input: return "Ext Input"
        }
    }
    var argument: String {
        switch self {
        case .master: return "master"
        case .fx: return "fx"
        case .phones: return "phones"
        case .input: return "input"
        }
    }
    // The dry input travels only in the stereo layout.
    static func offered(in layout: Layout) -> [StereoBus] {
        allCases.filter { $0 != .input || layout == .stereo }
    }
}

struct Route {
    // Only native DriftNet offers 2 ms. Start VBAN at the Emberline Bridge default.
    private static let reserves = [2, 4, 5, 6, 8, 10, 12, 20]
    var minimumReserve: Int { vban ? 4 : 2 }
    var fixedReserves: ArraySlice<Int> { Self.reserves.drop(while: { $0 < minimumReserve }) }
    static let adaptiveReserve = -1
    var adaptiveStart: Int { vban ? 10 : 8 }
    // Every choice is a minimum. The receiver lengthens its queue, which is
    // not audible, when it comes close to running dry.
    static let reserveLimit = 20
    // Fixed 5 ms was the default through 0.3.8.
    static let formerDefaultReserve = 5

    var mode: Mode = .daw
    var device = ""
    var ip = ""
    var input: Input = .auto
    var transport: AudioTransport = .driftnet
    var vban: Bool { transport == .vban }
    var streamName = ""
    var namedStream: Bool { vban && input != .auto && !streamName.isEmpty }
    var validName: Bool { !namedStream || (streamName.utf8.count <= 16 && !streamName.utf8.contains(0)) }
    var reserveKey: String { vban ? "vbanReserve" : "reserve" }
    var learnedKey: String { vban ? "vbanNeededReserve" : "neededReserve" }
    var legacy: Bool { !vban && compatibility006 }
    func accepts(_ output: Device) -> Bool {
        mode.accepts(output) && (!vban || mode != .daw || output.channels >= Layout.stereo.channels)
    }
    var unit: Sampler?
    var multicast: Bool { input == .multicast }
    var reserve = Route.adaptiveReserve
    // What this Mac needed in earlier sessions, 0 = nothing learned.
    var learned = 0
    var startReserve: Int {
        max(reserve < minimumReserve ? adaptiveStart : reserve, learned)
    }

    mutating func restoreReserve(from defaults: UserDefaults) {
        let saved = defaults.integer(forKey: reserveKey)
        reserve = fixedReserves.contains(saved) ? saved : Self.adaptiveReserve
        learned = min(max(defaults.integer(forKey: learnedKey), 0), Self.reserveLimit)
    }
    var period = 0
    // DriftOS 0.0.6-alpha sends the two 16-track flows and no stereo buses.
    // Force the original path so a 22-channel driver does not wait for 5008.
    // A 40-channel driver keeps its pairs: each carries the mono track on
    // both channels, and DriftNet asks the sender for no extra flows.
    var compatibility006 = false
    var previewTrack = 0  // 0 = all strips, 1–16 = solo, 17–19 = stereo buses, 20 = dry input.
    var previewBus: StereoBus? { legacy ? nil : StereoBus(rawValue: previewTrack) }
    var previewPairs: ClosedRange<Int> { 1...(namedStream ? 4 : 16) }
    func previewBuses(devices: [Device]) -> [StereoBus] {
        if namedStream { return [.master] }
        return legacy ? [] : StereoBus.offered(in: layout(devices: devices))
    }

    func layout(devices: [Device]) -> Layout {
        if vban { return .stereo }
        switch mode {
        case .silent, .preview: return compatibility006 ? .tracks : .stereo
        case .daw:
            let channels = devices.first { $0.name == device }?.channels ?? 0
            if channels >= Layout.stereo.channels { return .stereo }
            return channels >= Layout.buses.channels && !compatibility006 ? .buses : .tracks
        }
    }
    func usesBuses(devices: [Device]) -> Bool { layout(devices: devices) != .tracks }
    func usesStereo(devices: [Device]) -> Bool { layout(devices: devices) == .stereo }
    // The control messages that ask the sender for UDP 5008, 5010 and 5012.
    func requestsBuses(devices: [Device]) -> Bool { !vban && !compatibility006 && usesBuses(devices: devices) }
    func requestsStereo(devices: [Device]) -> Bool { !vban && !compatibility006 && usesStereo(devices: devices) }
    var requestedPeriod: Int { mode == .preview ? 0 : period }

    func arguments(devices: [Device], clocked: Bool = false) -> [String]? {
        guard let output = devices.first(where: { $0.name == device }),
              accepts(output), validName,
              input != .auto || unit?.vban == vban,
              !multicast || !ip.isEmpty else { return nil }
        var args = clocked ? ["--split", "--null", "--meters"]
                           : ["--split", "--live", "--meters", "--device-exact", "--device", device]
        args += ["--latency-ms", String(startReserve),
                 "--max-latency-ms", String(max(Self.reserveLimit, startReserve)), "--group",
                 multicast ? "239.16.0.16" : (input == .auto || ip.isEmpty ? "0.0.0.0" : ip)]
        if usesBuses(devices: devices) { args.append("--buses") }
        if vban {
            args += ["--stereo", "--vban"]
            if namedStream { args.append("--vban-stream=" + streamName) }
            else if input == .manual { args.append("--vban-identify") }
        } else if usesStereo(devices: devices) {
            args += ["--stereo", "--repair"]
        }
        if input == .auto, let unit { args += ["--source", unit.ip] }
        if !clocked {
            switch mode {
            case .daw: args.append("--multichannel")
            case .silent: args.append("--silent")
            case .preview:
                args.append("--preview")
                if let bus = previewBus {
                    guard previewBuses(devices: devices).contains(bus) else { return nil }
                    args += ["--bus", bus.argument]
                } else if previewPairs.contains(previewTrack) {
                    args += ["--track", String(previewTrack)]
                } else if previewTrack != 0 { return nil }
            }
        }
        if multicast { args += ["--interface", ip] }
        if !clocked && requestedPeriod > 0 { args += ["--device-frames", String(requestedPeriod)] }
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

// Track each port independently. A missing flow should silence only its
// own tracks, even if the outage outlasts the control timeout.
struct FlowActivity {
    var start: TimeInterval
    private var lower = -Double.infinity
    private var upper = -Double.infinity
    private var buses = -Double.infinity
    private var stereo = -Double.infinity
    private var expectsBuses = false
    private var expectsStereo = false
    init(start: TimeInterval) { self.start = start }

    mutating func record(_ next: Meter, after previous: Meter, at now: TimeInterval) {
        if next.left > previous.left { lower = now }
        if next.right > previous.right { upper = now }
        expectsBuses = next.busPackets != nil
        if let n = next.busPackets, n > (previous.busPackets ?? 0) { buses = now }
        expectsStereo = next.stereoPackets != nil
        if let n = next.stereoPackets, n > (previous.stereoPackets ?? 0) { stereo = now }
    }

    // Audio has arrived at some point.
    var heard: Bool { max(lower, upper) > -.infinity }
    func expired(at now: TimeInterval) -> Bool { now - max(start, lower, upper) > 7 }
    func active(at now: TimeInterval) -> Bool { now - max(lower, upper) < 0.35 }

    func missing(at now: TimeInterval, needsBuses: Bool = true) -> Int? {
        guard now - start > 0.35, active(at: now) else { return nil }
        if now - lower >= 0.35 { return 5004 }
        if now - upper >= 0.35 { return 5006 }
        if needsBuses && expectsBuses && now - buses >= 0.35 { return 5008 }
        // One report covers UDP 5010 and 5012 (tracks 9–16 in the stereo
        // layout). If neither ever arrived, the sender uses the mono layout.
        if expectsStereo && now - stereo >= 0.35 { return 5010 }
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
            } else if line.hasPrefix("DriftNet scheduler fallback") {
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

// What went wrong and when, in ~/Library/Logs/DriftNet/DriftNet.log. The meters
// forget it on Stop, and a gap heard in the DAW may not be DriftNet's at all.
final class History {
    static let standard = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/DriftNet/DriftNet.log")
    private let file: URL?
    private let queue = DispatchQueue(label: "DriftNet.history", qos: .utility)
    private let clock = ISO8601DateFormatter()
    private var last = Meter()
    private var written: TimeInterval = 0

    init(file: URL?) {
        self.file = file
        clock.timeZone = .current
    }

    static func summary(_ m: Meter) -> String {
        "underruns \(m.under), late \(m.late), gap frames \(m.missing + m.busMissing + m.stereoMissing), " +
        "repaired \(m.repaired), SP-16 pauses \(m.pauses), overflows \(m.overflow), restarts \(m.resets)" + (m.reserveMS.map { ", reserve \($0) ms" } ?? "")
    }

    private static func faults(_ m: Meter) -> [Int] {
        [m.under, m.late, m.missing + m.busMissing + m.stereoMissing, m.overflow, m.resets, m.pauses, m.reserveMS ?? 0]
    }

    // One line when a fault counter or the reserve moves, at most one a
    // second. Repaired packets are in the line, but cost no audio.
    func record(_ next: Meter, at now: TimeInterval) {
        if next.frames < last.frames { last = Meter() }
        guard next.frames > 0, now - written >= 1, Self.faults(next) != Self.faults(last) else { return }
        let first = last.frames == 0
        last = next
        guard !first || next.errors else { return }
        written = now
        note(Self.summary(next))
    }

    func finish(_ m: Meter, seconds: TimeInterval) {
        note("stop after \(Int(max(0, seconds))) s: " + Self.summary(m))
        last = Meter()
    }

    func note(_ text: String) {
        guard let file else { return }
        let line = Data((clock.string(from: Date()) + " " + text + "\n").utf8)
        queue.async {
            let files = FileManager.default
            try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Keep one older file of up to 1 MB.
            if let size = try? files.attributesOfItem(atPath: file.path)[.size] as? Int, size > 1_000_000 {
                let old = file.appendingPathExtension("old")
                try? files.removeItem(at: old)
                try? files.moveItem(at: file, to: old)
            }
            if !files.fileExists(atPath: file.path) { files.createFile(atPath: file.path, contents: nil) }
            guard let handle = try? FileHandle(forWritingTo: file) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        }
    }
}

@MainActor final class Bridge: ObservableObject {
    @Published var route = Route()
    @Published var samplers: [Sampler] = []
    private var discovery: Discovery?
    private var lease: LeaseServer?
    private var requested = false
    // The user clicked Stop: find the SP-16 again, but leave Start to them.
    private(set) var stopped = false
    // The SP-16 last in use, and the addresses of the others present when its
    // audio ended. It is picked up again when it returns; the others stay the
    // user's choice. A restart gives it a new ID, a new lease a new address.
    private var last: (unit: Sampler, others: Set<String>)?
    private var activity: NSObjectProtocol?
    private var flowStart: TimeInterval = 0
    private var startReserve = 0
    private let history: History
    @Published var devices: [Device] = []
    @Published var interfaces: [Endpoint] = []
    @Published var meter = Meter()
    @Published var message = ""
    @Published var running = false
    @Published var scanning = false
    @Published var receiving = false
    var eligible: [Device] { devices.filter(route.accepts) }
    var matchingSamplers: [Sampler] { samplers.filter { $0.vban == route.vban } }
    var canStart: Bool { !scanning && route.arguments(devices: devices) != nil }
    private var process: Process?
    private var retiring: Process?
#if SMOKE
    var smokeClockedOutput = false
#endif
    @Published private(set) var missingPort: Int?
    // Not a fault: this sender has no stereo tracks.
    var monoTracks: Bool { missingPort == 5010 && !meter.stereoLayout }
    @Published private(set) var driver = DriverStatus()
    @Published private(set) var driverMessage: String?
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    private let helper: URL
    private var sequence = 0
    private let defaults: UserDefaults

    // The app's ID before 0.5.1: its saved settings are carried over once.
    static let olderDomain = "com.hdslave.Spante"

    // Copies the settings saved under `domain` that `defaults` does not have
    // yet. Once only: a setting changed later is never overwritten.
    static func carryOver(from domain: String, into defaults: UserDefaults) {
        guard !defaults.bool(forKey: "carriedOver") else { return }
        defaults.set(true, forKey: "carriedOver")
        let name = domain as CFString
        let keys = CFPreferencesCopyKeyList(name, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? []
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = CFPreferencesCopyAppValue(key as CFString, name) { defaults.set(value, forKey: key) }
        }
    }

    init(helper: URL, defaults: UserDefaults = .standard, local: Bool = false) {
        // Tests keep out of the user's log and settings.
        history = History(file: local ? nil : History.standard)
        if !local { Self.carryOver(from: Self.olderDomain, into: defaults) }
        self.helper = helper
        self.defaults = defaults
        discovery = Discovery(local: local, changed: { [weak self] units in
            DispatchQueue.main.async {
                guard let self else { return }
                self.samplers = units
                if !self.running, let current = self.route.unit, !units.contains(current) {
                    self.route.unit = nil
                }
                self.autoSelectIfPossible()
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
        route.transport = defaults.bool(forKey: "vban") ? .vban : .driftnet
        route.streamName = defaults.string(forKey: "vbanStream") ?? ""
        if route.vban, let input = defaults.string(forKey: "vbanInput").flatMap(Input.init(rawValue:)) {
            route.input = input
        }
        // The old shared choice stays with native routing. VBAN starts
        // independently, including when the old choice was 2 ms.
        if !defaults.bool(forKey: "adaptiveDefault") {
            if defaults.integer(forKey: "reserve") == Route.formerDefaultReserve {
                defaults.set(Route.adaptiveReserve, forKey: "reserve")
            }
            defaults.set(true, forKey: "adaptiveDefault")
        }
        route.restoreReserve(from: defaults)
        if !local {
            lease = LeaseServer { [weak self] text in
                DispatchQueue.main.async { self?.history.note(text) }
            }
        }
    }

    var displayPeaks: [Double] {
        let channels = route.layout(devices: devices).channels
        return meter.peaks.count == channels ? meter.peaks : Array(repeating: 0, count: channels)
    }

    // A new choice starts over from that value.
    func choose(reserve: Int) {
        guard !running, reserve != route.reserve,
              reserve == Route.adaptiveReserve || route.fixedReserves.contains(reserve) else { return }
        route.reserve = reserve
        defaults.set(reserve, forKey: route.reserveKey)
        learn(0)
    }

    private func learn(_ ms: Int) {
        route.learned = ms
        defaults.set(ms, forKey: route.learnedKey)
    }

    func choose(transport: AudioTransport) {
        guard !running, route.transport != transport else { return }
        stopped = false // a new choice connects again
        route.unit = nil
        route.transport = transport
        route.restoreReserve(from: defaults)
        if route.legacy && route.previewTrack >= StereoBus.master.rawValue { route.previewTrack = 0 }
        chooseDevice()
        message = ""
    }

    var discoveryAvailable: Bool { discovery != nil }

    func select(_ unit: Sampler) {
        guard !running, !scanning, route.input == .auto, matchingSamplers.contains(unit) else { return }
        stopped = false
        last = nil
        take(unit)
    }

    private func take(_ unit: Sampler) {
        route.unit = unit
        if startsItself && !stopped { start() }
    }

    // One click for the bundled device. A physical device or a change to the
    // shared buffer always needs an explicit Start.
    private var startsItself: Bool {
        let bundled = devices.contains { $0.name == route.device && $0.isDriver }
        return route.requestedPeriod == 0 && (route.mode == .silent || (route.mode == .daw && bundled))
    }

    // With one compatible SP-16 on the link, connect without a click. A
    // manual route or a selected unit is left alone; several units still
    // leave the choice to the user, unless one of them was in use before.
    func autoSelectIfPossible() {
        guard !running, !scanning, route.input == .auto, route.unit == nil else { return }
        let matches = matchingSamplers
        let fresh = matches.filter { last?.others.contains($0.ip) != true }
        if let unit = matches.first(where: { $0.id == last?.unit.id || $0.ip == last?.unit.ip }) ?? (fresh.count == 1 ? fresh[0] : nil) {
            take(unit)
        }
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
            let driver = DriverStatus.current()
            do {
                try p.run()
                // A stuck audio service must not leave the app scanning.
                DispatchQueue.global().asyncAfter(deadline: .now() + 8) { if p.isRunning { p.terminate() } }
                let data = output.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if p.terminationStatus != 0 { errorText = "CoreAudio device search failed." }
                devices = Device.table(String(decoding: data, as: UTF8.self),
                                       driverName: Device.outputName(forUID: Device.driverUID),
                                       defaultName: Device.defaultOutputName())
            } catch { errorText = error.localizedDescription }
            DispatchQueue.main.async { [devices, errorText] in
                self.devices = devices
                self.driver = driver
                self.chooseDevice()
                self.message = errorText
                self.scanning = false
                self.autoSelectIfPossible()
            }
        }
    }

    func refreshDriver() {
        driverMessage = nil
        driver = DriverStatus.current()
    }

    func removeDriver() {
        guard !scanning else { return }
        stop()
        driverMessage = nil
        guard let script = Bundle.main.path(forResource: "remove-driver", ofType: "sh") else {
            driverMessage = "The removal script is missing. Reinstall DriftNet."
            return
        }
        switch DriverRemoval.run(DriverRemoval.source(script: script)) {
        case .cancelled: return
        case .failed(let text): driverMessage = text
        case .removed: break
        }
        driver = DriverStatus.current()
        // Give macOS a moment to bring its audio devices back.
        scanning = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.scanning = false
            self.refresh()
        }
    }

    func start() {
        guard !running, !scanning else { return }
#if SMOKE
        let args = route.arguments(devices: devices, clocked: smokeClockedOutput)
#else
        let args = route.arguments(devices: devices)
#endif
        guard let args else { return }
        stopped = false
        last = nil
        defaults.set(route.device, forKey: route.mode.rawValue)
        defaults.set(route.ip, forKey: "interface")
        defaults.set(route.reserve, forKey: route.reserveKey)
        defaults.set(route.compatibility006, forKey: "compatibility006")
        defaults.set(route.vban, forKey: "vban")
        if route.vban {
            defaults.set(route.streamName, forKey: "vbanStream")
            defaults.set(route.input.rawValue, forKey: "vbanInput")
        }

        // The previous receiver must have released its ports.
        retiring?.waitUntilExit()
        retiring = nil
        let p = Process(), output = Pipe()
        p.executableURL = helper
        p.arguments = args
        p.standardOutput = output
        p.standardError = output
        message = ""
        startReserve = route.startReserve
        do { try p.run() } catch { message = error.localizedDescription; return }
        sequence += 1
        let run = sequence
        process = p
        running = true
        history.note("start \(route.transport.rawValue) \(route.mode.rawValue), \(route.device), reserve \(startReserve) ms" +
                     (route.unit.map { ", SP-16 \($0.ip)" } ?? ""))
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
                    discovery?.begin(unit, buses: route.requestsBuses(devices: devices),
                                     stereo: route.requestsStereo(devices: devices))
                } else if requested && flow.expired(at: now) {
                    // Audio that worked and then stopped is a cable or a power
                    // cycle: list the SP-16 again only once it announces itself.
                    stop(lost: flow.heard)
                    route.unit = nil
                    message = flow.heard
                        ? "The SP-16's audio stopped. Check its power and Ethernet cable. "
                            + (startsItself ? "DriftNet reconnects when it returns." : "Start again when it returns.")
                        : "No audio from the SP-16. Check Ethernet and local network access, then select it again."
                    return
                }
            }
            // In 0.0.6-alpha mode the sender has no extra flows to miss. A
            // track preview needs the bus flow only for the stereo layout.
            let needsBuses = !(route.mode == .preview && route.previewBus == nil)
            let missing = flow.missing(at: now, needsBuses: needsBuses).flatMap { port -> Int? in
                route.legacy && port >= 5008 ? nil : port
            }
            if missing != missingPort { missingPort = missing }
            let active = flow.active(at: now) && next.frames > 0
            if receiving != active {
                receiving = active
                // Whoever appears from here on may be this SP-16 at a new address.
                if active { last = nil } else { remember() }
            }
            if route.mode == .daw, let ms = next.reserveMS, ms > startReserve, ms > route.learned { learn(ms) }
            history.record(next, at: now)
            meter = next
        }
    }

    // After ten minutes in which the learned reserve did not have to grow, try
    // 1 ms less next time. Stopping the SP-16 counts an underrun, but no growth.
    private func finish() {
        history.finish(meter, seconds: ProcessInfo.processInfo.systemUptime - flowStart)
        guard route.mode == .daw, route.learned > 0, meter.frames > 48_000 * 600,
              meter.reserveMS == startReserve else { return }
        var lower = route
        lower.learned = 0
        learn(route.learned - 1 > lower.startReserve ? route.learned - 1 : 0)
    }

    func remember() {
        guard last == nil, route.input == .auto, let unit = route.unit else { return }
        last = (unit, Set(matchingSamplers.map(\.ip)).subtracting([unit.ip]))
    }

    // The Stop button. DriftNet stays stopped until Start or a new choice.
    func stopByUser() {
        stopped = true
        stop()
    }

    func stop(lost: Bool = false) {
        if running { finish(); remember() }
        if requested { discovery?.end(lost: lost); requested = false }
        if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
        sequence += 1
        if let p = process, p.isRunning { p.terminate(); retiring = p }
        process = nil
        running = false
        receiving = false
        missingPort = nil
        meter.peaks = Array(repeating: 0, count: meter.peaks.count)
    }
}
