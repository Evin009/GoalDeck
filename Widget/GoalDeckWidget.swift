import AppIntents
import SwiftUI
import WidgetKit

struct ToggleTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Tick a task"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Task") var taskID: String
    @Parameter(title: "Day") var day: String

    init() {}
    init(taskID: String, day: String) {
        self.taskID = taskID
        self.day = day
    }

    func perform() async throws -> some IntentResult {
        let id = taskID, d = day
        try Store.shared.update { $0.toggle(taskID: id, day: d) }
        return .result()
    }
}

struct TickStepIntent: AppIntent {
    static var title: LocalizedStringResource = "Tick a goal step"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Step") var stepID: String
    @Parameter(title: "Day") var day: String

    init() {}
    init(stepID: String, day: String) {
        self.stepID = stepID
        self.day = day
    }

    func perform() async throws -> some IntentResult {
        let id = stepID, d = day
        try Store.shared.update { $0.withBoard { $0.tick(id, day: d) } }
        return .result()
    }
}

struct AddWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Add a glass of water"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Day") var day: String

    init() {}
    init(day: String) { self.day = day }

    func perform() async throws -> some IntentResult {
        let d = day
        try Store.shared.update { $0.withBoard { $0.set(.water, to: $0.value(.water, on: d) + 1, day: d) } }
        return .result()
    }
}

struct DeckEntry: TimelineEntry {
    var date: Date
    var deck: Deck
    var failed: Bool = false
    var day: String { Day.string(date) }
}

struct DeckProvider: TimelineProvider {
    static var sample: Deck {
        let day = Day.today
        let plan = Plan(summary: "", realityCheck: "", start: day, phases: [
            Phase(title: "Start", start: day, end: Day.adding(30, to: day), tasks: [
                PlanTask(id: "1", title: "Read 15 pages", minutes: 20, weekdays: Array(1...7)),
                PlanTask(id: "2", title: "Run 20 minutes", minutes: 20, weekdays: Array(1...7)),
            ])
        ], milestones: [])
        var deck = Deck(goals: [Goal(title: "My goal", details: "", deadline: Day.adding(30, to: day),
                                     minutesPerDay: 40, color: 0, plan: plan)])
        deck.toggle(taskID: "1", day: day)
        var board = Board()
        board.goals = [BoardGoal(id: "g", title: "My goal", area: "Career", order: 0, steps: [
            BoardStep(id: "s1", title: "Pick one problem worth solving", order: 0, done: false)
        ])]
        board.logs[day] = [Metric.leetcode.rawValue: 1, Metric.commits.rawValue: 3, Metric.calories.rawValue: 1850, Metric.water.rawValue: 5]
        deck.board = board
        return deck
    }

    private func current(_ date: Date) -> DeckEntry {
        do { return DeckEntry(date: date, deck: try Store.shared.load()) } catch {
            return DeckEntry(date: date, deck: Deck(), failed: true)
        }
    }

    func placeholder(in context: Context) -> DeckEntry { DeckEntry(date: Date(), deck: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (DeckEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current(Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeckEntry>) -> Void) {
        let now = Date()
        // A second entry at midnight brings up the next day's tasks.
        let midnight = Day.calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0),
                                             matchingPolicy: .nextTime) ?? now.addingTimeInterval(86400)
        completion(Timeline(entries: [current(now), current(midnight)], policy: .after(midnight.addingTimeInterval(60))))
    }
}

/// One line in the widget: a task from a Claude plan, or a step from the Notion board.
struct WidgetItem: Identifiable {
    var id: String
    var title: String
    var label: String
    var color: Color
    var done: Bool
    var task: DayTask?
}

struct ItemRow: View {
    var item: WidgetItem
    var day: String
    var showLabel: Bool

    private var line: some View {
        HStack(spacing: 8) {
            Image(systemName: item.done ? "checkmark.circle.fill" : "circle").foregroundStyle(item.color)
            Text(item.title)
                .strikethrough(item.done)
                .foregroundStyle(Color.white.opacity(item.done ? 0.55 : 1))
                .lineLimit(1)
            Spacer(minLength: 4)
            if showLabel {
                Text(item.label).font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.65)).lineLimit(1)
            }
        }
        .font(.system(size: 12.5))
        .contentShape(Rectangle())
    }

    var body: some View {
        if let task = item.task {
            Button(intent: ToggleTaskIntent(taskID: task.taskID, day: task.day)) { line }.buttonStyle(.plain)
        } else {
            Button(intent: TickStepIntent(stepID: item.id, day: day)) { line }.buttonStyle(.plain)
        }
    }
}

