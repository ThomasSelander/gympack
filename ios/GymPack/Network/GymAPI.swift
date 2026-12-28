import Foundation

enum APIError: LocalizedError, Equatable {
    case expired, offline, keychain, invalidResponse, forbidden, configuration
    case message(String)

    var errorDescription: String? {
        switch self {
        case .expired: return "Økten er utløpt. Logg inn på nytt."
        case .offline: return "Får ikke kontakt. Sjekk nettet og prøv igjen."
        case .keychain: return "Klarte ikke å åpne nøkkelringen. Lås opp telefonen og prøv igjen."
        case .invalidResponse: return "Vi fikk et uventet svar. Prøv igjen."
        case .forbidden: return "Du har ikke tilgang til dette."
        case .configuration: return "Mangler en gyldig tilkobling til GymPack."
        case .message(let text): return text
        }
    }
}

struct GymProject: Sendable {
    let base: URL
    let key: String

    static let bundled: GymProject? = {
        guard let file = Bundle.main.url(forResource: "config", withExtension: "js"),
            let source = try? String(contentsOf: file, encoding: .utf8)
        else { return nil }
        return GymProject(config: source)
    }()

    /// Les bare de to offentlige verdiene fra nettappens konfigurasjon. Ingen JavaScript kjøres.
    init?(config: String) {
        func match(_ pattern: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                let result = regex.firstMatch(in: config, range: NSRange(config.startIndex..., in: config)),
                let range = Range(result.range(at: 1), in: config)
            else { return nil }
            return String(config[range])
        }
        guard let url = match(#"\burl\s*:\s*['"](https://[a-z0-9-]+\.supabase\.co)['"]"#),
            let base = URL(string: url),
            let key = match(#"\bkey\s*:\s*['"](sb_publishable_[a-zA-Z0-9_-]+)['"]"#)
        else { return nil }
        self.base = base
        self.key = key
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

actor GymAPI {
    static let healthURL = GymProject.bundled?.base.appending(path: "functions/v1/health").absoluteString ?? ""
    let project: GymProject?
    let transport: URLSession
    private let credentials: any LoginStore
    private let cacheURL: URL
    private var login: Login?
    private var refreshing: Task<Login, Error>?
    private var generation = UUID()
    private var logRevision = 0
    private var avatars: [String: Task<Data, Error>] = [:]
    var subscription: Task<Void, Never>?

    init(
        project: GymProject? = .bundled, credentials: (any LoginStore)? = nil,
        cacheURL: URL = URL.cachesDirectory.appending(path: "GymPack/log"),
        configuration: URLSessionConfiguration = .ephemeral
    ) {
        self.project = project
        self.credentials = credentials ?? DeviceKeychain(project: project?.base.host ?? "unknown")
        self.cacheURL = cacheURL
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 90
        transport = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }

    deinit { transport.invalidateAndCancel() }

    func restore() throws -> String? {
        guard project != nil else { throw APIError.configuration }
        if login == nil { login = try credentials.read() }
        return login?.uid
    }

    func signIn(email: String, password: String, code: String?) async throws -> String {
        let revision = generation
        let form: Fields = [
            "email": .string(email.trimmingCharacters(in: .whitespacesAndNewlines)),
            "password": .string(password),
        ]
        if let code {
            var signup = form
            signup["code"] = .string(code.trimmingCharacters(in: .whitespacesAndNewlines))
            let result = try await request("functions/v1/join", method: "POST", fields: signup, authenticated: false)
            guard try decode(result).object["ok"]?.bool == true else { throw APIError.invalidResponse }
        }
        let response = try await request(
            "auth/v1/token", method: "POST", query: ["grant_type": "password"],
            fields: form, authenticated: false)
        let newLogin = try Login(answer: decode(response))
        guard generation == revision else { throw CancellationError() }
        try credentials.write(newLogin)
        reset()
        login = newLogin
        return newLogin.uid
    }

    private func reset() {
        for task in avatars.values { task.cancel() }
        avatars.removeAll()
        generation = UUID()
        subscription?.cancel()
        subscription = nil
        refreshing?.cancel()
        refreshing = nil
        login = nil
        try? FileManager.default.removeItem(at: cacheURL)
    }

    private func clear() {
        reset()
        try? credentials.write(nil)
    }

    func logout() async {
        let previous = login
        clear()
        if let previous {
            _ = try? await request(
                "auth/v1/logout", method: "POST", query: ["scope": "local"],
                authenticated: false, token: previous.access)
        }
    }

    func deleteAccount(password: String) async throws {
        let result = try await request(
            "functions/v1/delete-account", method: "POST",
            fields: ["password": .string(password)])
        guard try decode(result).object["ok"]?.bool == true else { throw APIError.invalidResponse }
        clear()
    }

    /// Alle samtidige kall deler én fornyelse slik at samme engangskode aldri brukes to ganger.
    func accessToken(rejected: String? = nil) async throws -> String {
        guard let current = login else { throw APIError.expired }
        if let refreshing { return try await refreshing.value.access }
        if current.expires.timeIntervalSinceNow > 60 && rejected != current.access { return current.access }
        let revision = generation
        let task = Task<Login, Error> {
            let data = try await request(
                "auth/v1/token", method: "POST", query: ["grant_type": "refresh_token"],
                fields: ["refresh_token": .string(current.refresh)], authenticated: false)
            let updated = try Login(answer: decode(data), previous: current)
            guard generation == revision else { throw CancellationError() }
            try credentials.write(updated)
            login = updated
            return updated
        }
        refreshing = task
        defer { if generation == revision { refreshing = nil } }
        do { return try await task.value.access } catch APIError.expired {
            if generation == revision { clear() }
            throw APIError.expired
        }
    }

    private func decode(_ data: Data) throws -> JSON {
        guard let json = try? JSONDecoder().decode(JSON.self, from: data) else { throw APIError.invalidResponse }
        return json
    }

    private func request(
        _ endpoint: String, method: String = "GET", query: [String: String] = [:],
        fields: Fields? = nil, jpeg: Data? = nil, authenticated: Bool = true,
        token: String? = nil
    ) async throws -> Data {
        guard let project else { throw APIError.configuration }
        let revision = generation
        var url = project.base.appending(path: endpoint)
        if !query.isEmpty { url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(project.key, forHTTPHeaderField: "apikey")
        if let fields {
            req.httpBody = try JSONEncoder().encode(fields)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let jpeg {
            req.httpBody = jpeg
            req.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        }
        if endpoint == "rest/v1/docs" && method == "POST" {
            req.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        }
        if endpoint == "functions/v1/health" || endpoint == "functions/v1/delete-account" { req.timeoutInterval = 75 }
        if endpoint == "auth/v1/logout" { req.timeoutInterval = 5 }
        var bearer = authenticated ? try await accessToken() : token
        for attempt in 0...1 {
            guard generation == revision else { throw CancellationError() }
            if let bearer { req.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
            let data: Data
            let response: URLResponse
            do { (data, response) = try await transport.data(for: req) } catch let error as URLError
                where error.code == .cancelled
            { throw CancellationError() } catch { throw APIError.offline }
            guard generation == revision else { throw CancellationError() }
            guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
            let status = http.statusCode
            if (200..<300).contains(status) { return data }
            if status == 429 { throw APIError.message("For mange forsøk. Vent litt og prøv igjen.") }
            if endpoint == "functions/v1/delete-account" {
                if status == 404 { throw APIError.message("Kontosletting er ikke aktivert på serveren ennå.") }
                if status >= 500 {
                    throw APIError.message("Slettingen ble avbrutt. Noen bilder kan være fjernet. Prøv igjen.")
                }
            }
            if status >= 500 { throw APIError.offline }
            if endpoint == "auth/v1/token" {
                if query["grant_type"] == "refresh_token" { throw APIError.expired }
                throw APIError.message("Feil e-post eller passord.")
            }
            if status == 401, authenticated {
                if attempt == 0 {
                    bearer = try await accessToken(rejected: bearer)
                    continue
                }
                clear()
                throw APIError.expired
            }
            if endpoint.hasPrefix("functions/"), let message = try? decode(data).object["error"]?.string,
                !message.isEmpty, message.count <= 200
            {
                throw APIError.message(message)
            }
            if status == 403 { throw APIError.forbidden }
            throw APIError.message("Forespørselen ble avvist. Sjekk opplysningene og prøv igjen.")
        }
        throw APIError.invalidResponse
    }

    func isMember() async throws -> Bool {
        let member = try await rpc("is_member", [:]).bool
        if !member { try? FileManager.default.removeItem(at: cacheURL) }
        return member
    }

    func rpc(_ name: String, _ args: Fields) async throws -> JSON {
        let data = try await request("rest/v1/rpc/" + name, method: "POST", fields: args)
        return try decode(data)
    }

    func health(_ args: Fields) async throws -> JSON {
        let data = try await request("functions/v1/health", method: "POST", fields: args)
        return try decode(data)
    }

    func cached() -> [Doc]? {
        guard let login else { return nil }
        return try? OfflineLog.read(from: cacheURL, login: login)
    }

    // Et annet medlem kan lagre en ugyldig verdi i jsonb-feltet. Hopp over kun den raden.
    private struct Row: Decodable {
        let path: String
        let data: JSON
    }

    func load() async throws -> [Doc] {
        let before = logRevision
        var docs: [Doc] = []
        var cursor = ""
        repeat {
            let data = try await request(
                "rest/v1/docs",
                query: [
                    "select": "path,data", "path": "gt." + cursor, "order": "path.asc", "limit": "1000",
                ])
            guard let page = try? JSONDecoder().decode([Row].self, from: data) else { throw APIError.invalidResponse }
            for row in page {
                if case .object(let fields) = row.data { docs.append(Doc(path: row.path, data: fields)) }
            }
            guard page.count == 1000, let next = page.last?.path else { break }
            guard next != cursor else { throw APIError.invalidResponse }
            cursor = next
        } while true
        if let login, before == logRevision {
            try? OfflineLog(docs, owner: login.uid).save(to: cacheURL, login: login)
        }
        return docs
    }

    // Behold siste bekreftede endring selv om appen lukkes før neste sanntidsoppdatering.
    private func updateLog(_ path: String, with doc: Doc?) {
        guard let login, OfflineLog.includes(path, owner: login.uid) else { return }
        logRevision += 1
        var docs = (cached() ?? []).filter { $0.path != path }
        if let doc { docs.append(doc) }
        try? OfflineLog(docs, owner: login.uid).save(to: cacheURL, login: login)
    }

    func put(_ doc: Doc) async throws {
        _ = try await request(
            "rest/v1/docs", method: "POST",
            fields: [
                "path": .string(doc.path), "data": .object(doc.data), "updated_at": .string(Date().ISO8601Format()),
            ])
        updateLog(doc.path, with: doc)
    }

    func delete(_ path: String) async throws {
        _ = try await request("rest/v1/docs", method: "DELETE", query: ["path": "eq." + path])
        updateLog(path, with: nil)
    }

    func upload(_ jpeg: Data, profile: Bool = false) async throws -> String {
        guard let login else { throw APIError.expired }
        guard !jpeg.isEmpty && jpeg.count <= 8_388_608 else { throw APIError.message("Velg et bilde under 8 MB.") }
        let id = login.uid + (profile ? "_profile_" : "_") + UUID().uuidString.lowercased() + ".jpg"
        _ = try await request("storage/v1/object/photos/" + id, method: "POST", jpeg: jpeg)
        return id
    }

    // Samme profil kan vises mange ganger i chatten. Del én forespørsel per bilde i denne økten.
    func avatar(_ id: String) async throws -> Data {
        if let task = avatars[id] { return try await task.value }
        if avatars.count >= 48, let first = avatars.keys.first { avatars[first] = nil }
        let task = Task {
            let data = try await photo(id)
            guard data.count <= 512_000 else { throw APIError.invalidResponse }
            return data
        }
        avatars[id] = task
        do { return try await task.value }
        catch { avatars[id] = nil; throw error }
    }

    func photo(_ id: String) async throws -> Data {
        guard id.range(of: #"^[a-zA-Z0-9_-][a-zA-Z0-9_.-]{3,119}$"#, options: .regularExpression) != nil
        else { throw APIError.forbidden }
        return try await request("storage/v1/object/authenticated/photos/" + id)
    }

    func deletePhoto(_ id: String) async throws {
        avatars[id] = nil
        guard let login, id.hasPrefix(login.uid + "_"), !id.contains("/") else { throw APIError.forbidden }
        _ = try await request("storage/v1/object/photos", method: "DELETE", fields: ["prefixes": .array([.string(id)])])
    }
}
