import CryptoKit
import XCTest

@testable import InstalliaCore

/// Costruisce e installa app vere, in cartelle temporanee.
final class InstallTests: XCTestCase {
    private var folder: URL!
    private var applications: URL { folder.appendingPathComponent("Applicazioni") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("installia-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// Uno script come quelli della suite, che crea l'app in ~/Library/Caches.
    private func project(version: String, name: String = "Prova", identifier: String = "prova.app", minimum: String = "12.0", ending: String = "") throws -> URL {
        let code = folder.appendingPathComponent("codice-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: code, withIntermediateDirectories: true)
        let script = """
            #!/bin/bash
            set -euo pipefail
            app="$HOME/Library/Caches/Prova-build/\(name).app"
            mkdir -p "$app/Contents/MacOS"
            cp /usr/bin/true "$app/Contents/MacOS/Prova"
            cat > "$app/Contents/Info.plist" <<P
            <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>\(identifier)</string>
            <key>CFBundleExecutable</key><string>Prova</string><key>CFBundlePackageType</key><string>APPL</string>
            <key>LSMinimumSystemVersion</key><string>\(minimum)</string>
            <key>CFBundleShortVersionString</key><string>\(version)</string></dict></plist>
            P
            codesign --force --sign - "$app"
            echo "opzione $1"
            \(ending)
            """
        try script.write(to: code.appendingPathComponent("build.sh"), atomically: true, encoding: .utf8)
        return code
    }

    private func build(_ code: URL, name: String = "Prova") async throws -> (Preparer, URL) {
        let preparer = try Preparer(name: name)
        addTeardownBlock { preparer.clean() }
        return (preparer, try await preparer.build(name: name, code: code, script: "build.sh"))
    }

    func testBuildsInstallsAndUpdates() async throws {
        let installer = Installer(folders: [applications])
        XCTAssertNil(installer.installed("Prova"))

        let (preparer, first) = try await build(project(version: "1.0"))
        XCTAssertTrue(first.resolvingSymlinksInPath().path.hasPrefix(preparer.folder.resolvingSymlinksInPath().path))
        XCTAssertTrue(try String(contentsOf: preparer.log, encoding: .utf8).contains("opzione --senza-domande"))
        try await installer.install(first, name: "Prova")
        XCTAssertEqual(installer.installed("Prova")?.version, "1.0")

        try await installer.install(try await build(project(version: "1.1")).1, name: "Prova")
        XCTAssertEqual(installer.installed("Prova")?.version, "1.1")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: applications.path), ["Prova.app"])
    }

    func testUpdatesADropletOnTheDesktop() async throws {
        let desktop = folder.appendingPathComponent("Scrivania")
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
        let installer = Installer(folders: [applications], desktop: desktop)
        let files = FileManager.default

        // Se non c'è ancora, va in Applicazioni come le altre.
        let first = try await build(project(version: "1.0", name: "Convertia"), name: "Convertia").1
        try await installer.install(first, name: "Convertia")
        XCTAssertEqual(try files.contentsOfDirectory(atPath: applications.path), ["Convertia.app"])

        // Spostata sulla Scrivania, si aggiorna lì.
        try files.moveItem(at: applications.appendingPathComponent("Convertia.app"), to: desktop.appendingPathComponent("Convertia.app"))
        let second = try await build(project(version: "1.1", name: "Convertia"), name: "Convertia").1
        try await installer.install(second, name: "Convertia")
        XCTAssertEqual(installer.installed("Convertia")?.version, "1.1")
        XCTAssertEqual(try files.contentsOfDirectory(atPath: desktop.path), ["Convertia.app"])
        XCTAssertEqual(try files.contentsOfDirectory(atPath: applications.path), [])

        // Le altre app sulla Scrivania non contano.
        let other = try await build(project(version: "1.0")).1
        try files.copyItem(at: other, to: desktop.appendingPathComponent("Prova.app"))
        XCTAssertNil(installer.installed("Prova"))
    }

    func testKeepsTheOldAppWhenTheNewOneIsWrong() async throws {
        let installer = Installer(folders: [applications])
        try await installer.install(try await build(project(version: "1.0")).1, name: "Prova")

        for code in [
            try project(version: "2.0", identifier: "altra.app"), try project(version: "2.0", minimum: "99.0"),
            try project(version: "2.0", ending: #"echo rotta >> "$app/Contents/Info.plist""#),
        ] {
            let app = try await build(code).1
            do {
                try await installer.install(app, name: "Prova")
                XCTFail("Doveva rifiutarla")
            } catch {}
        }
        XCTAssertEqual(installer.installed("Prova")?.version, "1.0")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: applications.path), ["Prova.app"])
    }

    func testReportsABuildThatFails() async throws {
        do {
            _ = try await build(project(version: "1.0", ending: "exit 3"))
            XCTFail("Doveva fallire")
        } catch { XCTAssertTrue(error.localizedDescription.contains("non si è compilata")) }
    }

    func testStopsWhenAFeatureIsMissing() async throws {
        let code = try project(version: "1.0", ending: "echo '  (manca LAME: niente MP3)'")
        do {
            _ = try await build(code)
            XCTFail("Doveva fermarsi")
        } catch { XCTAssertEqual(error as? Problem, .incomplete("Manca LAME: niente MP3.")) }
        let preparer = try Preparer(name: "Prova")
        addTeardownBlock { preparer.clean() }
        _ = try await preparer.build(name: "Prova", code: code, script: "build.sh", acceptIncomplete: true)
    }

    func testOpensAReleaseAndChecksIt() async throws {
        let app = try await build(project(version: "1.0")).1
        let preparer = try Preparer(name: "Prova")
        addTeardownBlock { preparer.clean() }
        try await Shell.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, preparer.archive.path])
        let digest = SHA256.hash(data: try Data(contentsOf: preparer.archive)).map { String(format: "%02x", $0) }.joined()
        let found = try await preparer.unpackRelease(name: "Prova", sha256: digest)
        XCTAssertEqual(InstalledApp(at: found)?.version, "1.0")
        do {
            _ = try await preparer.unpackRelease(name: "Prova", sha256: "00")
            XCTFail("Doveva accorgersi del file rovinato")
        } catch {}
    }

    /// Prova un progetto vero: INSTALLIA_PROGETTO=cartella swift test --filter testRealProject
    func testRealProject() async throws {
        guard let path = ProcessInfo.processInfo.environment["INSTALLIA_PROGETTO"] else { throw XCTSkip("Nessun progetto indicato") }
        let source = URL(fileURLWithPath: path), name = source.lastPathComponent
        let preparer = try Preparer(name: name)
        addTeardownBlock { preparer.clean() }
        // L'archivio di GitHub ha una cartella in più, che si toglie aprendolo.
        try await Shell.run("/usr/bin/git", ["-C", path, "archive", "--format=tar.gz", "--prefix=x/", "-o", preparer.archive.path, "HEAD"])
        let code = try await preparer.unpackCode()
        let files = FileManager.default.enumerator(atPath: code.path)?.compactMap { $0 as? String } ?? []
        let recipe = try XCTUnwrap(Recipe(paths: files))
        let app = try await preparer.build(name: name, code: code, script: recipe.script)
        let installer = Installer(folders: [applications])
        let installed = try await installer.install(app, name: name)
        print("INSTALLATA \(name) \(installed.version ?? "?")")
    }
}
