import Foundation

private final class TestLogin: LoginStore, @unchecked Sendable {
    // GymAPI serialiserer tilgang. Ingen testdata skrives til nøkkelringen.
    var value: Login?
    func read() -> Login? { value }
    func write(_ value: Login?) { self.value = value }
}

private let testUser = "11111111-1111-4111-8111-111111111111"

private final class FixtureHTTP: URLProtocol, @unchecked Sendable {
    static let refreshes = NSLock()
    nonisolated(unsafe) static var count = 0
    nonisolated(unsafe) static var connected = true
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard Self.refreshes.withLock({ Self.connected }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let url = request.url!
        precondition(url.host == "gympack-test.supabase.co")
        precondition(request.value(forHTTPHeaderField: "apikey") == "sb_publishable_fixture")
        let bearer = request.value(forHTTPHeaderField: "Authorization")
        let method = request.httpMethod ?? "GET"
        let args = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        func query(_ key: String) -> String? { args.first { $0.name == key }?.value }
        func send(_ body: String = "", _ status: Int = 200) {
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        if url.path == "/functions/v1/join" {
            precondition(bearer == nil && method == "POST")
            return send(#"{"ok":true}"#)
        }
        if url.path == "/auth/v1/token" {
            precondition(bearer == nil && method == "POST")
            let refresh = query("grant_type") == "refresh_token"
            if refresh { Self.refreshes.withLock { Self.count += 1 } }
            return send(
                """
                {"user":{"id":"\(testUser)"},"access_token":"\(refresh ? "new" : "old")","refresh_token":"fixture","expires_in":\(refresh ? 3600 : 1)}
                """)
        }
        precondition(bearer == "Bearer new")
        switch (url.path, method) {
        case ("/rest/v1/rpc/health_status", "POST"): send(#"{"on":true}"#)
        case ("/rest/v1/rpc/is_member", "POST"): send("true")
        case ("/rest/v1/rpc/invite_code", "POST"): send("null")
        case ("/rest/v1/docs", "GET"):
            precondition(query("order") == "path.asc" && query("limit") == "1000")
            if query("path") == "gt." {
                let rows = (0..<1000).map { #"{"path":"chat/other/2026-12/\#($0)","data":{"text":"hei"}}"# }
                send("[" + rows.joined(separator: ",") + "]")
            } else {
                precondition(query("path") == "gt.chat/other/2026-12/999")
                send(
                    """
                    [{"path":"invalid","data":[]},{"path":"health/\(testUser)/items/sample","data":{"steps":50}},
                     {"path":"players/\(testUser)","data":{"name":"Ada"}},
                     {"path":"workouts/\(testUser)/items/1","data":{"title":"Min tur"}}]
                    """)
            }
        case ("/rest/v1/docs", "POST"):
            precondition(request.value(forHTTPHeaderField: "Prefer")?.contains("merge-duplicates") == true)
            send("", 201)
        case ("/rest/v1/docs", "DELETE"):
            precondition(query("path") == "eq.workouts/\(testUser)/items/1")
            send("{}", 403)
        case ("/functions/v1/health", "POST"):
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
        case ("/auth/v1/logout", "POST"):
            precondition(query("scope") == "local")
            send("", 204)
        case ("/functions/v1/delete-account", "POST"): send(#"{"ok":true}"#)
        case ("/storage/v1/object/authenticated/photos/sample.jpg", "GET"): send("fixture")
        case ("/storage/v1/object/photos", "DELETE"): send("[]")
        default:
            precondition(method == "POST" && url.path.hasPrefix("/storage/v1/object/photos/\(testUser)_"))
            precondition(request.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
            send("{}")
        }
    }
}

@MainActor func networkChecks() async throws {
    let filename = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: filename) }
    precondition(GymProject(config: "url:'http://example.com',key:'sb_publishable_fixture'") == nil)
    let project = GymProject(config: "url: 'https://gympack-test.supabase.co', key: 'sb_publishable_fixture'")!
    let vault = TestLogin()
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [FixtureHTTP.self]
    let api = GymAPI(project: project, credentials: vault, cacheURL: filename, configuration: config)
    FixtureHTTP.refreshes.withLock { FixtureHTTP.count = 0 }
    let id = try await api.signIn(email: "test@example.test", password: "fixture!", code: "test1234")
    precondition(id == testUser)
    async let first = api.isMember()
    async let second = api.rpc("invite_code", [:])
    let (isMember, invitation) = try await (first, second)
    precondition(isMember && invitation == .null)
    precondition(FixtureHTTP.refreshes.withLock { FixtureHTTP.count } == 1)
    let all = try await api.load()
    precondition(all.count == 1003)
    let cache = await api.cached()
    precondition(cache == Array(all.suffix(2)))
    let saved = try Data(contentsOf: filename)
    precondition(saved.range(of: Data("Min tur".utf8)) == nil)
    let modified = Doc(path: all.last!.path, data: ["title": "Min andre tur"])
    try await api.put(modified)
    do {
        try await api.delete(all.last!.path)
        preconditionFailure()
    } catch APIError.forbidden {}
    let log = await api.cached()
    precondition(log?.last == modified)
    do {
        _ = try await api.health(["op": "sync"])
        preconditionFailure()
    } catch APIError.offline {}
    do {
        _ = try await api.photo("../invalid")
        preconditionFailure()
    } catch APIError.forbidden {}
    let picture = try await api.photo("sample.jpg")
    let uploaded = try await api.upload(picture)
    try await api.deletePhoto(uploaded)
    let avatar = try await api.upload(picture, profile: true)
    let profile = Doc(path: "players/" + id, data: ["name": "Ada", "profilePhoto": .string(avatar)])
    precondition(profile.profilePhotoID == avatar)
    precondition(Doc(path: "players/other", data: profile.data).profilePhotoID == nil)
    precondition(Doc(path: profile.path, data: ["profilePhoto": .string(uploaded)]).profilePhotoID == nil)
    try await api.put(profile)
    let local = await api.cached()
    precondition(local?.first(where: { $0.path == profile.path })?["profilePhoto"] == .null)
    try await api.deletePhoto(avatar)
    FixtureHTTP.refreshes.withLock { FixtureHTTP.connected = false }
    let offline = AppStore(api: api)
    await offline.start()
    precondition(offline.phase == .ready && offline.offline && offline.me?.name == "Ada")
    precondition(offline.docs.count == 2 && offline.records("health").isEmpty && offline.code.isEmpty)
    do {
        try await offline.delete(modified.path)
        preconditionFailure("Ingen skriving i frakoblet modus")
    } catch APIError.message {}
    FixtureHTTP.refreshes.withLock { FixtureHTTP.connected = true }
    await offline.refresh()
    precondition(!offline.offline && offline.healthStatus["on"] == true && offline.docs.count == 1003)
    do {
        try await offline.delete(modified.path)
        preconditionFailure()
    } catch APIError.forbidden {}
    precondition(offline.docs.contains { $0.path == modified.path })
    let expired = OfflineLog(all, owner: id, now: Date().addingTimeInterval(-8 * 86_400))
    try expired.save(to: filename, login: vault.value!)
    let stale = await api.cached()
    precondition(stale == nil)
    let restoredAPI = GymAPI(project: project, credentials: vault, cacheURL: filename, configuration: config)
    let restored = try await restoredAPI.restore()
    precondition(restored == testUser)
    try await restoredAPI.deleteAccount(password: "fixture!")
    precondition(vault.read() == nil && !FileManager.default.fileExists(atPath: filename.path))
    await api.logout()
    do {
        _ = try await api.load()
        preconditionFailure()
    } catch APIError.expired {}
}
