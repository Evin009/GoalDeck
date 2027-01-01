import Foundation

/// A copy of the Notion vision board, plus changes made here that Notion does not have yet.
struct BoardStep: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var order: Double
    var done: Bool
    /// Ticked "Today" in Notion: chosen for the day. nil in files saved before this was added.
    var today: Bool?
}

struct BoardGoal: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var area: String
    var order: Double
    var steps: [BoardStep]
    var share: Double { steps.isEmpty ? 0 : Double(steps.filter(\.done).count) / Double(steps.count) }
}

/// The numbers of a Daily Progress row. Raw values are the Notion property names.
enum Metric: String, Codable, CaseIterable, Identifiable {
    case leetcode = "LeetCode"
    case commits = "Commits"
    case calories = "Calories"
    case water = "Water (glasses)"
    case sleep = "Sleep hours"

    var id: String { rawValue }

    /// The same targets as the board's "Wins" stars. Sleep has no star.
    var target: Double {
        switch self {
        case .leetcode: return 2
        case .commits: return 1
        case .calories: return 2470
        case .water: return 8
        case .sleep: return 7
        }
    }
    static let wins: [Metric] = [.leetcode, .commits, .calories, .water]
}

struct Board: Codable, Equatable {
    var goals: [BoardGoal] = []
    /// day -> Notion property name -> value, as last seen in Notion
    var logs: [String: [String: Double]] = [:]
    var pendingTicks: [String: Bool] = [:]
    var pendingLogs: [String: [String: Double]] = [:]
    var tickedOn: [String: String] = [:]
    var pins: [String] = []
    /// Every NeetCode problem seen as solved. nil until the first read, which only sets the starting point.
    var solved: [String]?
    var solvedPerDay: [String: Int] = [:]
    var syncedAt: Date?
    /// When NeetCode was last counted.
    var trackedAt: Date?
    /// When GitHub commits were last counted.
    var commitsAt: Date?

    var hasPending: Bool { !pendingTicks.isEmpty || !pendingLogs.isEmpty }

    func value(_ m: Metric, on day: String) -> Double {
        pendingLogs[day]?[m.rawValue] ?? logs[day]?[m.rawValue] ?? 0
    }

    func wins(on day: String) -> Int {
        Metric.wins.filter { value($0, on: day) >= $0.target }.count
    }

    /// Daily wins for the seven days that end on the given day, oldest first.
    func week(ending day: String) -> [(day: String, wins: Int)] {
        (-6...0).map { Day.adding($0, to: day) }.map { ($0, wins(on: $0)) }
    }

    var stepsDone: Int { goals.reduce(0) { $0 + $1.steps.filter(\.done).count } }
    var stepsTotal: Int { goals.reduce(0) { $0 + $1.steps.count } }

    struct Focus: Identifiable, Equatable {
        var step: BoardStep
        var goal: String
        var area: String
        var id: String { step.id }
    }

    /// Steps chosen for today in Notion first, then pinned steps, then the next open step of each goal in board order, then what was ticked today.
    func focus(on day: String) -> [Focus] {
        let sorted = goals.sorted { $0.order < $1.order }
        let all = sorted.flatMap { g in
            g.steps.sorted { $0.order < $1.order }.map { Focus(step: $0, goal: g.title, area: g.area) }
        }
        var out = all.filter { $0.step.today == true && !$0.step.done }
        for id in pins where !out.contains(where: { $0.id == id }) {
            if let pinned = all.first(where: { $0.id == id && !$0.step.done }) { out.append(pinned) }
        }
        for g in sorted {
            if let next = g.steps.filter({ !$0.done }).min(by: { $0.order < $1.order }),
               !out.contains(where: { $0.id == next.id }) {
                out.append(Focus(step: next, goal: g.title, area: g.area))
            }
        }
        return out + all.filter { $0.step.done && tickedOn[$0.id] == day }
    }

    mutating func tick(_ id: String, day: String) {
        for g in goals.indices {
            for s in goals[g].steps.indices where goals[g].steps[s].id == id {
                let done = !goals[g].steps[s].done
                goals[g].steps[s].done = done
                pendingTicks[id] = done
                tickedOn[id] = done ? day : nil
                if done { pins.removeAll { $0 == id } }
            }
        }
    }

