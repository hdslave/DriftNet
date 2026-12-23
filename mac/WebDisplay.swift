// MIT OR Apache-2.0
import AppKit
import Darwin
import SwiftUI

// The sampler serves the viewer. Only check its public display page on demand.
// The browser owns the display session and touch events.
enum WebDisplay {
    static func target(for route: Route, samplers: [Sampler]) -> Sampler? {
        guard route.input == .auto else { return nil }
        return route.unit ?? (samplers.count == 1 ? samplers.first : nil)
    }

    static func url(for address: String) -> URL? {
        var ip = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if ip.hasPrefix("http://") { ip.removeFirst(7) }
        if ip.hasSuffix("/") { ip.removeLast() }
        if ip.hasSuffix(":8080") { ip.removeLast(5) }
        var parsed = in_addr()
        guard !ip.utf8.contains(0), inet_pton(AF_INET, ip, &parsed) == 1,
              (1...223).contains(parsed.s_addr.bigEndian >> 24) else { return nil }
        return URL(string: "http://\(ip):8080/")
    }

    // Old pages with the code form and current pages that connect automatically
    // both carry these markers.
    static func isDisplayPage(_ data: Data) -> Bool {
        let page = String(decoding: data, as: UTF8.self)
        return page.contains("<title>DriftOS · Web Display</title>") &&
            page.contains("X-Drift-Client") && page.contains("<canvas")
    }

    private final class DirectOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    enum Failure: Error { case unexpectedPage, browser }

    private static func check(_ url: URL) async throws {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 3
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        let limit = 64 * 1024
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
              http.mimeType == "text/html", http.expectedContentLength <= limit else {
            throw Failure.unexpectedPage
        }
        var body = Data()
        for try await byte in bytes {
            guard body.count < limit else { throw Failure.unexpectedPage }
            body.append(byte)
        }
        guard isDisplayPage(body) else { throw Failure.unexpectedPage }
    }

    @MainActor static func launch(_ url: URL, open: (URL) -> Bool = { NSWorkspace.shared.open($0) }) async throws {
        try await check(url)
        try Task.checkCancellation()
        guard open(url) else { throw Failure.browser }
    }
}

struct WebDisplayButton: View {
    let target: Sampler?
    let samplers: [Sampler]
    @State private var address = ""
    @State private var showingSetup = false
    @State private var failure: String?
    @State private var check: Task<Void, Never>?

    private func launch() {
        guard check == nil, let url = WebDisplay.url(for: address) else { return }
        failure = nil
        check = Task { @MainActor in
            defer { check = nil }
            do {
                try await WebDisplay.launch(url)
                showingSetup = false
            } catch {
                guard !Task.isCancelled else { return }
                switch error {
                case WebDisplay.Failure.unexpectedPage:
                    failure = "This address didn’t return the DriftOS Web Display page. Check the address on the sampler."
                case WebDisplay.Failure.browser:
                    failure = "Web Display is ready. Open \(url.absoluteString) in your browser."
                default:
                    failure = "Couldn’t reach Web Display. Check Ethernet, local network access and the address on the sampler."
                }
                showingSetup = true
            }
        }
    }

    var body: some View {
        Button {
            failure = nil
            if let target {
                address = target.ip
                launch()
            } else {
                showingSetup = true
            }
        } label: {
            Label(check == nil ? "Web Display" : "Checking…", systemImage: "display")
        }
        .disabled(check != nil)
        .help("Check the DriftOS Web Display and open its page in your browser.")
        .onChange(of: target) { check?.cancel() }
        .onChange(of: showingSetup) { if !showingSetup { check?.cancel() } }
        .onDisappear { check?.cancel() }
        .popover(isPresented: $showingSetup) {
            VStack(alignment: .leading, spacing: 12) {
                Text("DriftOS Web Display").font(.headline)
                Text("Turn on UTILITY → DISPLAY → WEB DISPLAY on your SP-16. The live screen opens in your browser. DriftOS 0.0.7 and earlier ask for the 8-digit code shown on the sampler first.")
                if !samplers.isEmpty {
                    Menu("Choose a discovered SP-16") {
                        ForEach(samplers, id: \.self) { unit in
                            Button(unit.label) { address = unit.ip; failure = nil }
                        }
                    }
                    .disabled(check != nil)
                }
                TextField("Sampler IP or BROWSER ADDRESS", text: $address)
                    .disabled(check != nil)
                    .onChange(of: address) { failure = nil }
                    .onSubmit { launch() }
                if let failure {
                    Text(failure).foregroundStyle(.orange).textSelection(.enabled)
                } else {
                    Text("Use a trusted LAN. The page and controls use plain HTTP.").foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { check?.cancel(); showingSetup = false }
                    Button(check == nil ? "Check and open" : "Checking…") { launch() }
                        .disabled(WebDisplay.url(for: address) == nil || check != nil)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(18).frame(width: 340).fixedSize(horizontal: false, vertical: true)
        }
    }
}
