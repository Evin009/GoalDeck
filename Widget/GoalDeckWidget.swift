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

/// One line in the widget: a task from a Claude plan, or a step from the Notion board.
struct WidgetItem: Identifiable {
    var id: String
    var title: String
    var label: String
    var color: Color
    var done: Bool
    var task: DayTask?
}

/// Dusty, low-shine shades for the widget. Each metric runs between two of them.
enum Matte {
    static func rgb(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let plum = rgb(0x5B4378), clay = rgb(0x8A4A55)
    static let accent = [rgb(0xA58BC4), rgb(0xA8607F)]
    static let gold = [rgb(0xD9B27C), rgb(0xB07A52)]

    static func metric(_ m: Metric) -> [Color] {
        switch m {
        case .leetcode: return gold
        case .commits: return [rgb(0x93C1A8), rgb(0x4F8A80)]
        case .calories: return [rgb(0xD69290), rgb(0xA45670)]
        case .water: return [rgb(0x8FB0D4), rgb(0x5A6FA6)]
        case .sleep: return accent
        }
    }

    static func tone(_ index: Int) -> Color {
        let all = [Metric.water, .calories, .commits, .sleep, .calories, .leetcode]
        return metric(all[abs(index) % all.count])[0]
    }
    static func area(_ name: String) -> Color {
        switch name {
        case "Career": return metric(.water)[0]
        case "Wellbeing": return metric(.calories)[0]
        case "Money": return gold[0]
        case "Mind": return metric(.commits)[0]
        default: return accent[0]
        }
    }

    static func fill(_ colors: [Color]) -> LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Charcoal with a faint plum and clay tint, and a fine grain that takes the shine off.
struct Night: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Matte.rgb(0x18151F), Matte.rgb(0x0C0B0F)], startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { geo in
                let reach = max(geo.size.width, geo.size.height)
                RadialGradient(colors: [Matte.plum.opacity(0.34), Color.clear], center: .topLeading,
                               startRadius: 0, endRadius: reach * 0.85)
                RadialGradient(colors: [Matte.clay.opacity(0.22), Color.clear], center: .bottomTrailing,
                               startRadius: 0, endRadius: reach * 0.75)
            }
            Canvas { context, size in
                // Fixed seed, so that the grain does not move between redraws.
                var seed: UInt64 = 7
                func next(_ limit: CGFloat) -> CGFloat {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat(seed >> 33) / CGFloat(1 << 31) * limit
                }
                var light = Path(), dark = Path()
                for i in 0..<Int(size.width * size.height / 14) {
                    let dot = CGRect(x: next(size.width), y: next(size.height), width: 0.7, height: 0.7)
                    if i % 2 == 0 { light.addRect(dot) } else { dark.addRect(dot) }
                }
                context.fill(light, with: .color(.white.opacity(0.055)))
                context.fill(dark, with: .color(.black.opacity(0.22)))
            }
            ContainerRelativeShape().strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
        }
    }
}

/// One ring inside another for each daily win, as in Apple's Fitness rings.
struct Rings: View {
    var values: [(value: Double, target: Double, colors: [Color])]
    var size: CGFloat

