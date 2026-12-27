import Foundation

extension GymAPI {
    /// Signaler endringer. PostgREST avgjør på nytt hvilke dokumenter medlemmet kan lese.
    func changes() -> AsyncStream<Void> {
        subscription?.cancel()
        let (stream, sink) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let listener = Task {
            defer { sink.finish() }
            guard let project else { return }
            var delay = 1
            while !Task.isCancelled {
                let start = Date()
                do {
                    try await listen(project, sink: sink)
                } catch APIError.expired {
                    sink.yield()
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    if Date().timeIntervalSince(start) > 30 { delay = 1 }
                    try? await Task.sleep(for: .seconds(delay))
                    delay = min(delay * 2, 30)
                }
            }
        }
        subscription = listener
        sink.onTermination = { _ in listener.cancel() }
        return stream
    }

    private func listen(_ project: GymProject, sink: AsyncStream<Void>.Continuation) async throws {
        var url = URLComponents(url: project.base, resolvingAgainstBaseURL: false)
        url?.scheme = "wss"
        url?.path = "/realtime/v1/websocket"
        url?.queryItems = [URLQueryItem(name: "apikey", value: project.key), URLQueryItem(name: "vsn", value: "1.0.0")]
        guard let endpoint = url?.url else { throw APIError.configuration }
        let token = try await accessToken()
        try Task.checkCancellation()
        let socket = transport.webSocketTask(with: endpoint)
        socket.resume()
        defer { socket.cancel(with: .goingAway, reason: nil) }
        try await withTaskCancellationHandler {
            let change: Fields = ["event": "*", "schema": "public", "table": "docs"]
            let settings: Fields = ["postgres_changes": .array([.object(change)]), "private": false]
            try await socket.emit(
                "phx_join", ref: "1",
                payload: [
                    "config": .object(settings), "access_token": .string(token),
                ])
            let heartbeat = Task {
                var last = token
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(20))
                        try await socket.emit("heartbeat")
                        let current = try await accessToken()
                        if last != current {
                            try await socket.emit("access_token", payload: ["access_token": .string(current)])
                            last = current
                        }
                    } catch {
                        socket.cancel(with: .goingAway, reason: nil)
                        return
                    }
                }
            }
            defer { heartbeat.cancel() }
            while !Task.isCancelled {
                guard case .string(let text) = try await socket.receive() else { continue }
                let frame = try JSONDecoder().decode(Fields.self, from: Data(text.utf8))
                let status = frame["payload"]?.object["status"]?.string
                switch frame["event"]?.string {
                case "phx_close", "phx_error": throw APIError.offline
                case "phx_reply":
                    if status == "error" { throw APIError.offline }
                case "system":
                    guard status == "ok" else { throw APIError.offline }
                    sink.yield()  // Hent endringer mellom forrige innlasting og bekreftet abonnement.
                case "postgres_changes": sink.yield()
                default: continue
                }
            }
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }
}

extension URLSessionWebSocketTask {
    fileprivate func emit(_ event: String, ref: String = UUID().uuidString, payload: Fields = [:]) async throws {
        let frame: Fields = [
            "event": .string(event), "payload": .object(payload), "ref": .string(ref),
            "topic": event == "heartbeat" ? "phoenix" : "realtime:docs",
            "join_ref": event == "heartbeat" ? .null : "1",
        ]
        let data = try JSONEncoder().encode(frame)
        try await send(.string(String(decoding: data, as: UTF8.self)))
    }
}