    mutating func set(_ m: Metric, to value: Double, day: String) {
        pendingLogs[day, default: [:]][m.rawValue] = max(0, value)
    }

    /// Commits are counted every hour, on the hour.
    func commitsDue(now: Date = Date()) -> Bool {
        guard let last = commitsAt else { return true }
        let hour = Day.calendar.dateInterval(of: .hour, for: now)?.start ?? now
        return last < hour
    }

    /// NeetCode is counted every 6 hours. 21:00 comes just before the nightly check-in.
    static let trackingHours = [3, 9, 15, 21]

    func trackingDue(now: Date = Date()) -> Bool {
        guard let last = trackedAt else { return true }
        let slots = [now, now.addingTimeInterval(-86400)].flatMap { d in
            Self.trackingHours.compactMap { Day.calendar.date(bySettingHour: $0, minute: 0, second: 0, of: d) }
        }
        guard let slot = slots.filter({ $0 <= now }).max() else { return false }
        return last < slot
    }

    /// The first count of a morning finds what was solved late the evening before.
    func creditDay(now: Date = Date()) -> String {
        let today = Day.string(now)
        guard let last = trackedAt, Day.string(last) < today, Day.calendar.component(.hour, from: now) < 10 else { return today }
        return Day.adding(-1, to: today)
    }

    mutating func togglePin(_ id: String) {
        if pins.contains(id) { pins.removeAll { $0 == id } } else { pins.append(id) }
    }

    /// Counts problems that were not in the solved list before.
    mutating func sawSolved(_ refs: [String], day: String) {
        guard let before = solved else {
            solved = Array(Set(refs)).sorted()
            return
        }
        let new = Set(refs).subtracting(before)
        guard !new.isEmpty else { return }
        solvedPerDay[day, default: 0] += new.count
        solved = Set(before).union(new).sorted()
    }
}

extension Deck {
    /// Changes the board if there is one.
    mutating func withBoard(_ change: (inout Board) -> Void) {
        guard var b = board else { return }
        change(&b)
        board = b
    }
}

/// One open thing to do today, in the order it should be done.
struct Priority: Identifiable, Equatable {
    enum Source: Equatable { case today, pinned, claude, board }
    var id: String
    var title: String
    var source: Source
    /// Minutes and goal for a Claude task, the goal for a board step.
    var detail: String
    /// Set for a task from a Claude plan, nil for a board step.
    var task: DayTask?
}

extension Deck {
    /// Steps chosen for today in Notion, then pinned steps, then the day's open tasks from Claude's plans (milestones before routines),
    /// then the next open step of each goal. Finishing one moves the rest up.
    func priorities(on day: String) -> [Priority] {
        let steps = (board?.focus(on: day) ?? []).filter { !$0.step.done }
        let pins = board?.pins ?? []
        func step(_ f: Board.Focus, _ source: Priority.Source) -> Priority {
            Priority(id: f.id, title: f.step.title, source: source, detail: f.goal, task: nil)
        }
        let open = tasks(on: day).filter { !$0.done }
        let planned = open.filter(\.isMilestone) + open.filter { !$0.isMilestone }
        let chosen = steps.filter { $0.step.today == true }
        let rest = steps.filter { $0.step.today != true }
        return chosen.map { step($0, .today) }
            + rest.filter { pins.contains($0.id) }.map { step($0, .pinned) }
            + planned.map { Priority(id: $0.id, title: $0.title, source: .claude,
                                     detail: "\($0.minutes) min · \($0.goalTitle)", task: $0) }
            + rest.filter { !pins.contains($0.id) }.map { step($0, .board) }
    }

    /// Tasks and steps finished on a day.
    func finished(on day: String) -> Int {
        tasks(on: day).filter(\.done).count
            + (board?.goals.flatMap(\.steps).filter { $0.done && board?.tickedOn[$0.id] == day }.count ?? 0)
    }
}
