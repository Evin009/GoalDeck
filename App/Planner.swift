import Foundation

struct PlannerError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// Asks Claude Code, signed in with the user's own Claude plan, to write or change a plan.
enum Planner {
    static let schema = """
    {"type":"object","additionalProperties":false,"required":["summary","realityCheck","phases","milestones"],"properties":{\
    "summary":{"type":"string"},"realityCheck":{"type":"string"},\
    "phases":{"type":"array","minItems":1,"items":{"type":"object","additionalProperties":false,\
    "required":["title","start","end","tasks"],"properties":{"title":{"type":"string"},"start":{"type":"string"},"end":{"type":"string"},\
    "tasks":{"type":"array","minItems":1,"items":{"type":"object","additionalProperties":false,"required":["title","minutes","weekdays"],\
    "properties":{"title":{"type":"string"},"minutes":{"type":"integer"},"weekdays":{"type":"array","items":{"type":"integer"}}}}}}}},\
    "milestones":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["title","date","minutes"],\
    "properties":{"title":{"type":"string"},"date":{"type":"string"},"minutes":{"type":"integer"}}}}}}
    """

    static let system = """
    You are the planning coach inside a goal-tracking desktop widget. Turn one goal into small daily tasks that reach it by the deadline.

    How the plan works:
    - phases: consecutive date ranges that together cover the plan from its first day to the deadline, without overlapping. Use 2 to 6 for a long goal, 1 for a goal of a few weeks.
    - Each phase has 1 to 4 repeating tasks. weekdays lists the days a task appears: 1 = Monday ... 7 = Sunday.
    - milestones: one-off tasks on a single date, such as a check, a test, a booking or a finished piece. Use 0 to 10.
    - Dates are yyyy-MM-dd and lie between the first day and the deadline.

    Rules:
    - The minutes of all tasks on any one day, milestones included, must fit the person's daily limit. On a milestone's day, count the repeating tasks that fall on that weekday too.
    - Each task is one concrete action that can be ticked off, in at most 45 characters, with its amount: "Read 15 pages", not "Work on reading".
    - Increase difficulty gradually across phases. Keep rest days where the goal needs them, such as physical training.
    - summary: one or two sentences on the approach.
    - realityCheck: if the goal does not fit the time available, say so plainly and say what this plan will reach instead. Otherwise an empty string.
    - For health, money or legal goals stay with safe, conservative steps, and mention a professional in realityCheck where one is needed.
    """

    static func newGoalPrompt(title: String, details: String, deadline: String, minutes: Int, today: String) -> String {
        """
        Goal: \(title)
        Details: \(details.isEmpty ? "none given" : details)
        First day of the plan: \(today) (weekday \(Day.weekday(today)))
        Deadline: \(deadline)
        Daily limit: \(minutes) minutes
        """
    }

