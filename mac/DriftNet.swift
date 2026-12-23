// MIT OR Apache-2.0
import SwiftUI
import AppKit

private let mint = Color(red: 0.31, green: 0.91, blue: 0.76)
private let muted = Color(white: 0.69)
private let plate = Color(red: 0.113, green: 0.128, blue: 0.147)
private let canvas = Color(red: 0.065, green: 0.075, blue: 0.092)

struct MeterRack: View, Equatable {
    let values: [Double]

    private func bar(_ channel: Int, label: String) -> some View {
        let level = values[channel]
        return Canvas { context, size in
            let db = 20 * log10(max(level, 0.00001))
            let step = size.height / 26
            for index in 0..<26 {
                let mark = Double(index - 25) * 2
                let color: Color = mark >= -2 ? .red : mark >= -8 ? .orange : mint
                let r = CGRect(x: 0, y: step * Double(25 - index), width: size.width, height: step - 1.6)
                context.fill(Path(roundedRect: r, cornerRadius: 1),
                             with: .color(db >= mark ? color : color.opacity(0.115)))
            }
        }
        .accessibilityLabel(label)
        .accessibilityValue(level > 0 ? String(format: "%.1f dB", 20 * log10(level)) : "Silent")
    }

    private func label(_ text: String, lit: Bool) -> some View {
        Text(text).foregroundStyle(lit ? mint : muted).lineLimit(1).fixedSize()
    }

    private static let buses = ["Master", "FX", "Phones", "Ext In"]

    // 16 stereo pairs, then the three stereo buses and the dry input. Inputs
    // 2t−1 and 2t carry track t. A gap between pairs keeps left and right together.
    private var stereo: some View {
        HStack(spacing: 5) {
            ForEach(0..<16, id: \.self) { track in
                VStack(spacing: 10) {
                    HStack(spacing: 2) {
                        bar(2 * track, label: "Track \(track + 1) left, input \(2 * track + 1)")
                        bar(2 * track + 1, label: "Track \(track + 1) right, input \(2 * track + 2)")
                    }
                    label(String(format: "%02d", track + 1), lit: max(values[2 * track], values[2 * track + 1]) > 0.0001)
                }
                if track == 7 { Divider().padding(.horizontal, 1) }
            }
            Divider().padding(.horizontal, 1)
            ForEach(0..<4, id: \.self) { pair in
                let first = 32 + pair * 2
                VStack(spacing: 10) {
                    HStack(spacing: 2) {
                        bar(first, label: "\(StereoBus.allCases[pair].label) left, input \(first + 1)")
                        bar(first + 1, label: "\(StereoBus.allCases[pair].label) right, input \(first + 2)")
                    }
                    label(Self.buses[pair], lit: max(values[first], values[first + 1]) > 0.0001)
                }
                .frame(width: 44)
            }
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .frame(height: 162)
    }

    var body: some View {
        if values.count == 40 { stereo } else { mono }
    }

    private var mono: some View {
        HStack(spacing: values.count == 22 ? 6 : 9) {
            ForEach(0..<16, id: \.self) { channel in
                VStack(spacing: 10) {
                    bar(channel, label: "Track \(channel + 1)")
                    Text(String(format: "%02d", channel + 1))
                        .foregroundStyle(values[channel] > 0.0001 ? mint : muted)
                }
                if channel == 7 { Divider().padding(.horizontal, 2) }
            }
            if values.count == 22 {
                ForEach(0..<3, id: \.self) { pair in
                    let first = 16 + pair * 2
                    let label = Self.buses[pair]
                    VStack(spacing: 10) {
                        HStack(spacing: 3) {
                            bar(first, label: "\(label) left, input \(first + 1)")
                            bar(first + 1, label: "\(label) right, input \(first + 2)")
                        }
                        Text(label).foregroundStyle(max(values[first], values[first + 1]) > 0.0001 ? mint : muted)
                    }
                    .frame(width: 56)
                    .padding(.leading, 4)
                }
            }
        }
        .font(.system(size: 13, weight: .medium, design: .monospaced))
        .frame(height: 162)
    }
}

struct Content: View {
    @ObservedObject var bridge: Bridge
    @State private var confirmPeriod = false
    @State private var showHelp = false