struct DeckWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: DeckEntry

    private var board: Board? { entry.deck.board }

    /// Open items first, so that what is left to do is always in view.
    private var items: [WidgetItem] {
        var all = entry.deck.tasks(on: entry.day).map { t in
            WidgetItem(id: t.id, title: t.title, label: "\(t.minutes) min", color: Look.color(t.color), done: t.done, task: t)
        }
        for f in board?.focus(on: entry.day) ?? [] {
            all.append(WidgetItem(id: f.id, title: f.step.title, label: f.area, color: Look.area(f.area), done: f.step.done, task: nil))
        }
        return all
    }

    /// Keeps the last line for something already finished today, if there is anything.
    private func visible(_ limit: Int) -> [WidgetItem] {
        let open = items.filter { !$0.done }, done = items.filter { $0.done }
        let doneShown = done.isEmpty ? 0 : max(1, min(done.count, limit - open.count))
        return Array(open.prefix(limit - doneShown)) + Array(done.suffix(doneShown))
    }

    private var wins: Int { board?.wins(on: entry.day) ?? 0 }

    var body: some View {
        content
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) { Dawn() }
    }

    @ViewBuilder private var content: some View {
        if entry.failed {
            Text("Your goals could not be read. Open GoalDeck to see why.").font(.callout)
        } else if entry.deck.goals.isEmpty && board == nil {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "sunrise.fill").font(.title)
                Text("Open GoalDeck to connect your board or add a goal.").font(.callout)
            }
        } else {
            switch family {
            case .systemSmall: small
            case .systemLarge: large
            default: medium
            }
        }
    }

    private func header(_ title: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: family == .systemLarge ? 18 : 15, weight: .bold, design: .rounded))
            Spacer()
            if board != nil {
                Text(Look.stars(wins)).font(.system(size: 12)).accessibilityLabel(Text("\(wins) of 4 daily wins"))
            }
        }
    }

    @ViewBuilder private func ring(_ m: Metric, _ b: Board, size: CGFloat) -> some View {
        let value = b.value(m, on: entry.day)
        if m == .water {
            Button(intent: AddWaterIntent(day: entry.day)) {
                Ring(value: value, target: m.target, color: Look.metric(m), size: size)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Water, \(Int(value)) glasses. Add one."))
        } else {
            Ring(value: value, target: m.target, color: Look.metric(m), size: size)
                .accessibilityLabel(Text("\(Look.name(m)), \(Int(value)) of \(Int(m.target))"))
        }
    }

    private var small: some View {
        let done = items.filter { $0.done }.count
        let value = board == nil ? Double(done) : Double(wins)
        let target = board == nil ? Double(max(1, items.count)) : Double(Metric.wins.count)
        return VStack(spacing: 6) {
            HStack {
                Text("Today").font(.system(size: 14, weight: .bold, design: .rounded))
                Spacer()
            }
            Spacer(minLength: 0)
            Ring(value: value, target: target, color: Look.peach, size: 76)
            Text(board == nil ? "of \(items.count) tasks" : "of 4 daily wins").font(.system(size: 11))
            Spacer(minLength: 0)
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            header("Next up")
            HStack(alignment: .top, spacing: 14) {
                if let b = board {
                    VStack(spacing: 7) {
                        HStack(spacing: 7) { ring(.leetcode, b, size: 42); ring(.commits, b, size: 42) }
                        HStack(spacing: 7) { ring(.calories, b, size: 42); ring(.water, b, size: 42) }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(visible(4)) { ItemRow(item: $0, day: entry.day, showLabel: false) }
                    if items.isEmpty { Text("Nothing left to do.").font(.callout) }
                }
            }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            header(entry.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            if let b = board {
                HStack {
                    ForEach(Metric.wins) { m in
                        VStack(spacing: 4) {
                            ring(m, b, size: 50)
                            Text(Look.name(m)).font(.system(size: 10.5))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                ForEach(visible(board == nil ? 8 : 6)) { ItemRow(item: $0, day: entry.day, showLabel: true) }
                if items.isEmpty { Text("Nothing left to do.").font(.callout) }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
            Spacer(minLength: 0)
            if let b = board {
                VStack(spacing: 5) {
                    HStack {
                        Text("Vision board")
                        Spacer()
                        Text("\(b.stepsDone) of \(b.stepsTotal) steps")
                    }
                    .font(.system(size: 11))
                    ShareBar(share: Double(b.stepsDone) / Double(max(1, b.stepsTotal)), color: Look.peach)
                }
            }
        }
    }
}

@main
struct GoalDeckWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GoalDeckWidget", provider: DeckProvider()) { entry in
            DeckWidgetView(entry: entry)
        }
        .configurationDisplayName("GoalDeck")
        .description("Today's tasks and your progress towards each goal.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
