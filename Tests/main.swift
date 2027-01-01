import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }

// 2027-01-04 is a Monday.
check(Day.weekday("2027-01-04") == 1 && Day.weekday("2027-01-10") == 7, "weekdays")
check(Day.adding(1, to: "2028-02-28") == "2028-02-29" && Day.date("2027-02-30") == nil, "leap day, bad date")
check(Day.range("2027-01-01", "2027-12-31").count == 365, "year has 365 days")

let daily = PlanTask(id: "a", title: "Read", minutes: 10, weekdays: [1, 2, 3, 4, 5, 6, 7])
var plan = Plan(summary: "", realityCheck: "", start: "2027-01-04",
                phases: [Phase(title: "P", start: "2027-01-04", end: "2027-01-13", tasks: [daily])],
                milestones: [])
let goal = Goal(id: "g", title: "G", details: "", deadline: "2027-01-13", minutesPerDay: 30, color: 0, plan: plan)
var deck = Deck(goals: [goal])
deck.toggle(taskID: "a", day: "2027-01-04")
deck.toggle(taskID: "a", day: "2027-01-05")
var p = deck.progress(goal, today: "2027-01-07")
check(abs(p.done - 0.2) < 1e-9 && abs(p.expected - 0.3) < 1e-9 && p.missed == 1, "progress, expected, missed")
check(deck.streak(today: "2027-01-06") == 2 && deck.streak(today: "2027-01-07") == 0, "streak")
deck.toggle(taskID: "a", day: "2027-01-05")
check(deck.completions.count == 1, "untick")
deck.toggle(taskID: "zzz", day: "2027-01-05")
check(deck.completions.count == 1, "unknown task ignored")

// Re-plan from the 9th: work done is kept, earlier missed tasks are dropped.
plan.start = "2027-01-09"
plan.phases = [Phase(title: "P2", start: "2027-01-09", end: "2027-01-13", tasks: [PlanTask(id: "b", title: "R", minutes: 8, weekdays: Array(1...7))])]
deck.goals[0].plan = plan
p = deck.progress(deck.goals[0], today: "2027-01-09")
check(abs(p.done - 0.2) < 1e-9 && p.missed == 0 && p.done == p.expected, "re-plan keeps work, clears missed")
check(deck.tasks(on: "2027-01-04").map(\.done) == [true], "history survives re-plan")
for d in Day.range("2027-01-09", "2027-01-13") { deck.toggle(taskID: "b", day: d) }
check(deck.progress(deck.goals[0], today: "2027-01-13").done == 1, "can reach 100%")

let store = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
try store.update { $0 = deck }
check(try store.load() == deck, "save and load")
DispatchQueue.concurrentPerform(iterations: 40) { i in
    _ = try? store.update { $0.completions.append(Completion(taskID: "\(i)", goalID: "x", day: "2027-01-01", title: "", minutes: 1)) }
}
check(try store.load().completions.count == deck.completions.count + 40, "simultaneous writes all kept")
try Data("broken".utf8).write(to: store.file)
check((try? store.update { _ in }) == nil, "damaged file is not overwritten")
check(try String(contentsOf: store.file, encoding: .utf8) == "broken", "damaged file left as it was")