    private var startTitle: String {
        switch bridge.route.mode {
        case .daw: return "Start routing"
        case .preview: return "Start preview"
        case .silent: return "Start test"
        }
    }

    private var status: String {
        if !bridge.running {
            if bridge.scanning { return "Scanning" }
            if bridge.route.input == .auto { return bridge.matchingSamplers.isEmpty ? "Searching" : "Ready" }
            return "Stopped"
        }
        let stereoLayout = bridge.meter.stereoLayout
        switch bridge.missingPort {
        case 5004, 5006: return stereoLayout ? "4 tracks missing" : "8 tracks missing"
        case 5008: return "Buses missing"
        case 5010: return stereoLayout ? "Tracks missing" : "Mono tracks"
        default: break
        }
        if !bridge.receiving { return "Waiting for audio" }
        switch bridge.route.mode {
        case .daw: return "Routing"
        case .preview: return "Previewing"
        case .silent: return "Testing silently"
        }
    }

    private var inputHint: String {
        if bridge.running { return bridge.receiving ? "Receiving via Ethernet   ·   Auto" : "Connecting to SP-16…" }
        if bridge.matchingSamplers.isEmpty {
            return bridge.route.vban ? "DriftOS VBAN Auto, or Mac IP for Emberline." : "Plug in one Ethernet cable and keep DriftOS on AUTO."
        }
        if bridge.route.unit == nil {
            return bridge.scanning ? "Connecting to the SP-16…" : "Select your SP-16."
        }
        return bridge.route.device.isEmpty ? "Choose an output device." : "SP-16 selected. Click \(startTitle)."
    }

