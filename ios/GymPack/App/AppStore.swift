import SwiftUI
import UserNotifications

enum AppTab: Hashable { case home, training, meals, body, chat }
enum Phase: Equatable {
    case loading, login, join, profile, ready
    case failed(String)
}

@MainActor @Observable
final class AppStore {
    let api: GymAPI
    var phase: Phase = .loading
    var invite = ""
    var code = ""
    var tab = AppTab.home
    var replyID: String?
    var workoutID: String?
    var notice = ""
    private(set) var uid = ""
    private(set) var offline = false
    private(set) var docs: [Doc] = []
    private(set) var players: [Doc] = []
    private(set) var season = Season()
    private(set) var healthStatus: Fields = [:]
    private(set) var reminders = false
    private(set) var readThrough = 0.0
    private(set) var timeline: [Doc] = []
    private(set) var workoutIndex: [String: Doc] = [:]
    private var groups = [String: [Doc]]()
    private var scores = [String: Score]()
    private var revision = 0
    private var loading = false
    private var pending = false
    private var toastTask: Task<Void, Never>?
    private var lastSync = Date.distantPast
    private var refreshTask: Task<Void, Never>?
    private var session = UUID()
    private(set) var preview = false

    init(api: GymAPI = GymAPI()) { self.api = api }

    var me: Doc? { player(uid) }
    var workouts: [Doc] { records("workouts") }
    var unread: Int {
        records("chat").filter { $0.uid != uid && $0["t"].double > readThrough }.count
    }
    func markRead() {
        readThrough = max(readThrough, records("chat").map { $0["t"].double }.max() ?? 0)
        if !preview { UserDefaults.standard.set(readThrough, forKey: "read." + uid) }
    }
    func player(_ id: String) -> Doc? { players.first { $0.id == id } }
    func records(_ kind: String) -> [Doc] { groups[kind] ?? [] }
    func score(_ id: String) -> Score { scores[id] ?? Score() }