    var body: some View {
        let width = size * 0.088, gap = size * 0.018
        ZStack {
            ForEach(values.indices, id: \.self) { i in
                let r = values[i]
                let share = r.target > 0 ? CGFloat(min(1, max(0, r.value / r.target))) : 0
                ZStack {
                    Circle().stroke(r.colors[0].opacity(0.16), lineWidth: width)
                    if share > 0 {
                        Circle().trim(from: 0, to: share)
                            .stroke(Matte.fill(r.colors), style: StrokeStyle(lineWidth: width, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .widgetAccentable()
                    }
                }
                .padding(width / 2 + CGFloat(i) * (width + gap))
            }
        }
        .frame(width: size, height: size)
    }
}

struct ItemRow: View {
    var item: WidgetItem
    var day: String
    var showLabel: Bool

    private var line: some View {
        HStack(spacing: 8) {
            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(item.color)
            Text(item.title)
                .font(.system(size: 12.5, weight: .medium))
                .strikethrough(item.done)
                .foregroundStyle(Color.white.opacity(item.done ? 0.4 : 0.95))
                .lineLimit(1)
            Spacer(minLength: 4)
            if showLabel {
                Text(item.label).font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(item.color.opacity(item.done ? 0.5 : 1))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(item.color.opacity(0.13), in: Capsule())
                    .lineLimit(1)
            }
        }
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

    /// Open items first, so that what is left to do is always in view.
    private var items: [WidgetItem] {
        var all = entry.deck.tasks(on: entry.day).map { t in
            WidgetItem(id: t.id, title: t.title, label: "\(t.minutes) min", color: Matte.tone(t.color), done: t.done, task: t)
        }
        for f in board?.focus(on: entry.day) ?? [] {
            all.append(WidgetItem(id: f.id, title: f.step.title, label: f.area, color: Matte.area(f.area), done: f.step.done, task: nil))
        }
        return all
    }

    /// Keeps the last line for something already finished today, if there is anything.
    private func visible(_ limit: Int) -> [WidgetItem] {
        let open = items.filter { !$0.done }, done = items.filter { $0.done }
        let doneShown = done.isEmpty ? 0 : max(limit > 2 ? 1 : 0, min(done.count, limit - open.count))
        return Array(open.prefix(limit - doneShown)) + Array(done.suffix(doneShown))
    }

    private var wins: Int { board?.wins(on: entry.day) ?? 0 }

    var body: some View {
        content
            .foregroundStyle(Matte.rgb(0xECE8F0))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var content: some View {
        if entry.failed {
            Text("Your goals could not be read. Open GoalDeck to see why.").font(.callout)
        } else if entry.deck.goals.isEmpty && board == nil {
            VStack(spacing: 10) {
                Rings(values: Metric.wins.map { (0, $0.target, Matte.metric($0)) }, size: 72)
                Text("Open GoalDeck to connect your board or add a goal.")
                    .font(.system(size: 11.5, weight: .medium)).multilineTextAlignment(.center)
                    .foregroundStyle(Color.white.opacity(0.7))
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

    /// The four daily wins with a board, otherwise the share of today's tasks that are done.
    private func rings(_ size: CGFloat) -> some View {
        var values: [(value: Double, target: Double, colors: [Color])] = [
            (Double(items.filter(\.done).count), Double(max(1, items.count)), Matte.accent)
        ]
        if let b = board { values = Metric.wins.map { (b.value($0, on: entry.day), $0.target, Matte.metric($0)) } }
        let summary = board == nil ? "\(items.filter(\.done).count) of \(items.count) tasks" : "\(wins) of 4 daily wins"
        return Rings(values: values, size: size)
            .accessibilityElement()
            .accessibilityLabel(Text(summary))
    }

    private var score: some View {
        let done = board == nil ? items.filter(\.done).count : wins
        let total = board == nil ? items.count : Metric.wins.count
        let complete = total > 0 && done == total
        return HStack(spacing: 3) {
            if complete { Image(systemName: "sparkles") }
            Text("\(done)/\(total)")
        }
        .font(.system(size: 11, weight: .heavy, design: .rounded))
        .foregroundStyle(Color.white)
        .padding(.horizontal, 9).padding(.vertical, 3)
        .background(Matte.fill(complete ? Matte.gold : Matte.accent), in: Capsule())
    }

    private func number(_ value: Double, target: Double, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(Look.short(value)).font(.system(size: size, weight: .bold, design: .rounded))
            Text(" / \(Look.short(target))").font(.system(size: size * 0.7, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.45))
        }
        .lineLimit(1)
    }

    /// Water can be added from the widget, so its entry is a button.
    @ViewBuilder private func tappable(_ m: Metric, _ b: Board, @ViewBuilder label: () -> some View) -> some View {
        let value = Int(b.value(m, on: entry.day))
        if m == .water {
            Button(intent: AddWaterIntent(day: entry.day)) { label().contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Water, \(value) glasses. Add one."))
        } else {
            label()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(Look.name(m)), \(value) of \(Int(m.target))"))
        }
    }

    private var plus: some View {
        Image(systemName: "plus.circle.fill").font(.system(size: 10)).foregroundStyle(Matte.fill(Matte.metric(.water)))
    }

    private func tile(_ m: Metric, _ b: Board) -> some View {
        tappable(m, b) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(Look.name(m).uppercased()).font(.system(size: 8.5, weight: .bold)).kerning(0.4)
                        .foregroundStyle(Matte.fill(Matte.metric(m)))
                    if m == .water { plus }
                }
                number(b.value(m, on: entry.day), target: m.target, size: 15)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var small: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Today").font(.system(size: 14, weight: .bold, design: .rounded))
                Spacer()
                score
            }
            rings(104).frame(maxHeight: .infinity)
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let b = board {
                HStack(spacing: 14) {
                    rings(74)
                    VStack(spacing: 7) {
                        HStack(spacing: 6) { tile(.leetcode, b); tile(.commits, b) }
                        HStack(spacing: 6) { tile(.calories, b); tile(.water, b) }
                    }
                }
            } else {
                HStack { Text("Today").font(.system(size: 15, weight: .bold, design: .rounded)); Spacer(); score }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(visible(board == nil ? 4 : 2)) { ItemRow(item: $0, day: entry.day, showLabel: board == nil) }
                if items.isEmpty { Text("Nothing left to do.").font(.callout) }
            }
        }
    }

    private func legend(_ b: Board) -> some View {
        VStack(spacing: 7) {
            ForEach(Metric.wins) { m in
                tappable(m, b) {
                    HStack(spacing: 6) {
                        Circle().fill(Matte.fill(Matte.metric(m))).frame(width: 7, height: 7)
                        Text(Look.name(m)).font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.75))
                        if m == .water { plus }
                        Spacer(minLength: 4)
                        number(b.value(m, on: entry.day), target: m.target, size: 14)
                    }
                }
            }
        }
    }

    /// Seven bars, one a day. Each filled part is one of that day's wins.
    private func week(_ b: Board) -> some View {
        HStack(spacing: 6) {
            ForEach(b.week(ending: entry.day), id: \.day) { d in
                VStack(spacing: 4) {
                    HStack(spacing: 1.5) {
                        ForEach(0..<Metric.wins.count, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(i < d.wins ? AnyShapeStyle(Matte.fill(d.wins == Metric.wins.count ? Matte.gold : Matte.accent))
                                                 : AnyShapeStyle(Color.white.opacity(0.08)))
                        }
                    }
                    .frame(height: 14)
                    Text((Day.date(d.day) ?? entry.date).formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 9.5, weight: d.day == entry.day ? .heavy : .medium))
                        .foregroundStyle(Color.white.opacity(d.day == entry.day ? 1 : 0.4))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(d.day), \(d.wins) of 4 wins"))
            }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(entry.date.formatted(.dateTime.weekday(.wide))).font(.system(size: 19, weight: .bold, design: .rounded))
                Text(entry.date.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(Color.white.opacity(0.5))
                Spacer()
                score
            }
            if let b = board {
                HStack(spacing: 18) { rings(98); legend(b) }
                week(b)
                LinearGradient(colors: [Matte.plum.opacity(0), Matte.accent[0].opacity(0.45), Matte.plum.opacity(0)],
                               startPoint: .leading, endPoint: .trailing).frame(height: 1)
            }
            VStack(alignment: .leading, spacing: 7) {
                ForEach(visible(board == nil ? 10 : 5)) { ItemRow(item: $0, day: entry.day, showLabel: true) }
                if items.isEmpty { Text("Nothing left to do.").font(.callout) }
            }
            Spacer(minLength: 0)
            if let b = board {
                HStack(spacing: 8) {
                    Text("Vision board")
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule().fill(Matte.fill(Matte.accent))
                                .frame(width: geo.size.width * CGFloat(b.stepsDone) / CGFloat(max(1, b.stepsTotal)))
                        }
                    }
                    .frame(height: 6)
                    Text("\(b.stepsDone)/\(b.stepsTotal)")
                }
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.white.opacity(0.55))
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
