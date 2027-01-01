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
        // A week of history, so that the gallery preview shows what fills in over time.
        for (ago, wins) in [3, 4, 2, 4, 1, 3].enumerated() {
            var log: [String: Double] = [:]
            for m in Metric.wins.prefix(wins) { log[m.rawValue] = m.target }
            board.logs[Day.adding(ago - 6, to: day)] = log
        }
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

struct WidgetPriorityRow: View {
    var item: Priority
    var day: String
    /// The first in line is drawn larger, on its own card.
    var first: Bool

    private var line: some View {
        HStack(spacing: 9) {
            Image(systemName: "circle").font(.system(size: first ? 17 : 13, weight: .medium))
                .foregroundStyle(Matte.color(item.source))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: first ? 14 : 12, weight: first ? .semibold : .regular))
                    .foregroundStyle(Matte.text.opacity(first ? 1 : 0.7))
                    .lineLimit(1)
                if first {
                    HStack(spacing: 4) {
                        Image(systemName: Matte.icon(item.source))
                        Text(Matte.name(item.source).uppercased()).kerning(0.5)
                    }
                    .font(.system(size: 8.5, weight: .bold)).foregroundStyle(Matte.color(item.source))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, first ? 7 : 0)
        .background(Color.white.opacity(first ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 11))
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

    var body: some View {
        DeckFace(entry: entry, family: family)
            .containerBackground(for: .widget) { Night() }
    }
}

/// The widget's content for one size, apart from its background.
struct DeckFace: View {
    var entry: DeckEntry
    var family: WidgetFamily

    private var board: Board? { entry.deck.board }
    private var queue: [Priority] { entry.deck.priorities(on: entry.day) }
    private var wins: Int { board?.wins(on: entry.day) ?? 0 }

    var body: some View {
        content
            .foregroundStyle(Matte.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var content: some View {
        if entry.failed {
            Text("Your goals could not be read. Open GoalDeck to see why.").font(.callout)
        } else if entry.deck.goals.isEmpty && board == nil {
            VStack(spacing: 8) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(Matte.accent[0])
                Text("Open GoalDeck to connect your board or add a goal.")
                    .font(.system(size: 11.5)).multilineTextAlignment(.center).opacity(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch family {
            case .systemSmall: small
            case .systemLarge: large
            default: medium
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 9.5, weight: .bold)).kerning(0.8).opacity(0.45)
    }

    private var clear: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(Matte.gold[0])
            Text("All clear for today").font(.system(size: 13, weight: .semibold))
        }
        .padding(.horizontal, 10)
    }

    /// Small: only the one thing to do now.
    @ViewBuilder private var small: some View {
        let next = queue.first
        let body = VStack(alignment: .leading, spacing: 6) {
            label(next == nil ? "Today" : "Do this first")
            Spacer(minLength: 0)
            Text(next?.title ?? "All clear for today")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .lineLimit(3).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                if let next {
                    Image(systemName: Matte.icon(next.source))
                    Text(Matte.name(next.source))
                }
                Spacer()
                if board != nil { Text("\(wins)/4 wins").foregroundStyle(Matte.text.opacity(0.45)) }
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(next.map { Matte.color($0.source) } ?? Matte.gold[0])
        }
        .contentShape(Rectangle())
        if let next, let task = next.task {
            Button(intent: ToggleTaskIntent(taskID: task.taskID, day: task.day)) { body }.buttonStyle(.plain)
        } else if let next {
            Button(intent: TickStepIntent(stepID: next.id, day: entry.day)) { body }.buttonStyle(.plain)
        } else {
            body
        }
    }

    private func rows(_ limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if queue.isEmpty { clear }
            ForEach(Array(queue.prefix(limit).enumerated()), id: \.element.id) { i, item in
                WidgetPriorityRow(item: item, day: entry.day, first: i == 0)
            }
        }
    }

    /// One quiet number per daily win. Water is a button that adds a glass.
    private func metrics(_ b: Board) -> some View {
        HStack(spacing: 0) {
            ForEach(Metric.wins) { m in
                let value = b.value(m, on: entry.day)
                let stack = VStack(spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(Look.short(value)).font(.system(size: 13, weight: .bold, design: .rounded))
                        Text("/\(Look.short(m.target))").font(.system(size: 9, design: .rounded)).opacity(0.4)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule().fill(Matte.fill(Matte.metric(m)))
                                .frame(width: geo.size.width * CGFloat(min(1, value / m.target)))
                                .widgetAccentable()
                        }
                    }
                    .frame(width: 44, height: 3)
                    HStack(spacing: 2) {
                        Text(Look.name(m))
                        if m == .water { Image(systemName: "plus.circle.fill") }
                    }
                    .font(.system(size: 9)).opacity(0.5)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                if m == .water {
                    Button(intent: AddWaterIntent(day: entry.day)) { stack }.buttonStyle(.plain)
                        .accessibilityLabel(Text("Water, \(Int(value)) glasses. Add one."))
                } else {
                    stack.accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("\(Look.name(m)), \(Int(value)) of \(Int(m.target))"))
                }
            }
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 0) {
            rows(2)
            Spacer(minLength: 6)
            if let b = board { metrics(b) }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.date.formatted(.dateTime.weekday(.wide))).font(.system(size: 19, weight: .bold, design: .rounded))
                Spacer()
                if board != nil { Text("\(wins) of 4 wins").font(.system(size: 11, weight: .semibold)).opacity(0.5) }
            }
            label("Priorities")
            rows(3)
            let later = queue.count - 3
            if later > 0 {
                Text("\(later) more after these").font(.system(size: 10.5)).opacity(0.4).padding(.horizontal, 10)
            }
            Spacer(minLength: 0)
            if let b = board { metrics(b) }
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