    func toast(_ text: String) {
        notice = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { notice = "" }
        }
    }

    private func install(_ documents: [Doc]) {
        docs = documents
        season = Season(documents.first { $0.path == "config/season" }?.data ?? [:])
        players = documents.filter { $0.path == "players/" + $0.id && !$0.name.isEmpty }
            .sorted { $0["joined"].double < $1["joined"].double }
        let members = Set(players.map(\.id))
        groups = Dictionary(
            grouping: documents.filter { doc in
                let p = doc.path.split(separator: "/", omittingEmptySubsequences: false)
                guard !doc.id.isEmpty, members.contains(doc.uid) else { return false }
                switch p.first {
                case "likes", "players": return p.count == 2
                case "workouts":
                    return p.count == 4 && p[2] == "items" && Day.valid(doc.day)
                        && (1...172800).contains(doc["sec"].int)
                case "chat": return p.count == 4 && doc["t"].double > 0 && !doc["text"].string.isEmpty
                case "data": return p.count == 4 && p[1] == "users" && doc.uid == uid
                default: return p.count == 4 && p[2] == "items"
                }
            }
        ) { String($0.path.prefix { $0 != "/" }) }
        workoutIndex = Dictionary(workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var events: [(Date, Doc)] = (records("chat") + workouts).map { ($0.activityTime, $0) }
        events.sort { a, b in
            if a.0 == b.0 { return a.1.path < b.1.path }
            return a.0 < b.0
        }
        timeline = events.map { $0.1 }
        let runs = Dictionary(grouping: workouts, by: \.uid)
        let tests = Dictionary(grouping: records("measures"), by: \.uid)
        scores = [:]
        for p in players {
            scores[p.id] = Score(season, player: p, workouts: runs[p.id] ?? [], measures: tests[p.id] ?? [])
        }
        #if os(iOS)
        if !preview && (!offline || me == nil) {
            if me != nil {
                let points = score(uid).points
                WidgetScore.publish(WidgetScore(points: points, goal: season.goal, place: place, members: players.count))
            } else {
                WidgetScore.publish(nil)
            }
        }
        #endif
    }

    #if DEBUG
        func fixture(_ rows: [Doc], id: String, health: Fields = [:]) {
            preview = true
            uid = id
            code = "demogruppe"
            healthStatus = health
            install(rows)
            phase = .ready
        }
    #endif

    func start() async {
        guard !preview else { return }
        do {
            guard let id = try await api.restore() else {
                #if os(iOS)
                WidgetScore.publish(nil)
                #endif
                phase = .login
                return
            }
            await enter(id)
        } catch { phase = .failed(error.localizedDescription) }
    }

    private func enter(_ id: String) async {
        session = UUID()
        lastSync = .distantPast
        uid = id
        readThrough = UserDefaults.standard.double(forKey: "read." + id)
        reminders = UserDefaults.standard.bool(forKey: "reminders." + id)
        await refresh()
    }

    func authenticate(email: String, password: String, code: String?) async throws {
        guard !preview else { throw APIError.offline }
        let id = try await api.signIn(email: email, password: password, code: code)
        await enter(id)
    }

    func join(_ value: String) async throws {
        guard try await rpc("join_group", ["code": .string(value)]).bool else {
            throw APIError.message("Feil gruppekode. Be eieren om en ny invitasjon.")
        }
        await refresh()
    }

    func logout() async {
        session = UUID()
        refreshTask?.cancel()
        phase = .loading
        loading = false
        pending = false
        uid = ""
        invite = ""
        code = ""
        replyID = nil
        workoutID = nil
        healthStatus = [:]
        reminders = false
        offline = false
        tab = .home
        notice = ""
        install([])
        if !preview {
            Reminder.cancel()
            await api.logout()
        }
        phase = .login
    }

    func syncIfNeeded() async {
        guard !preview, phase == .ready, !offline,
            healthStatus["garmin"]?.bool == true,
            (healthStatus["garmin_err"]?.string ?? "").isEmpty,
            Date().timeIntervalSince(lastSync) >= 300
        else { return }
        if let raw = healthStatus["garmin_at"]?.string, let date = HealthText.parseTimestamp(raw),
            Date().timeIntervalSince(date) < 300
        {
            return
        }
        lastSync = Date()
        let current = session
        let result = try? await health(["op": "sync"])
        if current == session && result?.object["ran"]?.bool == true { await refresh() }
    }

    func watch() async {
        guard !preview, !uid.isEmpty else { return }
        let current = session
        let stream = await api.changes()
        await syncIfNeeded()
        for await _ in stream {
            guard session == current, !Task.isCancelled else { return }
            await refresh()
        }
    }

    func refresh() async {
        guard !preview, !uid.isEmpty else { return }
        guard !loading else {
            pending = true
            return
        }
        loading = true
        let current = session
        defer {
            if current == session {
                loading = false
                if pending {
                    pending = false
                    refreshTask = Task { await refresh() }
                }
            }
        }
        let before = revision
        do {
            let member = try await api.isMember()
            guard current == session else { return }
            guard member else {
                install([])
                healthStatus = [:]
                code = ""
                Reminder.cancel()
                phase = .join
                return
            }
            async let status = try? api.rpc("health_status", [:])
            async let invitation = try? api.rpc("invite_code", [:])
            let rows = try await api.load()
            let (health, ownerCode) = await (status, invitation)
            guard current == session else { return }
            guard revision == before else {
                pending = true
                return
            }
            healthStatus = health?.object ?? [:]
            code = ownerCode?.string ?? ""
            offline = false
            invite = ""
            if rows != docs { install(rows) }
            phase = me == nil ? .profile : .ready
            updateReminders()
        } catch is CancellationError {
            if current == session && phase == .loading { pending = true }
        } catch {
            guard current == session else { return }
            if error as? APIError == .expired {
                await logout()
                toast(error.localizedDescription)
            } else if error as? APIError == .offline, phase == .ready {
                offline = true
            } else if error as? APIError == .offline, let rows = await api.cached(),
                current == session, rows.contains(where: { $0.path == "players/" + uid })
            {
                offline = true
                install(rows)
                phase = .ready
            } else if phase == .ready {
                toast(error.localizedDescription)
            } else {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func put(_ path: String, _ data: Fields) async throws {
        let row = Doc(path: path, data: data)
        try await save(path, row: row)
    }

    func delete(_ path: String) async throws { try await save(path, row: nil) }

    private func save(_ path: String, row: Doc?) async throws {
        let current = session
        guard !uid.isEmpty else { throw APIError.expired }
        guard !offline else { throw APIError.message("Du er frakoblet. Koble til nettet og oppdater før du lagrer.") }
        if !preview {
            do {
                if let row { try await api.put(row) } else { try await api.delete(path) }
            } catch APIError.expired {
                if session == current { await logout() }
                throw APIError.expired
            }
        }
        guard session == current else { throw CancellationError() }
        revision += 1
        var rows = docs.filter { $0.path != path }
        if let row { rows.append(row) }
        install(rows)
        if phase == .profile && me != nil { phase = .ready }
        if !preview { updateReminders() }
    }

    func rpc(_ name: String, _ args: Fields = [:]) async throws -> JSON {
        guard !preview else { throw APIError.offline }
        return try await api.rpc(name, args)
    }
    func health(_ args: Fields) async throws -> JSON {
        guard !preview else { throw APIError.offline }
        return try await api.health(args)
    }
    func upload(_ jpeg: Data, profile: Bool = false) async throws -> String {
        guard !preview && !offline else { throw APIError.offline }
        return try await api.upload(jpeg, profile: profile)
    }
    func deletePhoto(_ id: String) async {
        if !preview && id.hasPrefix(uid + "_") { try? await api.deletePhoto(id) }
    }

    func enableReminders(_ enabled: Bool) async throws {
        guard !preview else { throw APIError.offline }
        if enabled {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if !allowed { throw APIError.message("Tillat varsler for GymPack i Innstillinger på telefonen.") }
        }
        reminders = enabled
        UserDefaults.standard.set(enabled, forKey: "reminders." + uid)
        if enabled { updateReminders() } else { Reminder.cancel() }
    }

    private func updateReminders() {
        guard reminders, phase == .ready, !offline, !preview else { return }
        let workouts = Set(workouts.filter { $0.uid == uid }.map(\.day))
        let meals = Set(records("meals").filter { $0.uid == uid }.map(\.day))
        Reminder.schedule(season, done: workouts.intersection(meals))
    }
}

enum Reminder {
    static let ids = (0..<30).map { "gympack.day.\($0)" }

    static func cancel() {
        #if os(iOS)
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        #endif
    }

    static func dates(_ season: Season, done: Set<String>, now: Date) -> [DateComponents] {
        let calendar = HealthText.oslo
        let firstDay = max(HealthText.serverDay(now), season.start)
        return ids.indices.compactMap { i in
            let day = Day.plus(firstDay, i)
            guard day <= season.end, !done.contains(day) else { return nil }
            var c = Day.calendar.dateComponents([.year, .month, .day], from: Day.date(day))
            c.timeZone = calendar.timeZone
            c.hour = 20
            guard let when = calendar.date(from: c), when > now else { return nil }
            return c
        }
    }

    static func schedule(_ season: Season, done: Set<String>) {
        #if os(iOS)
            cancel()
            for (id, c) in zip(ids, dates(season, done: done, now: Date())) {
                let content = UNMutableNotificationContent()
                content.title = "GymPack"
                content.body = "Har du husket å logge dagens trening og middag?"
                content.sound = .default
                let trigger = UNCalendarNotificationTrigger(dateMatching: c, repeats: false)
                UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: id, content: content, trigger: trigger),
                    withCompletionHandler: nil)
            }
        #endif
    }
}
