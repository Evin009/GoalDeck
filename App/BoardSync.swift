import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct SyncError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

enum Web {
    static func json(_ request: URLRequest, _ service: String) async throws -> [String: Any] {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status), let object else {
            switch (service, status) {
            case ("Notion", 401):
                throw SyncError(message: "Notion did not accept the token. Copy it again in Settings.")
            case ("Notion", 404):
                throw SyncError(message: "Notion cannot see the board yet. Give your connection access to the “Evin 2027” page.")
            default:
                throw SyncError(message: "\(service) answered \(status): \(object?["message"] as? String ?? "no details")")
            }
        }
        return object
    }
}

struct Notion {
    var token: String
    var base = URL(string: "https://api.notion.com/v1/")!

    // The data sources behind the "Evin 2027" page.
    static let goals = "4484cab9-aa0c-81af-b086-000b9796320b"
    static let steps = "4484cab9-aa0c-8106-bcae-000b92d35649"
    static let days = "4484cab9-aa0c-81d0-81e0-000b06e7a059"
    static let chapters = "4484cab9-aa0c-817a-b23d-000b16266d52"

    func call(_ method: String, _ path: String, _ body: [String: Any]) async throws -> [String: Any] {
        var r = URLRequest(url: base.appendingPathComponent(path))
        r.httpMethod = method
        r.timeoutInterval = 30
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("2025-09-03", forHTTPHeaderField: "Notion-Version")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await Web.json(r, "Notion")
    }

    func rows(_ source: String, _ query: [String: Any] = [:]) async throws -> [[String: Any]] {
        var out: [[String: Any]] = [], body = query
        while true {
            let page = try await call("POST", "data_sources/\(source)/query", body)
            out += page["results"] as? [[String: Any]] ?? []
            guard page["has_more"] as? Bool == true, let next = page["next_cursor"] as? String else { return out }
            body["start_cursor"] = next
        }
    }

    // MARK: Reading properties

    static func property(_ row: [String: Any], _ name: String) -> [String: Any] {
        (row["properties"] as? [String: Any])?[name] as? [String: Any] ?? [:]
    }
    static func title(_ row: [String: Any], _ name: String) -> String {
        (property(row, name)["title"] as? [[String: Any]] ?? []).compactMap { $0["plain_text"] as? String }.joined()
    }
    static func number(_ row: [String: Any], _ name: String) -> Double? {
        (property(row, name)["number"] as? NSNumber)?.doubleValue
    }
    static func id(_ row: [String: Any]) -> String { row["id"] as? String ?? "" }

    static func board(goals: [[String: Any]], steps: [[String: Any]]) -> [BoardGoal] {
        goals.map { g in
            let mine = steps.filter { s in
                (property(s, "Goal")["relation"] as? [[String: Any]] ?? []).contains { $0["id"] as? String == id(g) }
            }
            return BoardGoal(
                id: id(g), title: title(g, "Goal"),
                area: (property(g, "Area")["select"] as? [String: Any])?["name"] as? String ?? "",
                order: number(g, "Order") ?? 999,
                steps: mine.map {
                    BoardStep(id: id($0), title: title($0, "Step"), order: number($0, "Order") ?? 999,
                              done: property($0, "Done")["checkbox"] as? Bool ?? false,
                              today: property($0, "Today")["checkbox"] as? Bool ?? false)
                }.sorted { $0.order < $1.order })
        }.sorted { $0.order < $1.order }
    }

    /// The Daily Progress row of a day, or nil if there is none.
    func findDay(_ day: String) async throws -> [String: Any]? {
        try await rows(Self.days, ["filter": ["property": "Date", "date": ["equals": day]]]).first
    }

    /// The Daily Progress row of a day, made if it is missing.
    func dayRow(_ day: String) async throws -> [String: Any] {
        if let row = try await findDay(day) { return row }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, MMM d"
        var properties: [String: Any] = [
            "Day": ["title": [["text": ["content": f.string(from: Day.date(day) ?? Date())]]]],
            "Date": ["date": ["start": day]],
        ]
        let months = try await rows(Self.chapters, [
            "filter": ["and": [
                ["property": "Kind", "select": ["equals": "2027 month"]],
                ["property": "Dates", "date": ["on_or_before": day]],
            ]],
            "sorts": [["property": "Dates", "direction": "descending"]],
        ])
        if let month = months.first { properties["Month"] = ["relation": [["id": Self.id(month)]]] }
        return try await call("POST", "pages", ["parent": ["type": "data_source_id", "data_source_id": Self.days], "properties": properties])
    }
}

