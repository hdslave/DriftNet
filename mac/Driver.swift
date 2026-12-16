// MIT OR Apache-2.0
import AppKit
import CoreAudio
import SwiftUI

// The DriftNet SP-16 CoreAudio device: the bundle on disk and the copy that
// macOS has loaded. They differ until the audio system reloads its drivers.
struct DriverStatus: Equatable {
    static let channels = Layout.stereo.channels
    static let path = "/Library/Audio/Plug-Ins/HAL/Spante16.driver"

    var installed: String?  // version of the bundle on disk
    var loaded: Int?        // input channels of the device macOS offers

    static func current() -> DriverStatus {
        let plist = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")
        return DriverStatus(installed: plist?["CFBundleShortVersionString"] as? String,
                            loaded: Device.id(forUID: Device.driverUID).flatMap(Device.inputChannels))
    }

    enum Health { case ready, attention, absent }

    func health(app: String) -> Health {
        if installed == nil && loaded == nil { return .absent }
        return installed == app && loaded == Self.channels ? .ready : .attention
    }

    // One plain sentence on what is wrong and what to do, or nil if ready.
    func advice(app: String) -> String? {
        switch (installed, loaded) {
        case (nil, nil):
            return "The audio driver is not installed. Run the DriftNet \(app) installer to record in a DAW."
        case (nil, _):
            return "The audio driver was removed. Restart the Mac to take it off the device list."
        case (_, nil):
            return "The audio driver is installed but not loaded. Restart the Mac."
        case let (version?, count?):
            if version != app { return "The installed audio driver is \(version) and DriftNet is \(app). Run the latest DriftNet installer to match them." }
            if count != Self.channels { return "macOS still uses the old \(count)-channel driver. Restart the Mac to load the new one." }
            return nil
        }
    }
}

// Removing a driver from /Library needs an administrator. macOS asks for the
// password; DriftNet never sees it.
enum DriverRemoval {
    enum Outcome: Equatable { case removed, cancelled, failed(String) }

    static func source(script: String, arguments: [String] = [], administrator: Bool = true) -> String {
        func shell(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let command = (["/bin/bash", script, "--all"] + arguments).map(shell).joined(separator: " ")
        let quoted = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"" + quoted + "\"" + (administrator ?
            " with prompt \"DriftNet wants to remove its audio driver.\" with administrator privileges" : "")
    }

    @MainActor static func run(_ source: String) -> Outcome {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return .failed("The removal script could not start.") }
        script.executeAndReturnError(&error)
        guard let error else { return .removed }
        if error[NSAppleScript.errorNumber] as? Int == -128 { return .cancelled }
        return .failed(error[NSAppleScript.errorMessage] as? String ?? "The audio driver could not be removed.")
    }
}

struct DriverButton: View {
    @ObservedObject var bridge: Bridge
    @State private var showing = false

    private var tint: Color {
        switch bridge.driver.health(app: Bridge.version) {
        case .ready: return .green
        case .attention: return .orange
        case .absent: return .gray
        }
    }

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 7, height: 7)
                Text("Audio driver")
            }
        }
        .help("Check or remove the DriftNet SP-16 audio device.")
        .popover(isPresented: $showing) {
            DriverPanel(bridge: bridge) { showing = false }
        }
        .onChange(of: showing) { if showing { bridge.refreshDriver() } }
    }
}

struct DriverPanel: View {
    @ObservedObject var bridge: Bridge
    let done: () -> Void
    @State private var confirming = false

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Audio driver").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                row("DriftNet", Bridge.version)
                row("Driver", bridge.driver.installed ?? "Not installed")
                row("Loaded by macOS", bridge.driver.loaded.map { "\($0) channels" } ?? "No")
            }
            if let result = bridge.driverMessage {
                Text(result).foregroundStyle(.orange).textSelection(.enabled)
            } else {
                Text(bridge.driver.advice(app: Bridge.version) ?? "The DriftNet SP-16 device is ready for your DAW.")
            }
            HStack {
                Button("Remove driver…", role: .destructive) { confirming = true }
                    .disabled(bridge.driver == DriverStatus() || bridge.scanning)
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(18).frame(width: 340).fixedSize(horizontal: false, vertical: true)
        .alert("Remove the DriftNet SP-16 audio driver?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                    // Let the question close before macOS asks for the password.
                    DispatchQueue.main.async { bridge.removeDriver() }
                }
        } message: {
            Text("Quit your DAW first. DriftNet stops routing, and sound on this Mac stops for a moment while macOS reloads its audio devices. Stereo preview keeps working. Run the installer to add the driver again.")
        }
    }
}