    static func changePrompt(goal: Goal, deck: Deck, request: String, start: String) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let plan = String(decoding: try encoder.encode(goal.plan), as: UTF8.self)
        let p = deck.progress(goal)
        let recent = Day.range(Day.adding(-14, to: start), Day.adding(-1, to: start)).flatMap { day in
            deck.tasks(on: day).filter { $0.goalID == goal.id }.map { "\(day) \($0.done ? "done" : "missed"): \($0.title)" }
        }
        return newGoalPrompt(title: goal.title, details: goal.details, deadline: goal.deadline,
                             minutes: goal.minutesPerDay, today: start) + """


        This goal already has a plan. Write a new one that replaces it from the first day above, building on what is done.
        Progress so far: \(Int(p.done * 100))% of the current plan, \(p.missed) tasks missed.
        Last 14 days:
        \(recent.isEmpty ? "nothing scheduled" : recent.joined(separator: "\n"))
        Current plan: \(plan)

        What the person asks for: \(request.isEmpty ? "Adjust the plan so that I can still reach the goal." : request)
        """
    }

    private struct Reply: Decodable {
        struct Task: Decodable { var title: String; var minutes: Int; var weekdays: [Int] }
        struct Phase: Decodable { var title: String; var start: String; var end: String; var tasks: [Task] }
        struct Milestone: Decodable { var title: String; var date: String; var minutes: Int }
        var summary: String
        var realityCheck: String
        var phases: [Phase]
        var milestones: [Milestone]
    }

    private struct Envelope: Decodable {
        var is_error: Bool?
        var result: String?
        var structured_output: Reply?
    }

    static func parse(_ data: Data, start: String, deadline: String) throws -> Plan {
        let envelope: Envelope
        do { envelope = try JSONDecoder().decode(Envelope.self, from: data) } catch {
            throw PlannerError(message: "Claude's answer could not be read. Try again.")
        }
        if envelope.is_error == true {
            throw PlannerError(message: "Claude reported a problem: \(envelope.result ?? "unknown")")
        }
        guard let r = envelope.structured_output else {
            throw PlannerError(message: "Claude did not return a plan. Try again, or describe the goal in more detail.")
        }
        func minutes(_ n: Int) -> Int { min(max(n, 1), 600) }
        let phases: [Phase] = r.phases.compactMap { p in
            guard Day.date(p.start) != nil, Day.date(p.end) != nil else { return nil }
            let first = max(p.start, start), last = min(p.end, deadline)
            let tasks: [PlanTask] = p.tasks.compactMap { t in
                let days = Set(t.weekdays).filter { (1...7).contains($0) }.sorted()
                return days.isEmpty ? nil : PlanTask(title: t.title, minutes: minutes(t.minutes), weekdays: days)
            }
            return first <= last && !tasks.isEmpty ? Phase(title: p.title, start: first, end: last, tasks: tasks) : nil
        }
        let milestones = r.milestones
            .filter { Day.date($0.date) != nil && $0.date >= start && $0.date <= deadline }
            .map { Milestone(title: $0.title, date: $0.date, minutes: minutes($0.minutes)) }
        guard !phases.isEmpty else {
            throw PlannerError(message: "Claude's plan had no usable tasks. Try again.")
        }
        return Plan(summary: r.summary, realityCheck: r.realityCheck, start: start, phases: phases, milestones: milestones)
    }

    /// The most minutes the plan asks for on any single day.
    static func busiestDay(_ plan: Plan, deadline: String) -> Int {
        let goal = Goal(title: "", details: "", deadline: deadline, minutesPerDay: 0, color: 0, plan: plan)
        let deck = Deck(goals: [goal])
        return Day.range(plan.start, deadline).map { deck.tasks(on: $0).reduce(0) { $0 + $1.minutes } }.max() ?? 0
    }

    // MARK: Running Claude Code

    static func findClaude() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let usual = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                     "\(home)/.claude/local/claude"]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/claude" }
        if let hit = usual.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) { return hit }
        // Otherwise ask the login shell, which knows the user's own PATH.
        guard FileManager.default.isExecutableFile(atPath: "/bin/zsh"),
              let r = try? run("/bin/zsh", ["-lic", "command -v claude"], input: "", timeout: 15) else { return nil }
        return String(decoding: r.out, as: UTF8.self).split(separator: "\n").map(String.init)
            .last { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Blocks until Claude answers, so call it off the main thread.
    static func ask(_ prompt: String, start: String, deadline: String) throws -> Plan {
        guard let claude = findClaude() else {
            throw PlannerError(message: "Claude Code was not found on this Mac. Install it, sign in once by running “claude” in Terminal, then try again.")
        }
        let r = try run(claude, ["-p", "--tools", "", "--strict-mcp-config", "--no-session-persistence",
                                 "--output-format", "json", "--system-prompt", system, "--json-schema", schema],
                        input: prompt, timeout: 300)
        if r.status != 0, (try? JSONDecoder().decode(Envelope.self, from: r.out)) == nil {
            let text = String(decoding: r.err.isEmpty ? r.out : r.err, as: UTF8.self)
            throw PlannerError(message: "Claude Code stopped with an error: \(text.prefix(400))")
        }
        return try parse(r.out, start: start, deadline: deadline)
    }

    static func run(_ path: String, _ arguments: [String], input: String, timeout: TimeInterval) throws
        -> (status: Int32, out: Data, err: Data) {
        // Files rather than pipes: a full pipe would block the child.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GoalDeck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = ["in", "out", "err"].map { dir.appendingPathComponent($0) }
        try Data(input.utf8).write(to: files[0])
        try Data().write(to: files[1])
        try Data().write(to: files[2])

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        // With a key set, Claude Code would bill the API instead of using the signed-in plan.
        env["ANTHROPIC_API_KEY"] = nil
        env["ANTHROPIC_AUTH_TOKEN"] = nil
        let bin = URL(fileURLWithPath: path).deletingLastPathComponent().path
        env["PATH"] = [bin, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"].joined(separator: ":")
        process.environment = env
        process.standardInput = try FileHandle(forReadingFrom: files[0])
        process.standardOutput = try FileHandle(forWritingTo: files[1])
        process.standardError = try FileHandle(forWritingTo: files[2])

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            throw PlannerError(message: "Claude took too long to answer. Try again.")
        }
        return (process.terminationStatus, try Data(contentsOf: files[1]), try Data(contentsOf: files[2]))
    }
}
