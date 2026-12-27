import InstalliaCore
import SwiftUI
import XCTest

@testable import Installia

/// Con INSTALLIA_IMMAGINI=cartella salva le immagini delle finestre.
final class WindowTests: XCTestCase {
    @MainActor
    func testWindows() throws {
        Theme.install()
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "Resources/Fonts/inter.woff2") as CFURL, .process, nil)

        let connect = Suite()
        connect.screen = .connect
        try save(connect, "collega")

        let list = Suite()
        list.screen = .list
        let icon = NSImage(contentsOfFile: "Resources/AppIcon.icns")
        func entry(_ name: String, _ status: Status, installed: String? = nil, _ phase: Suite.Entry.Phase = .idle) throws -> Suite.Entry {
            let app = SuiteApp(
                name: name, repository: "a/\(name)", summary: "Una descrizione presa dal README, abbastanza lunga da occupare anche la seconda riga dell'elenco",
                version: "1.2", revision: "1", source: .code(script: "build.sh"), icon: nil)
            return Suite.Entry(app: app, installed: try installed.map(fakeApp), status: status, phase: phase, icon: icon)
        }
        list.entries = [
            try entry("Alfa", .upToDate, installed: "1.2"),
            try entry("Beta", .updateAvailable, installed: "1.1"),
            try entry("Gamma", .notInstalled),
            try entry("Delta", .notInstalled, .working("Compilo, può volerci qualche minuto…")),
            try entry("Zeta", .updateAvailable, installed: "1.1", .incomplete("Manca LAME: l'esportazione in MP3 non sarà disponibile. Non l'ho ancora installata.")),
            try entry("Epsilon", .notInstalled, .failed("Epsilon non si è compilata. I dettagli sono nel registro.", log: URL(fileURLWithPath: "/tmp/x"))),
        ]
        list.entries[2].icon = nil
        XCTAssertEqual(list.pending.map(\.app.name), ["Beta", "Gamma", "Zeta", "Epsilon"])
        try save(list, "elenco")
    }

    private func fakeApp(_ version: String) throws -> InstalledApp {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let plist = "<plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>x</string><key>CFBundleShortVersionString</key><string>\(version)</string></dict></plist>"
        try Data(plist.utf8).write(to: url.appendingPathComponent("Contents/Info.plist"))
        return try XCTUnwrap(InstalledApp(at: url))
    }

    @MainActor
    private func save(_ suite: Suite, _ name: String) throws {
        let size = NSSize(width: 580, height: 560)
        let view = NSHostingView(rootView: MainView(suite: suite).frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let image = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        image.size = size
        view.cacheDisplay(in: view.bounds, to: image)
        guard let folder = ProcessInfo.processInfo.environment["INSTALLIA_IMMAGINI"] else { return }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }
}