check((try? Planner.parse(Data(#"{"is_error":true,"result":"limit"}"#.utf8), start: "a", deadline: "b")) == nil, "Claude error surfaces")

// MARK: The Notion board
let old = try JSONDecoder().decode(Deck.self, from: Data(#"{"goals":[],"completions":[]}"#.utf8))
check(old.board == nil, "files from the first version still load")
check(NeetCodeList.refs(["two-sum", "3sum"]).count == 2
    && NeetCodeList.refs(["status": "ok", "problems": ["two-sum": true, "x": NSNull(), "total": 7]] as [String: Any]) == ["two-sum"]
    && NeetCodeList.refs([["problemId": "a"], ["slug": "b"]]) == ["a", "b"], "NeetCode answer shapes")
var nb = Board()
nb.sawSolved(["a", "b"], day: "d1"); nb.sawSolved(["a", "b", "c"], day: "d1"); nb.sawSolved(["a"], day: "d1"); nb.sawSolved(["a", "c", "d"], day: "d2")
check(nb.solvedPerDay == ["d1": 1, "d2": 1], "only newly solved problems count")

func at(_ day: String, _ h: Int, _ m: Int = 0) -> Date { Day.calendar.date(bySettingHour: h, minute: m, second: 0, of: Day.date(day)!)! }
nb.trackedAt = at("2027-01-05", 9, 1)
check(!nb.trackingDue(now: at("2027-01-05", 14, 59)) && nb.trackingDue(now: at("2027-01-05", 15)), "counts every 6 hours")
nb.trackedAt = at("2027-01-05", 21, 1)
check(!nb.trackingDue(now: at("2027-01-06", 2, 59)) && nb.trackingDue(now: at("2027-01-06", 8)), "a time missed while asleep is made up")
check(nb.creditDay(now: at("2027-01-06", 8)) == "2027-01-05" && nb.creditDay(now: at("2027-01-06", 16)) == "2027-01-06" && nb.creditDay(now: at("2027-01-05", 22, 30)) == "2027-01-05", "late-night problems go to the evening before")

check(nb.creditDay(now: at("2027-01-06", 9, 15)) == "2027-01-05", "a first count after 9am still credits the evening before")

nb.commitsAt = at("2027-01-05", 9, 1)
check(!nb.commitsDue(now: at("2027-01-05", 9, 59)) && nb.commitsDue(now: at("2027-01-05", 10)) && nb.commitsDue(now: at("2027-01-06", 9, 30)), "commits are counted every hour")
check(Board().commitsDue(), "a first sync counts commits")

var wk = Board()
wk.logs["2027-01-05"] = [Metric.commits.rawValue: 1, Metric.water.rawValue: 8]
let seven = wk.week(ending: "2027-01-06")
check(seven.map(\.day) == Day.range("2026-12-31", "2027-01-06") && seven.map(\.wins) == [0, 0, 0, 0, 0, 2, 0], "seven days of wins")

var pd = Deck(goals: [Goal(id: "g", title: "G", details: "", deadline: "2027-01-13", minutesPerDay: 30, color: 0,
    plan: Plan(summary: "", realityCheck: "", start: "2027-01-04", phases: [Phase(title: "P", start: "2027-01-04", end: "2027-01-13", tasks: [daily])],
               milestones: [Milestone(id: "m", title: "Test", date: "2027-01-04", minutes: 5)]))])
var pb = Board()
pb.goals = [BoardGoal(id: "x", title: "X", area: "Mind", order: 0, steps: [
    BoardStep(id: "s1", title: "One", order: 0, done: false), BoardStep(id: "s2", title: "Two", order: 1, done: false),
    BoardStep(id: "s3", title: "Three", order: 2, done: false)])]
pb.pins = ["s3"]
pd.board = pb
check(pd.priorities(on: "2027-01-04").map(\.title) == ["Three", "Test", "Read", "One"], "pinned, then Claude, then board")
pd.withBoard { $0.tick("s3", day: "2027-01-04"); $0.tick("s1", day: "2027-01-04") }
pd.toggle(taskID: "m", day: "2027-01-04")
check(pd.priorities(on: "2027-01-04").map(\.title) == ["Read", "Two"] && pd.finished(on: "2027-01-04") == 3, "the rest move up")
var chosen = pb
chosen.pins = ["s2"]
chosen.goals[0].steps[2].today = true
pd.board = chosen
check(pd.priorities(on: "2027-01-04").prefix(2).map(\.title) == ["Three", "Two"], "steps chosen for today come before pins")
chosen.pins = ["s3"]
pd.board = chosen
check(pd.priorities(on: "2027-01-04").filter { $0.title == "Three" }.count == 1, "a step that is chosen and pinned shows once")
chosen.tick("s3", day: "2027-01-04")
pd.board = chosen
check(!pd.priorities(on: "2027-01-04").contains { $0.title == "Three" }, "a chosen step leaves the list when done")
let saved = try JSONDecoder().decode(BoardStep.self, from: Data(#"{"id":"a","title":"A","order":1,"done":false}"#.utf8))
check(saved.today == nil, "files saved before Today still load")

if CommandLine.arguments.contains("sync") {
    let local = URL(string: "http://127.0.0.1:8123/")!
    let s = Store(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let api = Notion(token: "good", base: local), today = Day.today
    var solved = ["a"]
    func sync() async throws -> [String] {
        try await BoardSync.run(store: s, notion: api, track: true, commits: true,
            github: { [today: try await GitHub.commits(user: "Evin009", day: today, base: local)] }, neetcode: { solved })
    }
    func remote(_ id: String) async throws -> [String: Any] {
        let all = try await Web.json(URLRequest(url: local.appendingPathComponent("dump")), "x")
        return (all[id] as? [String: Any])?["properties"] as? [String: Any] ?? [:]
    }
    func num(_ p: [String: Any], _ k: String) -> Double? { ((p[k] as? [String: Any])?["number"] as? NSNumber)?.doubleValue }
    check(try await sync().isEmpty, "first sync works")
    var b = try s.load().board!
    check(b.goals.count == 2 && b.stepsTotal == 120 && b.stepsDone == 1, "all pages of steps arrive")
    check(b.focus(on: today).map(\.step.title) == ["Step 2", "Step 61"], "next step of each goal")
    check(b.value(.commits, on: today) == 4 && b.value(.leetcode, on: today) == 0, "commits counted, NeetCode starts at 0")
    let made = try await remote("new")
    check(num(made, "Commits") == 4 && made["Month"] != nil, "missing day row is made, with month")
    try s.update { $0.withBoard { $0.tick("s2", day: today); $0.set(.water, to: 3, day: today) } }
    solved.append("b")
    _ = try await sync()
    b = try s.load().board!
    let step = try await remote("s2"), row = try await remote("new")
    check((step["Done"] as? [String: Any])?["checkbox"] as? Bool == true, "tick reaches Notion")
    check(num(row, "Water (glasses)") == 3 && num(row, "LeetCode") == 1 && !b.hasPending, "water and NeetCode reach Notion")
    check(b.focus(on: today).last?.step.done == true, "ticked step stays in view today")
    _ = try await api.call("PATCH", "pages/new", ["properties": ["LeetCode": ["number": 5]]])
    _ = try await sync()
    check(try s.load().board!.value(.leetcode, on: today) == 5, "a higher number typed in Notion wins")
    let p2 = try await BoardSync.run(store: s, notion: api, track: true, commits: true, github: { throw SyncError(message: "down") }, neetcode: { throw SyncError(message: "signed out") })
    let kept = try s.load().board!.value(.commits, on: today)
    check(p2.count == 2 && kept == 4, "a failing source is reported, nothing lost")
    try s.update { $0.withBoard { $0.set(.water, to: 6, day: today) } }
    let quiet = try await BoardSync.run(store: s, notion: api, track: false, commits: false, github: { throw SyncError(message: "called") }, neetcode: { throw SyncError(message: "called") })
    let after = try await remote("new")
    check(quiet.isEmpty && num(after, "Water (glasses)") == 6 && num(after, "Commits") == 4, "between counts only Notion is synced")
    _ = try await api.call("PATCH", "pages/s9", ["properties": ["Today": ["checkbox": true]]])
    _ = try await api.call("PATCH", "pages/new", ["properties": ["Date": ["date": ["start": Day.adding(-1, to: today)]], "Calories": ["number": 2500]]])
    _ = try await sync()
    b = try s.load().board!
    check(b.focus(on: today).first?.step.title == "Step 9", "a step ticked Today in Notion comes first")
    check(b.value(.calories, on: Day.adding(-1, to: today)) == 2500, "numbers added to yesterday in Notion arrive")
    let trackedBefore = try s.load().board!.trackedAt
    let hourly = try await BoardSync.run(store: s, notion: api, track: false, commits: true, github: { [today: 9] }, neetcode: { throw SyncError(message: "called") })
    b = try s.load().board!
    check(hourly.isEmpty && b.value(.commits, on: today) == 9 && b.trackedAt == trackedBefore && !b.commitsDue(), "an hourly count updates commits and leaves NeetCode alone")
    let bad = Notion(token: "bad", base: local)
    try s.update { $0.withBoard { $0.tick("s3", day: today) } }
    do { _ = try await BoardSync.run(store: s, notion: bad, track: true, commits: true, github: { [:] }, neetcode: { [] }); check(false, "bad token") } catch { print("     ", error.localizedDescription); check(true, "bad token reported") }
    check(try s.load().board!.pendingTicks["s3"] == true, "tick waits when Notion is unreachable")
}

if CommandLine.arguments.contains("live") {
    let cases = [("Read 24 books this year", "", "2027-12-31", 30), ("Run a half marathon", "I can run 3 km now", "2027-06-30", 60),
                 ("Become fluent in Japanese", "complete beginner", "2027-03-01", 15)]
    for (title, details, deadline, limit) in cases {
        let start = "2027-01-01", t0 = Date()
        let plan = try Planner.ask(Planner.newGoalPrompt(title: title, details: details, deadline: deadline, minutes: limit, today: start), start: start, deadline: deadline)
        print("\n== \(title) in \(Int(Date().timeIntervalSince(t0)))s, busiest day \(Planner.busiestDay(plan, deadline: deadline)) of \(limit) min\n\(plan.summary)\nREALITY: \(plan.realityCheck)")
        for ph in plan.phases { print(" \(ph.start)…\(ph.end) \(ph.title)"); ph.tasks.forEach { print("    \($0.minutes)m \($0.weekdays) \($0.title)") } }
        plan.milestones.forEach { print("  * \($0.date) \($0.minutes)m \($0.title)") }
        let g = Goal(title: title, details: details, deadline: deadline, minutesPerDay: limit, color: 0, plan: plan)
        check(Day.range(start, deadline).contains { !Deck(goals: [g]).tasks(on: $0).isEmpty }, "plan has tasks")
        if limit == 60 {
            let from = "2027-02-10"
            let new = try Planner.ask(try Planner.changePrompt(goal: g, deck: Deck(goals: [g]), request: "I hurt my knee and can only train 3 days a week", start: from), start: from, deadline: deadline)
            print("-- CHANGED: \(new.summary)\nREALITY: \(new.realityCheck)")
            new.phases.forEach { ph in print(" \(ph.start)…\(ph.end) \(ph.title)"); ph.tasks.forEach { print("    \($0.minutes)m \($0.weekdays) \($0.title)") } }
        }
    }
}
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
