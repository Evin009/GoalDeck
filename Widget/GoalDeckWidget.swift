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
        // The app asks for a redraw when something changes. macOS can skip one, so look again within half an hour.
        let next = min(now.addingTimeInterval(1800), midnight.addingTimeInterval(60))
        completion(Timeline(entries: [current(now), current(midnight)], policy: .after(next)))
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
                if first && item.source != .claude {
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
                Image(systemName: "sunrise.fill").font(.title2).foregroundStyle(Matte.accent[0])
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

    /// Small: the one thing to do now, over the four rings.
    private var small: some View {
        let next = queue.first
        let top = VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let next, next.source != .claude { Image(systemName: Matte.icon(next.source)).foregroundStyle(Matte.color(next.source)) }
                label(next == nil ? "Today" : "Do this first")
            }
            .font(.system(size: 9.5, weight: .bold))
            Text(next?.title ?? "All clear for today")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .lineLimit(3).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        return VStack(spacing: 6) {
            if let next, let task = next.task {
                Button(intent: ToggleTaskIntent(taskID: task.taskID, day: task.day)) { top }.buttonStyle(.plain)
            } else if let next {
                Button(intent: TickStepIntent(stepID: next.id, day: entry.day)) { top }.buttonStyle(.plain)
            } else {
                top
            }
            if let b = board { rings(b, size: 31, targets: false) }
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

    /// One ring per daily win, with its icon inside and its number below. Water adds a glass.
    private func rings(_ b: Board, size: CGFloat, targets: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Metric.wins) { m in
                let value = b.value(m, on: entry.day)
                let stack = VStack(spacing: 2) {
                    Ring(value: value, target: m.target, colors: Matte.metric(m), size: size, icon: Look.icon(m))
                    HStack(spacing: 2) {
                        Text(Look.short(value)).fontWeight(.bold)
                        if targets { Text("/\(Look.short(m.target))").opacity(0.4) }
                        if targets && m == .water { Image(systemName: "plus.circle.fill").opacity(0.6) }
                    }
                    .font(.system(size: 10, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                if m == .water {
                    Button(intent: AddWaterIntent(day: entry.day)) { stack }.buttonStyle(.plain)
                        .accessibilityLabel(Text("Water, \(Int(value)) of \(Int(m.target)) glasses. Add one."))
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
            if let b = board { rings(b, size: 34, targets: true) }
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
            if let b = board { rings(b, size: 56, targets: true) }
        }
    }
}

/// The daily wins as rings inside one another, each marked with its icon where it starts.
struct NestedRings: View {
    var board: Board?
    var day: String
    var size: CGFloat

    var body: some View {
        let width = size * 0.105, gap = size * 0.014
        ZStack {
            ForEach(Array(Metric.wins.enumerated()), id: \.element) { i, m in
                let colors = Matte.metric(m)
                let share = CGFloat(min(1, max(0, (board?.value(m, on: day) ?? 0) / m.target)))
                let radius = size / 2 - width / 2 - CGFloat(i) * (width + gap)
                ZStack {
                    Circle().stroke(colors[0].opacity(0.17), lineWidth: width)
                    if share > 0 {
                        Circle().trim(from: 0, to: share)
                            .stroke(Matte.fill(colors), style: StrokeStyle(lineWidth: width, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .widgetAccentable()
                    }
                }
                .frame(width: radius * 2, height: radius * 2)
                Image(systemName: Look.icon(m))
                    .font(.system(size: width * (m == .leetcode ? 0.5 : 0.65), weight: .heavy))
                    .foregroundStyle(share > 0 ? Matte.rgb(0x0C0B0F) : colors[0])
                    .offset(y: -radius)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(Text(Metric.wins.map {
            "\(Look.name($0)) \(Int(board?.value($0, on: day) ?? 0)) of \(Int($0.target))"
        }.joined(separator: ", ")))
    }
}

/// The rings widget's content for one size, apart from its background.
struct RingsFace: View {
    var entry: DeckEntry
    var family: WidgetFamily

    private var board: Board? { entry.deck.board }

    var body: some View {
        content
            .foregroundStyle(Matte.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        if entry.failed {
            Text("Your goals could not be read. Open GoalDeck to see why.").font(.callout)
        } else if board == nil {
            VStack(spacing: 8) {
                NestedRings(board: nil, day: entry.day, size: 88)
                Text("Connect Notion in GoalDeck").font(.system(size: 10.5)).opacity(0.6)
            }
        } else {
            switch family {
            case .systemSmall:
                NestedRings(board: board, day: entry.day, size: 132)
            case .systemLarge:
                VStack(spacing: 22) {
                    NestedRings(board: board, day: entry.day, size: 214)
                    HStack(spacing: 0) {
                        ForEach(Metric.wins) { m in
                            legend(m) {
                                VStack(spacing: 3) {
                                    icon(m)
                                    number(m)
                                    Text(m == .water ? "Water +" : Look.name(m)).font(.system(size: 9.5)).opacity(0.5)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            default:
                HStack(spacing: 20) {
                    NestedRings(board: board, day: entry.day, size: 132)
                    VStack(spacing: 11) {
                        ForEach(Metric.wins) { m in
                            legend(m) {
                                HStack(spacing: 8) {
                                    icon(m).frame(width: 16)
                                    Text(Look.name(m)).font(.system(size: 12)).opacity(0.65)
                                    if m == .water { Image(systemName: "plus.circle.fill").font(.system(size: 10)).opacity(0.6) }
                                    Spacer(minLength: 4)
                                    number(m)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func icon(_ m: Metric) -> some View {
        Image(systemName: Look.icon(m)).font(.system(size: 11, weight: .bold))
            .foregroundStyle(Matte.metric(m)[0])
    }

    private func number(_ m: Metric) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(Look.short(board?.value(m, on: entry.day) ?? 0)).font(.system(size: 14, weight: .bold, design: .rounded))
            Text("/\(Look.short(m.target))").font(.system(size: 9.5, design: .rounded)).opacity(0.4)
        }
    }

    /// The water entry is a button that adds a glass.
    @ViewBuilder private func legend(_ m: Metric, @ViewBuilder label: () -> some View) -> some View {
        if m == .water {
            Button(intent: AddWaterIntent(day: entry.day)) { label().contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Adds a glass"))
        } else {
            label()
        }
    }
}

struct RingsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: DeckEntry

    var body: some View {
        RingsFace(entry: entry, family: family)
            .containerBackground(for: .widget) { Night() }
    }
}

struct RingsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GoalDeckRings", provider: DeckProvider()) { entry in
            RingsWidgetView(entry: entry)
        }
        .configurationDisplayName("GoalDeck Rings")
        .description("Your four daily wins as rings.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct GoalDeckWidgets: WidgetBundle {
    var body: some Widget {
        GoalDeckWidget()
        RingsWidget()
    }
}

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