    // Ports DriftNet listens on. In 0.0.6-alpha mode only the track flows arrive.
    private var networkPorts: String {
        let route = bridge.route
        if route.vban { return "VBAN   /   PCM   /   UDP 6980" }
        if route.requestsStereo(devices: bridge.devices) { return "L24   /   UDP 5004 + 5006 + 5008 + 5010 + 5012 + 5014" }
        if route.requestsBuses(devices: bridge.devices) { return "L24   /   UDP 5004 + 5006 + 5008" }
        return "L24   /   UDP 5004 + 5006"
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .bold)).tracking(1.0).foregroundStyle(muted)
    }

    private func counter(_ title: String, _ value: String, bad: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            // May reach into the gap beside it, but is never cut short.
            caption(title).lineLimit(1).fixedSize().frame(height: 12)
            Text(value).font(.system(size: 14, weight: .medium, design: .monospaced))
                .foregroundStyle(bad ? Color.orange : .white).lineLimit(1).minimumScaleFactor(0.72)
                .frame(height: 17)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform").font(.system(size: 24, weight: .semibold)).foregroundStyle(mint)
            Text("DriftNet").font(.system(size: 26, weight: .bold))
            Spacer()
            Circle().fill(bridge.receiving && (bridge.missingPort == nil || bridge.monoTracks) ? mint : bridge.running ? .orange : .gray).frame(width: 8, height: 8)
            Text(status).font(.system(size: 13, weight: .medium))
                .padding(.trailing, 12)
            Button {
                if bridge.running { bridge.stopByUser() }
                else if bridge.route.requestedPeriod > 0 { confirmPeriod = true }
                else { bridge.start() }
            } label: {
                Text(bridge.running ? "Stop" : startTitle)
                    .font(.system(size: 13, weight: .bold)).frame(width: 114, height: 33)
                    .background(bridge.running ? Color.orange : mint, in: RoundedRectangle(cornerRadius: 7))
                    .foregroundColor(.black)
            }
            .buttonStyle(.plain)
            .disabled(!bridge.running && !bridge.canStart)
            .opacity(!bridge.running && !bridge.canStart ? 0.42 : 1)
        }
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                caption("01    SP-16 INPUT")
                Spacer(minLength: 4)
                if !bridge.route.vban {
                    Toggle("DriftOS 0.0.6-alpha", isOn: $bridge.route.compatibility006)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 10, weight: .medium))
                        .help("DriftOS 0.0.6-alpha compatibility: 16 mono tracks, no stereo buses.")
                        .onChange(of: bridge.route.legacy) {
                            if bridge.route.legacy && bridge.route.previewTrack >= StereoBus.master.rawValue {
                                bridge.route.previewTrack = 0
                            }
                        }
                }
            }
            Picker("Network protocol", selection: Binding(get: { bridge.route.transport },
                                                          set: { bridge.choose(transport: $0) })) {
                ForEach(AudioTransport.allCases, id: \.self) { transport in Text(transport.rawValue).tag(transport) }
            }.labelsHidden().pickerStyle(.segmented)
            Picker("Route", selection: $bridge.route.input) {
                ForEach(Input.allCases, id: \.self) { input in Text(input.rawValue).tag(input) }
            }.labelsHidden().pickerStyle(.segmented)
            if bridge.route.input == .auto {
                Menu {
                    ForEach(bridge.matchingSamplers, id: \.self) { unit in
                        Button(unit.label) { bridge.select(unit) }
                    }
                } label: {
                    Text(bridge.route.unit?.label ?? (bridge.matchingSamplers.isEmpty ? "Looking for an SP-16…" : "Select your SP-16"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(bridge.matchingSamplers.isEmpty)
                Text(inputHint)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(mint)
            } else {
                HStack {
                    Picker("Network interface", selection: $bridge.route.ip) {
                        Text(bridge.route.multicast ? "Select interface" : "All interfaces").tag("")
                        ForEach(bridge.interfaces) { port in
                            Text("\(port.name)    \(port.address)").tag(port.address)
                        }
                    }.labelsHidden().frame(maxWidth: .infinity)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(bridge.route.ip, forType: .string)
                    } label: { Image(systemName: "doc.on.doc") }
                    .help("Copy Mac IP address").disabled(bridge.route.ip.isEmpty)
                }
                if bridge.route.vban {
                    TextField("Stream name (blank for Emberline)", text: $bridge.route.streamName)
                        .textFieldStyle(.roundedBorder)
                        .help("Leave blank for SP16 tracks or outputs. Otherwise enter the exact VBAN stream name, up to 16 bytes.")
                }
                Text(bridge.route.multicast ? "MULTICAST   ·   239.16.0.16" :
                     (bridge.route.ip.isEmpty ? (bridge.route.vban && !bridge.route.namedStream
                        ? "Start, then choose DriftNet in SEND TO." : "Choose a wired address to show the Mac IP.") :
                     (bridge.route.vban ? "VBAN   →   \(bridge.route.ip)   ·   UDP 6980" : "DriftOS   →   MAC IP   ·   \(bridge.route.ip)")))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(mint)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var output: some View {
        VStack(alignment: .leading, spacing: 10) {
            caption("02    COREAUDIO OUTPUT")
            Picker("Destination", selection: $bridge.route.mode) {
                ForEach(Mode.allCases, id: \.self) { mode in
                    Text(mode == .daw ? "DAW" : mode.rawValue).tag(mode)
                }
            }.labelsHidden().pickerStyle(.segmented)
                .onChange(of: bridge.route.mode) { bridge.chooseDevice() }
            Picker("Device", selection: $bridge.route.device) {
                Text(bridge.eligible.isEmpty ? "No compatible device" : "Select output").tag("")
                ForEach(bridge.eligible) { device in Text(device.label).tag(device.id) }
            }.labelsHidden().frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                Text("Reserve")
                Picker("Receiver reserve", selection: Binding(get: { bridge.route.reserve },
                                                              set: { bridge.choose(reserve: $0) })) {
                    let reserve = bridge.running ? bridge.meter.reserveMS : nil
                    Text(reserve.map { "\($0) ms · auto" } ?? "Adaptive").tag(Route.adaptiveReserve)
                    ForEach(bridge.route.fixedReserves, id: \.self) { n in
                        // A choice is a minimum: show what is in use once it grows.
                        let grown = n == bridge.route.reserve ? reserve ?? n : n
                        Text(grown > n ? "\(grown) ms · auto" : "\(n) ms").tag(n)
                    }
                }.help(bridge.running ? "Stop routing to choose another reserve."
                       : bridge.route.vban
                       ? "VBAN Adaptive starts at 10 ms. Use 4 ms or more for a fixed minimum."
                       : "DriftNet Adaptive starts at 8 ms. Try 2 ms on a clean link.")
                .labelsHidden().frame(width: 111).disabled(bridge.running)
                if bridge.route.mode == .preview {
                    Text("Listen")
                    Picker("Preview tracks", selection: $bridge.route.previewTrack) {
                        Text(bridge.route.namedStream ? "All pairs" : "All tracks").tag(0)
                        ForEach(bridge.route.previewBuses(devices: bridge.devices), id: \.self) { bus in
                            Text(bus.label).tag(bus.rawValue)
                        }
                        ForEach(bridge.route.previewPairs, id: \.self) { n in
                            Text(bridge.route.namedStream ? "Pair \(n)" : "Track \(n)").tag(n)
                        }
                    }.labelsHidden().frame(width: 104)
                    .help(bridge.route.vban ? "VBAN plays the stereo pairs present in the incoming stream." :
                          (bridge.route.legacy ? "Tracks play in mono." : "Tracks play in stereo when DriftOS sends STEREO TRACKS."))
                } else {
                    Text("Device")
                    Picker("Device buffer", selection: $bridge.route.period) {
                        Text("Current").tag(0)
                        ForEach([64,128,256,512], id: \.self) { n in Text("\(n) f").tag(n) }
                    }.labelsHidden().frame(width: 86)
                }
            }.font(.system(size: 12)).foregroundStyle(muted)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var notice: some View {
        HStack(spacing: 10) {
            if !bridge.discoveryAvailable && bridge.route.input == .auto {
                Text("Discovery port 52167 is busy. Quit any other audio receivers, then reopen DriftNet.").foregroundStyle(.orange)
            } else if !bridge.route.validName {
                Text("Enter a VBAN stream name of up to 16 UTF-8 bytes. Leave it blank for Emberline.").foregroundStyle(.orange)
            } else if bridge.route.vban && bridge.missingPort != nil {
                Text("A VBAN stream is missing. Check the Emberline streams on UDP 6980.").foregroundStyle(.orange)
            } else if bridge.route.vban && bridge.route.mode == .daw && bridge.eligible.isEmpty && !bridge.scanning {
                Text("VBAN needs a 40-channel DAW output. Install the DriftNet driver or select Stereo preview.").foregroundStyle(.orange)
            } else if bridge.missingPort == 5008 {
                Text("Stereo buses unavailable. For DriftOS 0.0.6-alpha, stop and turn on its toggle. Otherwise check UDP 5008 and DriftOS → Network Audio → Stereo Buses.")
                    .foregroundStyle(.orange)
            } else if bridge.missingPort == 5010 && bridge.meter.stereoLayout {
                Text("Tracks from 9–16 are missing. Check UDP 5010 (9–12) and 5012 (13–16). Tracks 1–8 are still receiving.")
                    .foregroundStyle(.orange)
            } else if let port = bridge.missingPort, !bridge.monoTracks {
                // The stereo layout carries four tracks per flow, the mono layout eight.
                let stereoLayout = bridge.meter.stereoLayout
                let tracks = port == 5004 ? (stereoLayout ? "1–4" : "1–8") : (stereoLayout ? "5–8" : "9–16")
                Text("Tracks \(tracks) are missing. Check UDP \(port). The other \(stereoLayout ? "12" : "eight") tracks are still receiving.")
                    .foregroundStyle(.orange)
            } else if !bridge.message.isEmpty {
                Text(bridge.message).foregroundStyle(.orange).lineLimit(2)
            } else if bridge.route.mode == .daw && !bridge.running && !bridge.scanning,
                      bridge.route.device.isEmpty || bridge.devices.contains(where: { $0.name == bridge.route.device && $0.isDriver }),
                      let advice = bridge.driver.advice(app: Bridge.version) {
                Text(advice + (bridge.driver.loaded == nil ? " To listen on speakers or headphones, choose Stereo preview." : ""))
                    .foregroundStyle(.orange)
            } else if bridge.route.mode == .preview && bridge.eligible.isEmpty && !bridge.scanning {
                Text("Connect a two-channel output or enable your Mac speakers, then click Refresh devices.")
            } else if bridge.running && bridge.route.requestedPeriod != 0 && bridge.meter.quantum != 0 && bridge.route.requestedPeriod != bridge.meter.quantum {
                Text("Device period differs from the request. Check the actual frame count below.").foregroundStyle(.orange)
            } else if bridge.running && !bridge.route.namedStream && bridge.meter.pauses > 0 && bridge.meter.pauses >= bridge.meter.under {
                let count = bridge.meter.pauses
                Text("The SP-16's own audio paused \(count == 1 ? "once" : "\(count) times"), so there was nothing to receive. A longer reserve doesn't help. Lighten the project on the SP-16.")
                    .foregroundStyle(.orange)
            } else if bridge.running && bridge.meter.errors {
                if let ms = bridge.meter.reserveMS, ms < Route.reserveLimit {
                    Text("An interruption was detected. The receive reserve is now \(ms) ms.").foregroundStyle(.orange)
                } else {
                    Text("Audio interruptions detected. Check Ethernet and CPU load, then try a larger reserve.").foregroundStyle(.orange)
                }
            } else if bridge.running && bridge.meter.catchup > 0 {
                Text("Extra clock correction detected. Check device sample rates and scheduling.").foregroundStyle(.orange)
            } else if bridge.route.namedStream {
                Text("A named VBAN stream uses the first 1–8 channels. Master mirrors the first pair. Lower your monitoring volume before starting.")
            } else if bridge.monoTracks {
                Text("DriftOS is sending mono tracks: each plays on both sides of its pair. For stereo, use a DriftOS build with Stereo Tracks set to AUTO, or ON for manual routes.")
            } else {
                switch bridge.route.mode {
                case .daw:
                    switch (bridge.route.layout(devices: bridge.devices), bridge.route.legacy) {
                    case (.stereo, true):
                        Text("DriftOS 0.0.6-alpha: each pair of inputs 1–32 carries one mono track. Inputs 33–40 stay silent.")
                    case (_, true):
                        Text("DriftOS 0.0.6-alpha: inputs 1–16 carry the tracks. Stereo buses need a newer DriftOS build.")
                    case (.stereo, false):
                        Text("DAW channels: track 1 on 1–2, track 2 on 3–4 … track 16 on 31–32. 33–34 Master, 35–36 FX return, 37–38 Headphones, 39–40 Ext Input.")
                    case (.buses, false):
                        Text("Inputs 1–16 · Mono tracks   17–22 · Stereo buses. Install the 40-channel driver for stereo tracks.")
                    case (.tracks, false):
                        Text("Inputs 1–16 carry the tracks. Install the 40-channel DriftNet driver for stereo tracks and buses.")
                    }
                case .preview:
                    if bridge.route.previewBus == .input {
                        Text("Ext Input preview plays the SP-16's dry input. Use the stereo track layout and lower your volume before starting.")
                    } else if let bus = bridge.route.previewBus {
                        Text("\(bus.label) preview uses the stereo bus from DriftOS. Lower your volume before starting.")
                    } else if bridge.running {
                        Text("Preview plays through both speakers. Stop to change tracks or switch to DAW routing.")
                    } else if bridge.route.previewTrack == 0 {
                        Text(bridge.route.legacy ?
                             "Hear all 16 tracks mixed to both speakers. Check your output and lower the volume before starting." :
                             "Hear all 16 tracks mixed in stereo. Check your output and lower the volume before starting.")
                    } else if bridge.route.legacy {
                        Text("Track \(bridge.route.previewTrack) plays on both sides at its original level. Lower the volume first. A single track can be louder than the mix.")
                    } else {
                        Text("Track \(bridge.route.previewTrack) plays in stereo at its original level. Lower the volume first. A single track can be louder than the mix.")
                    }
                case .silent:
                    Text("Silent test runs the receiver and CoreAudio callback with muted output.")
                }
            }
            Spacer(minLength: 0)
        }.font(.system(size: 12)).foregroundStyle(muted).frame(height: 32)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            HStack(alignment: .top, spacing: 23) {
                input
                Divider()
                output
            }
            .disabled(bridge.running || bridge.scanning)
            .padding(18).frame(height: bridge.route.vban && bridge.route.input != .auto ? 225 : 192)
            .background(plate, in: RoundedRectangle(cornerRadius: 12))
            notice
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    caption("NETWORK TRACKS")
                    Spacer()
                    Text(networkPorts).font(.system(size: 11, design: .monospaced)).foregroundStyle(muted)
                }
                MeterRack(values: bridge.displayPeaks).equatable()
                Divider()
                HStack(spacing: 18) {
                    counter("PAIRS", String(min(bridge.meter.left, bridge.meter.right)))
                    counter("DEVICE", bridge.meter.quantum > 0 ? "\(bridge.meter.quantum) f" : "—")
                    counter("UNDERRUNS", String(bridge.meter.under), bad: bridge.meter.under > 0)
                    counter("GAP FRAMES", String(bridge.meter.missing + bridge.meter.busMissing + bridge.meter.stereoMissing),
                            bad: bridge.meter.missing + bridge.meter.busMissing + bridge.meter.stereoMissing > 0)
                    counter("LATE", String(bridge.meter.late), bad: bridge.meter.late > 0)
                    counter("REPAIRED", bridge.route.vban ? "—" : String(bridge.meter.repaired))
                        .help(bridge.route.vban ? "VBAN has no repair packets." : "Lost packets rebuilt exactly. They cost no audio.")
                    counter("RESETS", String(bridge.meter.resets + bridge.meter.overflow), bad: bridge.meter.resets + bridge.meter.overflow > 0)
                    counter("PEAK PPM", String(bridge.meter.ppm), bad: bridge.meter.catchup > 0)
                }
            }.padding(18).background(plate, in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button("Routing guide") { showHelp = true }
                WebDisplayButton(target: WebDisplay.target(for: bridge.route, samplers: bridge.matchingSamplers),
                                 samplers: bridge.matchingSamplers)
                DriverButton(bridge: bridge)
                Spacer()
                Button { bridge.refresh() } label: { Label("Refresh devices", systemImage: "arrow.clockwise") }
                    .disabled(bridge.running || bridge.scanning)
            }
        }
        .padding(24).frame(width: 790).background(canvas)
        .tint(mint).preferredColorScheme(.dark)
        .onChange(of: bridge.route.namedStream) {
            if bridge.route.namedStream && bridge.route.previewTrack > 4 && bridge.route.previewBus != .master {
                bridge.route.previewTrack = 0
            }
        }
        .onChange(of: bridge.route.input) {
            if bridge.route.input == .auto { bridge.autoSelectIfPossible() }
        }
        .onChange(of: bridge.route.transport) { bridge.autoSelectIfPossible() }
        .onAppear { bridge.refresh() }
        .onDisappear { bridge.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in bridge.stop() }
        .alert("Change the shared CoreAudio buffer?", isPresented: $confirmPeriod) {
            Button("Cancel", role: .cancel) {}
            Button("Use \(bridge.route.requestedPeriod) frames") { bridge.start() }
        } message: {
            Text("This may affect other apps and remain in effect after you stop. Choose Current to leave it unchanged.")
        }
        .sheet(isPresented: $showHelp) {
            RoutingGuide(deviceName: bridge.devices.first(where: \.isDriver)?.name ?? "DriftNet SP-16")
        }
    }
}

