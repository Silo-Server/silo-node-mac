#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: `Silo Node --render-previews <dir>` draws the panel,
/// the setup window and the menu bar item in each state, light and dark, to
/// PNG files and quits. Drawing the app's own views needs no Screen
/// Recording permission, so this works over SSH through Terminal.
@MainActor
enum PreviewRenderer {
    static var requestedDirectory: URL? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--render-previews"), index + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    }

    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (scheme, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            guard let appearance = NSAppearance(named: name) else { continue }
            for (file, snapshot) in Samples.snapshots {
                let panel = StatusPanel(snapshot: snapshot, actions: PanelActions(), openAtLogin: file == "ready")
                    .background(Color(nsColor: .windowBackgroundColor))
                write(panel, appearance: appearance, to: directory.appending(path: "panel-\(file)-\(scheme).png"))
            }
            for (file, runner, text) in Samples.setups {
                let setup = SetupView(runner: runner, text: text, close: {}, finished: {})
                    .background(Color(nsColor: .windowBackgroundColor))
                write(setup, appearance: appearance, to: directory.appending(path: "setup-\(file)-\(scheme).png"))
            }
            writePNG(menuBar(dark: scheme == "dark"), to: directory.appending(path: "menubar-\(scheme).png"))
        }
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        icon.size = NSSize(width: 256, height: 256)
        writePNG(icon, to: directory.appending(path: "app-icon.png"))
    }

    private static func write<V: View>(_ view: V, appearance: NSAppearance, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.appearance = appearance
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        // Drawn at 2x whatever the screen, so the files are sharp.
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func writePNG(_ image: NSImage, to url: URL) {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return }
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The menu bar item in four states on a strip of menu bar.
    private static func menuBar(dark: Bool) -> NSImage {
        let states: [NodeSnapshot] = [Samples.snapshot(.notInstalled), Samples.ready, Samples.converting, Samples.snapshot(.notConnected)]
        let scale: CGFloat = 3
        let cell = NSSize(width: 64, height: 24)
        let size = NSSize(width: cell.width * CGFloat(states.count) * scale, height: cell.height * scale)
        let foreground = dark ? NSColor.white : NSColor.black
        return NSImage(size: size, flipped: false) { rect in
            (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            rect.fill()
            for (index, snapshot) in states.enumerated() {
                let icon = MenuBarIcon(snapshot)
                let glyph = tinted(icon.image, foreground)
                let glyphSize = NSSize(width: glyph.size.width * scale, height: glyph.size.height * scale)
                let x = (CGFloat(index) * cell.width + 18) * scale
                glyph.draw(in: NSRect(x: x, y: (size.height - glyphSize.height) / 2, width: glyphSize.width, height: glyphSize.height))
                if icon.count > 0 {
                    let font = NSFont.monospacedDigitSystemFont(ofSize: 13 * scale, weight: .medium)
                    NSString(string: "\(icon.count)").draw(at: NSPoint(x: x + glyphSize.width + 4 * scale, y: 4 * scale),
                                                           withAttributes: [.font: font, .foregroundColor: foreground])
                }
            }
            return true
        }
    }

    private static func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }
}

/// Made-up states for previews. Nothing here comes from a real server.
@MainActor
enum Samples {
    static let server = URL(string: "http://192.168.1.20:8096")

    static func snapshot(_ status: NodeStatus, jobs: NodeJobs = NodeJobs(), usage: ResourceUsage? = nil) -> NodeSnapshot {
        NodeSnapshot(status: status, server: status == .notInstalled ? nil : server, build: status == .notInstalled ? nil : "8ecd5bb1",
                     jobs: jobs, scratchFree: status == .notInstalled ? nil : 86_400_000_000,
                     ffmpeg: status == .notInstalled ? nil : "Silo FFmpeg 8.1.3-silo4", usage: usage)
    }

    static let ready = snapshot(.running, usage: ResourceUsage(cpuPercent: 0.3, memoryBytes: 46_000_000))
    static let converting = snapshot(.running, jobs: NodeJobs(video: 2, audio: 1),
                                     usage: ResourceUsage(cpuPercent: 143, memoryBytes: 312_000_000))

    static var sharesReady: NodeSnapshot {
        var snapshot = ready
        snapshot.sharedFolders = SharedFolders(count: 2, missing: 0)
        return snapshot
    }

    static var shareMissing: NodeSnapshot {
        var snapshot = ready
        snapshot.sharedFolders = SharedFolders(count: 2, missing: 1)
        return snapshot
    }

    static var shareDenied: NodeSnapshot {
        var snapshot = ready
        snapshot.sharedFolders = SharedFolders(count: 1, denied: 1)
        return snapshot
    }

    static let snapshots: [(String, NodeSnapshot)] = [
        ("not-set-up", snapshot(.notInstalled)),
        ("ready", ready),
        ("shares-ready", sharesReady),
        ("share-missing", shareMissing),
        ("share-denied", shareDenied),
        ("converting", converting),
        ("waiting", snapshot(.waiting(PairingWait(state: "failed", reason: "unreachable")))),
        ("not-responding", snapshot(.notConnected)),
        ("removed", snapshot(.keyRejected)),
    ]

    static var pairingText: String {
        let json = #"{"core":"http://192.168.1.20:8096","id":"5f2c0d1e9a7b4c3d8e6f1a2b3c4d5e6f","#
            + #""sha256":"561091f2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c0d68","#
            + #""spki":"EkICrv/LBoN3omKWy/8Ewzoz8+JlnCoIlPpBzJSP578=","secret":"example-secret"}"#
        let encoded = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return PairingText.prefix + encoded
    }

    static var setups: [(String, PairingRunner, String)] {
        let server = "192.168.1.20"
        return [
            ("empty", PairingRunner.preview(.idle, server: server), ""),
            ("pasted", PairingRunner.preview(.idle, server: server), pairingText),
            ("running", PairingRunner.preview(.running(.install), server: server, note: "Downloading Silo FFmpeg 8.1.3-silo4…"), ""),
            ("done", PairingRunner.preview(.succeeded("This Mac is now a Silo transcode node. Admin › Nodes shows it with VideoToolbox."), server: server), ""),
            ("waiting", PairingRunner.preview(.waiting(PairingWait(state: "failed", reason: "unreachable")), server: server), ""),
            ("failed", PairingRunner.preview(.failed("This pairing has expired or was already used. Start Add a Mac again in Admin.", at: .download), server: server), ""),
        ]
    }
}
#endif
