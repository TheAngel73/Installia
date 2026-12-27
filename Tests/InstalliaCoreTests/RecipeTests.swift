import XCTest

@testable import InstalliaCore

final class RecipeTests: XCTestCase {
    func testRecognizesTheScriptsOfTheSuite() {
        let shell = Recipe(paths: ["README.md", "VERSIONE", "mac/crea_app.sh", "static/icona.png", "mac/icona.png"])
        XCTAssertEqual(shell?.script, "mac/crea_app.sh")
        XCTAssertEqual(shell?.versionFile, "VERSIONE")
        XCTAssertEqual(shell?.icon, "mac/icona.png")

        let package = Recipe(paths: ["Package.swift", "Resources/AppIcon.icns", "scripts/Info.plist", "scripts/build.sh"])
        XCTAssertEqual(package?.script, "scripts/build.sh")
        XCTAssertEqual(package?.versionFile, "scripts/Info.plist")
        XCTAssertEqual(package?.icon, "Resources/AppIcon.icns")
    }

    func testIgnoresOtherRepositories() {
        XCTAssertNil(Recipe(paths: ["README.md", "index.html"]))
        XCTAssertNil(Recipe(paths: ["build.sh", "Dockerfile"]))
    }

    func testReadsVersions() {
        XCTAssertEqual(Recipe.version(in: Data("1.6.1\n".utf8), path: "a/VERSIONE"), "1.6.1")
        let plist = "<plist version=\"1.0\"><dict><key>CFBundleShortVersionString</key><string>0.1.0</string></dict></plist>"
        XCTAssertEqual(Recipe.version(in: Data(plist.utf8), path: "Info.plist"), "0.1.0")
    }

    func testSummaryIsTheFirstSentence() {
        let readme = "## 📷 Prova\n\nCatalogo di **foto** per Mac, versione 1.2 e oltre.\nPensato per archivi.\n\n- altro"
        XCTAssertEqual(Recipe.summary(readme: readme), "Catalogo di foto per Mac, versione 1.2 e oltre")
        XCTAssertEqual(Recipe.summary(readme: "# Solo titolo"), "")
    }

    func testVersionOrder() {
        XCTAssertLessThan(Version("1.9")!, Version("1.10")!)
        XCTAssertLessThan(Version("1.6")!, Version("v1.6.1")!)
        XCTAssertEqual(Version("v1.6")!, Version("1.6.0")!)
        XCTAssertNil(Version("ultima"))
    }

    func testStatus() {
        func status(_ installed: String?, receipt: Receipt? = nil) -> Status {
            let app = SuiteApp(
                name: "Prova", repository: "a/Prova", summary: "", version: "1.2", revision: "nuovo",
                source: .code(script: "build.sh"), icon: nil)
            return Status(app: app, isInstalled: installed != nil, installed: installed, receipt: receipt)
        }
        XCTAssertEqual(status(nil), .notInstalled)
        XCTAssertEqual(status("1.1"), .updateAvailable)
        XCTAssertEqual(status("1.2"), .upToDate)
        XCTAssertEqual(status("1.3", receipt: Receipt(revision: "vecchio", version: "1.3")), .upToDate)
        XCTAssertEqual(status("1.2", receipt: Receipt(revision: "vecchio", version: "1.2")), .updateAvailable)
        XCTAssertEqual(status("1.2", receipt: Receipt(revision: "nuovo", version: "1.2")), .upToDate)
        // Installata a mano dopo Installia: il vecchio appunto non vale più.
        XCTAssertEqual(status("1.2", receipt: Receipt(revision: "vecchio", version: "1.1")), .upToDate)
    }

    func testChoosesTheZipForThisMac() {
        let silicon = GitHub.Asset(id: 1, name: "App-AppleSilicon.zip"), intel = GitHub.Asset(id: 2, name: "App-Intel.zip")
        let notes = GitHub.Asset(id: 3, name: "note.txt"), any = GitHub.Asset(id: 4, name: "App.zip")
        XCTAssertEqual(GitHub.asset(in: [notes, intel, silicon], isAppleSilicon: true), silicon)
        XCTAssertEqual(GitHub.asset(in: [silicon, any], isAppleSilicon: false), any)
        XCTAssertNil(GitHub.asset(in: [silicon], isAppleSilicon: false))
    }