enum GitHub {
    /// Public commits by this person on one local day, on the default branches GitHub indexes.
    static func commits(user: String, day: String, base: URL = URL(string: "https://api.github.com/")!) async throws -> Int {
        guard let noon = Day.date(day) else { return 0 }
        let start = Day.calendar.startOfDay(for: noon)
        let end = (Day.calendar.date(byAdding: .day, value: 1, to: start) ?? start).addingTimeInterval(-1)
        let f = ISO8601DateFormatter()
        f.timeZone = Day.calendar.timeZone
        var c = URLComponents(url: base.appendingPathComponent("search/commits"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "q", value: "author:\(user) author-date:\(f.string(from: start))..\(f.string(from: end))"),
                        URLQueryItem(name: "per_page", value: "1")]
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var r = URLRequest(url: c.url!)
        r.timeoutInterval = 30
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("GoalDeck", forHTTPHeaderField: "User-Agent")
        return (try await Web.json(r, "GitHub")["total_count"] as? NSNumber)?.intValue ?? 0
    }
}

enum NeetCodeList {
    /// NeetCode's answer is a list of problems, or a map of problem to true, sometimes one level down.
    static func refs(_ json: Any) -> [String] {
        if let list = json as? [Any] {
            return list.compactMap { item in
                if let s = item as? String { return s.isEmpty ? nil : s }
                guard let d = item as? [String: Any] else { return nil }
                return ["problemId", "slug", "id", "link", "url", "name"].lazy.compactMap { d[$0] as? String }.first
            }
        }
        guard let map = json as? [String: Any] else { return [] }
        for key in ["completedProblems", "completed", "problems", "data"] {
            if let inner = map[key], inner is [Any] || inner is [String: Any] { return refs(inner) }
        }
        return map.filter { ($0.value as? Bool) == true || $0.value is [String: Any] }.map(\.key)
    }
}

enum BoardSync {
    /// Sends what changed here, then takes the board's current state. Returns what could not be tracked.
    static func run(store: Store, notion: Notion, track: Bool, commits countCommits: Bool, github: () async throws -> [String: Int],
                    neetcode: () async throws -> [String]) async throws -> [String] {
        var problems: [String] = []
        let today = Day.today

        // 1. Ticks made in GoalDeck.
        for (id, done) in try store.load().board?.pendingTicks ?? [:] {
            _ = try await notion.call("PATCH", "pages/\(id)", ["properties": ["Done": ["checkbox": done]]])
            try store.update { $0.withBoard { if $0.pendingTicks[id] == done { $0.pendingTicks[id] = nil } } }
        }

        // 2. Goals and steps.
        let goalRows = try await notion.rows(Notion.goals)
        let stepRows = try await notion.rows(Notion.steps)
        let goals = Notion.board(goals: goalRows, steps: stepRows)
        try store.update { deck in
            var b = deck.board ?? Board()
            b.goals = goals
            // Ticks made while this was loading stay.
            for g in b.goals.indices {
                for s in b.goals[g].steps.indices {
                    if let p = b.pendingTicks[b.goals[g].steps[s].id] { b.goals[g].steps[s].done = p }
                }
            }
            deck.board = b
        }

        // 3. Automatic numbers. One failing source does not stop the rest.
        var commits: [String: Int] = [:]
        if countCommits {
            do { commits = try await github() } catch { problems.append("GitHub: \(error.localizedDescription)") }
        }
        if track {
            do {
                let refs = try await neetcode()
                try store.update { $0.withBoard { $0.sawSolved(refs, day: $0.creditDay()) } }
            } catch { problems.append("NeetCode: \(error.localizedDescription)") }
        }

        // 4. Daily rows. A higher number typed into Notion is never lowered by tracking.
        let board = try store.load().board ?? Board()
        let yesterday = Day.adding(-1, to: today)
        let days = Set([today]).union(commits.filter { $0.value > 0 }.keys).union(board.pendingLogs.keys)
            .union(track ? [yesterday].filter { board.solvedPerDay[$0] != nil } : [])
        // Yesterday is read too, as a check-in may be answered after midnight. Reading never makes a row.
        for day in days.union([yesterday]).sorted() {
            let found = days.contains(day) ? try await notion.dayRow(day) : try await notion.findDay(day)
            guard let row = found else { continue }
            var values: [String: Double] = [:]
            for m in Metric.allCases { values[m.rawValue] = Notion.number(row, m.rawValue) }
            let seen = values
            let auto: [Metric: Int] = [.commits: commits[day] ?? 0, .leetcode: board.solvedPerDay[day] ?? 0]
            for (m, n) in auto where Double(n) > (values[m.rawValue] ?? 0) { values[m.rawValue] = Double(n) }
            let pending = board.pendingLogs[day] ?? [:]
            for (name, v) in pending { values[name] = v }
            let changed = values.filter { seen[$0.key] != $0.value }
            if !changed.isEmpty {
                _ = try await notion.call("PATCH", "pages/\(Notion.id(row))",
                                          ["properties": changed.mapValues { ["number": $0] }])
            }
            try store.update { $0.withBoard { b in
                b.logs[day] = values
                for (name, v) in pending where b.pendingLogs[day]?[name] == v { b.pendingLogs[day]?[name] = nil }
                if b.pendingLogs[day]?.isEmpty == true { b.pendingLogs[day] = nil }
            } }
        }
        try store.update { $0.withBoard {
            $0.syncedAt = Date()
            if track { $0.trackedAt = Date() }
            if countCommits { $0.commitsAt = Date() }
        } }
        return problems
    }
}