struct RoutingGuide: View {
    let deviceName: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Routing guide").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Record stereo tracks and buses").font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("1. Connect the SP-16 and Mac to the same trusted wired network, or directly with one cable. On DriftOS, set Utility → Audio → Network Audio → **Connection** (**Send 16 Tracks** in DriftOS 0.0.7) to **Auto**. Choose the protocol on the Mac. If **Protocol** is editable in Auto on the sampler, match the Mac there. Allow DriftNet local network access if asked.")
                    Text("2. In DriftNet, choose **DAW** and confirm **\(deviceName)** as the output. Start with **Adaptive** reserve and leave **Device** on **Current**. DriftNet finds the SP-16 and connects automatically under **Auto**; if several appear, choose yours. After a short interruption it reconnects by itself. After you click **Stop**, it waits for **Start routing**.")
                    Text("3. Set your DAW to **48 kHz**. With separate selectors, choose **\(deviceName)** for input and your speakers or audio interface for output. Allow audio input access if asked.")
                    Text("4. Add 16 stereo tracks. SP-16 track 1 is on channels **1–2**, track 2 on **3–4**, and so on to track 16 on **31–32**. Arm them, play the SP-16 and check that the matching DAW meters move.")
                    Text("5. Add four stereo tracks for **33–34 Master**, **35–36 FX return**, **37–38 Headphones** and **39–40 Ext Input**. Ext Input is the SP-16's dry INPUT L/R before any effect. Monitor one mix at a time to avoid doubling the sound.")
                    Text("**VBAN / Emberline** uses UDP 6980. Choose **Mac IP**, leave the name blank and start on **All interfaces**. Select **DriftNet** in Emberline **SEND TO** or use this Mac’s wired IP. OUTPUTS uses the first eight channels. For another VBAN source, enter its exact stream name. VBAN has no packet repair. Start with **Adaptive** at **10 ms**.")
                    Text("With native DriftNet, **Stereo Tracks** and **Stereo Buses** default to **Auto**. Choose **On** for Mac IP or multicast. With **Stereo Tracks** off or on an older DriftOS build, each pair carries the mono track on both sides and inputs 39–40 stay silent. **Network Master** defaults to **Post DSI**. Choose **Pre DSI** to record the signal entering the master filter. This setting affects only inputs 33–34.")
                    Text("An older 22-channel driver keeps the previous layout: mono tracks on inputs 1–16 and the buses on 17–22. If it stays after an update, restart the Mac.")

                    Text("Audio driver").font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("**Audio driver** at the bottom of DriftNet shows which driver is installed and loaded, and removes it. Remove the driver there before you move DriftNet to the Trash.")
                    Text("Running **DriftOS 0.0.6-alpha**? Turn on **DriftOS 0.0.6-alpha** in the input panel. It uses the two 16-track flows and no stereo buses. Each pair carries the mono track on both sides and inputs 33–40 stay silent. Turn it off for a newer DriftOS build.")
                    Text("Native **DriftNet** offers packet repair and starts **Adaptive** at **8 ms**. Only DriftNet offers **2 ms** for clean links. Each protocol remembers its own selection and can grow to 20 ms. Choose another value to reset that protocol’s learned reserve.")

                    Text("DAWs with one device selector").font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("In **Audio MIDI Setup**, create an **Aggregate Device** at **48 kHz** with **\(deviceName)** and your monitoring device. Select it in the DAW, check which inputs belong to **\(deviceName)** and send the master mix to the physical outputs. Keep DriftNet’s output on **\(deviceName)**.")

                    Text("Listen without a DAW").font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("Click **Stop** if DriftNet is routing already. Choose **Stereo preview**, pick a stereo output, lower the volume and click **Start preview**; choose your SP-16 under **Auto** if several appear. Click **Stop** again before choosing a different track, stereo bus or mode. Use **Silent test** to check the stream without sound.")

                    Text("Open the sampler screen").font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("Turn on Utility → Display → **Web Display** in DriftOS. Click **Web Display** in DriftNet to open the live screen in your browser. DriftOS 0.0.7 and earlier ask for the 8-digit code shown on the sampler first.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 12)
            }
            .frame(height: 515)
            HStack {
                Link("Full Mac setup guide", destination: URL(string: "https://github.com/hdslave/DriftNet/blob/main/mac/README.md#connect-and-record")!)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 545)
    }
}

#if !SMOKE
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct DriftNet: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var bridge = Bridge(helper: Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("driftnet-rx"))
    var body: some Scene {
        Window("DriftNet", id: "driftnet") {
            Content(bridge: bridge)
        }.windowResizability(.contentSize)
    }
}
#endif