    func testPublishedReleasesDoNotLookAtTheReceipt() {
        let app = SuiteApp(
            name: "Prova", repository: "a/Prova", summary: "", version: "1.2", revision: "prova-v1.2",
            source: .published(zip: URL(string: "https://github.com/x.zip")!, sha256: nil), icon: nil)
        let receipt = Receipt(revision: "commit", version: "1.2")
        XCTAssertEqual(Status(app: app, isInstalled: true, installed: "1.2", receipt: receipt), .upToDate)
        XCTAssertEqual(Status(app: app, isInstalled: true, installed: "1.1", receipt: receipt), .updateAvailable)
    }

    private func release(_ tag: String, _ zip: String?, draft: Bool = false) -> GitHub.Release {
        let assets = zip.map { [GitHub.Asset(id: 1, name: $0, browser_download_url: URL(string: "https://github.com/\($0)"))] } ?? []
        return GitHub.Release(tag_name: tag, draft: draft, prerelease: false, assets: assets)
    }

    func testFindsTheLatestPublishedVersions() {
        let apps = GitHub.apps(
            in: [
                release("prova-v1.9", "Prova-1.9.zip"), release("prova-v1.10", "Prova-1.10-AppleSilicon.zip"),
                release("prova-v2.0", nil), release("prova-v3.0", "Prova-3.0.zip", draft: true),
                release("altra-v1.0", "Altra-1.0.zip"), release("installia-v9", "Installia-9.zip"), release("v1.0", "Boh.zip"),
            ], isAppleSilicon: true)
        XCTAssertEqual(apps.map(\.name), ["Altra", "Prova"])
        XCTAssertEqual(apps.map(\.version), ["1.0", "1.10"])
        XCTAssertEqual(apps[1].repository, "TheAngel73/Prova")
    }

    func testPublishedAppsWinOverPrivateOnes() {
        func own(_ name: String) -> SuiteApp {
            SuiteApp(name: name, repository: "TheAngel73/\(name)", summary: "Descrizione", version: "9", revision: "x", source: .code(script: "build.sh"), icon: nil)
        }
        let published = GitHub.apps(in: [release("prova-v1.0", "Prova-1.0.zip")])
        let all = GitHub.merge(published: published, own: [own("Prova"), own("Nuova")])
        XCTAssertEqual(all.map(\.name), ["Nuova", "Prova"])
        XCTAssertEqual(all[1].version, "1.0")
        XCTAssertEqual(all[1].summary, "Descrizione")
    }

    /// Con INSTALLIA_RETE=1 scarica davvero un'app dal repository pubblico.
    func testDownloadsAPublishedApp() async throws {
        guard ProcessInfo.processInfo.environment["INSTALLIA_RETE"] != nil else { throw XCTSkip("Prova con la rete spenta") }
        let github = GitHub()
        let apps: [SuiteApp]
        do { apps = try await github.publishedApps(isAppleSilicon: true) } catch Problem.tooManyRequests { throw XCTSkip("Troppe richieste a GitHub") }
        print("PUBBLICATE", apps.map { "\($0.name) \($0.version ?? "?")" })
        let app = try XCTUnwrap(apps.first)
        guard case .published(_, let sha256) = app.source else { return XCTFail("Non è pubblicata") }
        XCTAssertNotNil(sha256)
        let preparer = try Preparer(name: app.name)
        addTeardownBlock { preparer.clean() }
        try await github.download(app, to: preparer.archive)
        let found = try await preparer.unpackRelease(name: app.name, sha256: sha256)
        XCTAssertEqual(InstalledApp(at: found)?.version, app.version)
    }

    func testTokenStaysOnGitHub() {
        var request = URLRequest(url: URL(string: "https://altro.example/file")!)
        request.setValue("Bearer x", forHTTPHeaderField: "Authorization")
        XCTAssertNil(GitHub.redirected(request).value(forHTTPHeaderField: "Authorization"))
        request.url = URL(string: "https://api.github.com/repositories/1")
        XCTAssertNotNil(GitHub.redirected(request).value(forHTTPHeaderField: "Authorization"))
    }
}
