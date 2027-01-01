import Foundation

/// Calendar days are stored as "yyyy-MM-dd" strings, so they sort and compare as text.
enum Day {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    static func string(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        // Noon avoids days that start late because of daylight saving.
        guard let date = calendar.date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return nil }
        return string(date) == day ? date : nil
    }

    static var today: String { string(Date()) }

    static func adding(_ n: Int, to day: String) -> String {
        guard let d = date(day), let r = calendar.date(byAdding: .day, value: n, to: d) else { return day }
        return string(r)
    }

    /// 1 = Monday ... 7 = Sunday
    static func weekday(_ day: String) -> Int {
        guard let d = date(day) else { return 1 }
        return (calendar.component(.weekday, from: d) + 5) % 7 + 1
    }

    static func range(_ first: String, _ last: String) -> [String] {
        guard date(first) != nil, date(last) != nil else { return [] }
        var out: [String] = [], day = first
        while day <= last, out.count < 4000 {
            out.append(day)
            day = adding(1, to: day)
        }
        return out
    }
}

struct PlanTask: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var minutes: Int
    /// 1 = Monday ... 7 = Sunday
    var weekdays: [Int]
}

struct Phase: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var start: String
    var end: String
    var tasks: [PlanTask]
}

struct Milestone: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var date: String
    var minutes: Int
}

struct Plan: Codable, Equatable {
    var summary: String
    var realityCheck: String
    var start: String
    var phases: [Phase]
    var milestones: [Milestone]
}

struct Completion: Codable, Equatable {
    var taskID: String
    var goalID: String
    var day: String
    var title: String
    var minutes: Int
}

struct Goal: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var title: String
    var details: String
    var deadline: String
    var minutesPerDay: Int
    var color: Int
    var plan: Plan
}

/// One task on one day.
struct DayTask: Identifiable, Equatable {
    var id: String { taskID + "@" + day }
    var taskID: String
    var goalID: String
    var goalTitle: String
    var color: Int
    var day: String
    var title: String
    var minutes: Int
    var isMilestone: Bool
    var done: Bool
}

struct Progress: Equatable {
    var done: Double
    var expected: Double
    /// Tasks from earlier days of the current plan that are still open.
    var missed: Int
    var status: String {
        if done >= 1 { return "Done" }
        return missed == 0 ? "On track" : "\(missed) missed"
    }
}

struct Deck: Codable, Equatable {
    var goals: [Goal] = []
    var completions: [Completion] = []
    /// Optional, so that files saved before the Notion board existed still load.
    var board: Board?

    private func occurrences(_ goal: Goal, on day: String) -> [DayTask] {
        guard day >= goal.plan.start else { return [] }
        func make(_ id: String, _ title: String, _ minutes: Int, _ milestone: Bool) -> DayTask {
            DayTask(taskID: id, goalID: goal.id, goalTitle: goal.title, color: goal.color, day: day,
                    title: title, minutes: minutes, isMilestone: milestone, done: false)
        }
        var out: [DayTask] = []
        let weekday = Day.weekday(day)
        for phase in goal.plan.phases where phase.start <= day && day <= phase.end {
            for t in phase.tasks where t.weekdays.contains(weekday) {
                out.append(make(t.id, t.title, t.minutes, false))
            }
        }
        for m in goal.plan.milestones where m.date == day {
            out.append(make(m.id, m.title, m.minutes, true))
        }
        return out
    }

    /// Everything planned for a day, plus anything completed that day under an earlier plan.
    func tasks(on day: String) -> [DayTask] {
        var out: [DayTask] = []
        for goal in goals {
            let finished = completions.filter { $0.day == day && $0.goalID == goal.id }
            var planned = occurrences(goal, on: day)
            for i in planned.indices {
                planned[i].done = finished.contains { $0.taskID == planned[i].taskID }
            }
            let plannedIDs = Set(planned.map(\.taskID))
            out += planned
            out += finished.filter { !plannedIDs.contains($0.taskID) }.map {
                DayTask(taskID: $0.taskID, goalID: goal.id, goalTitle: goal.title, color: goal.color, day: day,
                        title: $0.title, minutes: $0.minutes, isMilestone: false, done: true)
            }
        }
        return out
    }

    mutating func toggle(taskID: String, day: String) {
        if let i = completions.firstIndex(where: { $0.taskID == taskID && $0.day == day }) {
            completions.remove(at: i)
        } else if let t = tasks(on: day).first(where: { $0.taskID == taskID }) {
            completions.append(Completion(taskID: taskID, goalID: t.goalID, day: day, title: t.title, minutes: t.minutes))
        }
    }

    /// Progress is measured in planned minutes. Work done under earlier plans still counts;
    /// tasks that were missed before a re-plan no longer do.
    func progress(_ goal: Goal, today: String = Day.today) -> Progress {
        let mine = completions.filter { $0.goalID == goal.id }
        let keys = Set(mine.map { $0.taskID + "@" + $0.day })
        let done = mine.reduce(0) { $0 + $1.minutes }
        var open = 0, missed = 0
        var due = mine.filter { $0.day < goal.plan.start }.reduce(0) { $0 + $1.minutes }
        for day in Day.range(goal.plan.start, goal.deadline) {
            for t in occurrences(goal, on: day) {
                let isDone = keys.contains(t.id)
                if !isDone { open += t.minutes }
                if day < today {
                    due += t.minutes
                    if !isDone { missed += 1 }
                }
            }
        }
        let total = Double(done + open)
        guard total > 0 else { return Progress(done: 0, expected: 0, missed: 0) }
        return Progress(done: Double(done) / total, expected: min(1, Double(due) / total), missed: missed)
    }

    /// Days in a row with at least one finished task. Today only counts once something is done.
    func streak(today: String = Day.today) -> Int {
        let days = Set(completions.map(\.day))
        var day = days.contains(today) ? today : Day.adding(-1, to: today)
        var n = 0
        while days.contains(day) {
            n += 1
            day = Day.adding(-1, to: day)
        }
        return n
    }

    mutating func delete(goalID: String) {
        goals.removeAll { $0.id == goalID }
        completions.removeAll { $0.goalID == goalID }
    }
}
