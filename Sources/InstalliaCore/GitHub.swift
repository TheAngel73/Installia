import Foundation

/// Le poche richieste a GitHub che servono, tutte in sola lettura.
public final class GitHub: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    /// Il repository pubblico con gli zip di tutta la suite, uno solo per tutte le app.
    public static let updates = "TheAngel73/aggiornamenti"

    private let token: String?
    private lazy var session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)

    /// Senza chiave si vedono solo le app pubblicate.
    public init(token: String? = nil) { self.token = token }

    deinit { session.finishTasksAndInvalidate() }

    // MARK: - Elenco

    /// Le app pubblicate nel repository degli aggiornamenti: l'ultima versione di ognuna.
    public func publishedApps(isAppleSilicon: Bool = Machine.isAppleSilicon) async throws -> [SuiteApp] {
        var releases: [Release] = []
        for page in 1...20 {
            let found: [Release] = try await json("/repos/\(Self.updates)/releases?per_page=100&page=\(page)")
            releases += found
            if found.count < 100 { break }
        }
        return Self.apps(in: releases, isAppleSilicon: isAppleSilicon)
    }

    /// Le release si chiamano «sequinia-v1.2»; il nome dell'app con le maiuscole è quello dello zip, «Sequinia-1.2.zip».
    static func apps(in releases: [Release], isAppleSilicon: Bool = Machine.isAppleSilicon) -> [SuiteApp] {
        var latest: [String: (version: Version, app: SuiteApp)] = [:]
        for release in releases where release.draft != true && release.prerelease != true {
            guard let mark = release.tag_name.range(of: "-v", options: .backwards),
                let version = Version(String(release.tag_name[mark.upperBound...])),
                // Lo zip può arrivare qualche minuto dopo la release: fino ad allora non conta.
                let asset = asset(in: release.assets, isAppleSilicon: isAppleSilicon), let zip = asset.browser_download_url
            else { continue }
            let key = release.tag_name[..<mark.lowerBound].lowercased()
            guard key != "installia", asset.name.lowercased().hasPrefix(key) else { continue }
            if let known = latest[key], known.version >= version { continue }
            let name = String(asset.name.prefix(key.count))
            let owner = updates.split(separator: "/")[0]
            latest[key] = (
                version,
                SuiteApp(
                    name: name, repository: "\(owner)/\(name)", summary: "", version: version.description,
                    revision: release.tag_name, source: .published(zip: zip, sha256: asset.sha256), icon: nil)
            )
        }
        return latest.values.map(\.app).sorted(by: Self.byName)
    }

    /// Le app pubblicate, più quelle che si trovano solo nei repository privati.
    public static func merge(published: [SuiteApp], own: [SuiteApp]) -> [SuiteApp] {
        func same(_ a: SuiteApp, _ b: SuiteApp) -> Bool { a.name.caseInsensitiveCompare(b.name) == .orderedSame }
        let completed = published.map { app in
            var app = app
            if let own = own.first(where: { same($0, app) }) {
                app.summary = own.summary
                app.icon = own.icon
            }
            return app
        }
        return (completed + own.filter { app in !published.contains { same($0, app) } }).sorted(by: byName)
    }

    private static func byName(_ a: SuiteApp, _ b: SuiteApp) -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }

    /// Le app per Mac fra i repository dell'utente, in ordine alfabetico. Serve la chiave.
    public func ownApps(except excluded: String = "Installia") async throws -> [SuiteApp] {
        var repositories: [Repository] = []
        for page in 1...20 {
            let found: [Repository] = try await json("/user/repos?affiliation=owner&per_page=100&page=\(page)")
            repositories += found
            if found.count < 100 { break }
        }
        let candidates = repositories.filter {
            !$0.fork && !$0.archived && $0.size > 0 && $0.name.caseInsensitiveCompare(excluded) != .orderedSame
        }
        let apps = try await withThrowingTaskGroup(of: SuiteApp?.self) { group in
            for repository in candidates { group.addTask { try await self.app(in: repository) } }
            return try await group.reduce(into: [SuiteApp]()) { if let app = $1 { $0.append(app) } }
        }
        return apps.sorted(by: Self.byName)
    }

    private func app(in repository: Repository) async throws -> SuiteApp? {
        let root = "/repos/\(repository.full_name)"
        let commit: Commit
        do {
            commit = try await json("\(root)/commits/\(Self.escape(repository.default_branch))")
        } catch Problem.github(let code, _) where code == 404 || code == 409 {
            return nil  // repository vuoto
        }
        let tree: Tree = try await json("\(root)/git/trees/\(commit.sha)?recursive=1")
        guard let recipe = Recipe(paths: tree.tree.filter { $0.type == "blob" }.map(\.path)) else { return nil }

        async let icon = file(recipe.icon, in: root, at: commit.sha)
        async let readme = file("README.md", in: root, at: commit.sha)
        let summary = try await readme.map { Recipe.summary(readme: String(decoding: $0, as: UTF8.self)) } ?? ""

        if let release = try await latestRelease(root), let asset = Self.asset(in: release.assets) {
            return SuiteApp(
                name: repository.name, repository: repository.full_name, summary: summary,
                version: Version(release.tag_name)?.description, revision: release.tag_name,
                source: .release(assetID: asset.id, sha256: asset.sha256), icon: try await icon)
        }
        let version = try await file(recipe.versionFile, in: root, at: commit.sha)
            .flatMap { Recipe.version(in: $0, path: recipe.versionFile ?? "") }
        return SuiteApp(
            name: repository.name, repository: repository.full_name, summary: summary, version: version,
            revision: commit.sha, source: .code(script: recipe.script), icon: try await icon)
    }

    private func latestRelease(_ root: String) async throws -> Release? {
        do {
            return try await json("\(root)/releases/latest")
        } catch Problem.github(404, _) {
            return nil
        }
    }

    /// Lo zip adatto a questo Mac.
    static func asset(in assets: [Asset], isAppleSilicon: Bool = Machine.isAppleSilicon) -> Asset? {
        let zips = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        let silicon = ["applesilicon", "arm64", "aarch64"], intel = ["intel", "x86_64", "x64"]
        func mentions(_ words: [String], _ asset: Asset) -> Bool { words.contains { asset.name.lowercased().contains($0) } }
        let (mine, other) = isAppleSilicon ? (silicon, intel) : (intel, silicon)
        return zips.first { mentions(mine, $0) } ?? zips.first { !mentions(other, $0) }
    }

    // MARK: - File

    private func file(_ path: String?, in root: String, at commit: String) async throws -> Data? {
        guard let path else { return nil }
        do {
            return try await data(for: request("\(root)/contents/\(Self.escape(path))?ref=\(commit)", accept: "application/vnd.github.raw+json"))
        } catch Problem.github(404, _) {
            return nil
        }
    }

    /// Scarica lo zip della release o l'archivio del codice.
    public func download(_ app: SuiteApp, to destination: URL) async throws {
        let root = "/repos/\(app.repository)"
        let request =
            switch app.source {
            case .published(let zip, _): URLRequest(url: zip)
            case .release(let id, _): request("\(root)/releases/assets/\(id)", accept: "application/octet-stream")
            case .code: request("\(root)/tarball/\(app.revision)")
            }
        do {
            let (file, response) = try await session.download(for: request)
            defer { try? FileManager.default.removeItem(at: file) }
            try Self.check(response, body: Data())
            try FileManager.default.moveItem(at: file, to: destination)
        } catch let error as URLError {
            throw Self.problem(error)
        }
    }

    // MARK: - Richieste

    private func request(_ path: String, accept: String = "application/vnd.github+json") -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.github.com" + path)!)
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Installia", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func json<T: Decodable>(_ path: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await data(for: request(path)))
    }

    private func data(for request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            try Self.check(response, body: data)
            return data
        } catch let error as URLError {
            throw Self.problem(error)
        }
    }

    private static func check(_ response: URLResponse, body: Data) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard !(200..<300).contains(code) else { return }
        if code == 401 { throw Problem.badToken }
        let message = (try? JSONDecoder().decode(Message.self, from: body))?.message
        if code == 429 || (code == 403 && message?.contains("rate limit") == true) { throw Problem.tooManyRequests }
        throw Problem.github(code, message ?? HTTPURLResponse.localizedString(forStatusCode: code))
    }

    private static func problem(_ error: URLError) -> Error {
        error.code == .cancelled ? CancellationError() : Problem.offline
    }

    static func escape(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "/-._~"))) ?? path
    }

    /// I file si scaricano da altri server di GitHub: la chiave non deve arrivare lì.
    public func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.redirected(newRequest))
    }

    static func redirected(_ request: URLRequest) -> URLRequest {
        guard request.url?.host != "api.github.com" else { return request }
        var request = request
        request.setValue(nil, forHTTPHeaderField: "Authorization")
        return request
    }

    // MARK: - Risposte

    private struct Repository: Decodable, Sendable {
        let name, full_name, default_branch: String
        let fork, archived: Bool
        let size: Int
    }
    private struct Commit: Decodable { let sha: String }
    private struct Tree: Decodable {
        struct Entry: Decodable { let path, type: String }
        let tree: [Entry]
    }
    struct Release: Decodable {
        let tag_name: String
        var draft, prerelease: Bool?
        let assets: [Asset]
    }
    struct Asset: Decodable, Equatable {
        let id: Int
        let name: String
        var digest: String?
        var browser_download_url: URL?
        var sha256: String? { digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil } }
    }
    private struct Message: Decodable { let message: String }
}

public enum Machine {
    #if arch(arm64)
        public static let isAppleSilicon = true
    #else
        public static let isAppleSilicon = false
    #endif
}
