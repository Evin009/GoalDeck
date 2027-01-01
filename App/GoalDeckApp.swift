import AppKit
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Closing the window leaves GoalDeck in the menu bar, where it goes on tracking.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct GoalDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("GoalDeck", id: "main") {
            MainView()
                .environmentObject(model)
                .frame(minWidth: 820, minHeight: 560)
                .preferredColorScheme(.dark)
        }
        MenuBarExtra("GoalDeck", systemImage: "sunrise.fill") {
            MenuItems().environmentObject(model)
        }
    }
}

struct MenuItems: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let b = model.deck.board {
            Text("\(b.wins(on: Day.today)) of 4 daily wins")
        }
        Button("Open GoalDeck") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button(model.syncing ? "Syncing..." : "Sync now") { model.sync(trackNow: true) }.disabled(model.syncing || !model.hasToken)
        Divider()
        Button("Quit and stop tracking") { NSApp.terminate(nil) }
    }
}

struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection: String? = "today"
    @State private var adding = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label("Today", systemImage: "sunrise").tag("today")
                Label("Vision board", systemImage: "square.grid.2x2").tag("board")
                Label("Settings", systemImage: "gearshape").tag("settings")
                Section("Plans by Claude") {
                    ForEach(model.deck.goals) { goal in
                        GoalRow(goal: goal, progress: model.deck.progress(goal)).tag(goal.id)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .toolbar {
                ToolbarItem {
                    Button { adding = true } label: { Label("New goal", systemImage: "plus") }
                }
            }
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                if let error = model.error {
                    Text(error).foregroundStyle(Color.red).padding()
                }
                if let goal = model.deck.goals.first(where: { $0.id == selection }) {
                    GoalView(goal: goal).id(goal.id)
                } else if selection == "board" {
                    BoardView()
                } else if selection == "settings" {
                    SettingsView()
                } else {
                    DayView(adding: $adding)
                }
            }
        }
        .sheet(isPresented: $adding) { NewGoalView() }
    }
}

struct GoalRow: View {
    var goal: Goal
    var progress: Progress

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(goal.title).lineLimit(1)
            GoalBar(progress: progress, color: Look.color(goal.color))
            Text("\(Int(progress.done * 100))% · \(progress.status)").font(.caption).foregroundStyle(Color.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// A dark rounded panel, as used across the app.
struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct CheckRow: View {
    var title: String
    var label: String
    var color: Color
    var done: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(color)
                Text(title).strikethrough(done).foregroundStyle(done ? Color.secondary : Color.primary)
                Spacer()
                Text(label).font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct DayView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var adding: Bool
    /// Days from today, so that the view moves on by itself after midnight.
    @State private var offset = 0

    private var day: String { Day.adding(offset, to: Day.today) }

    private var heading: String {
        (Day.date(day) ?? Date()).formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    var body: some View {
        let tasks = model.deck.tasks(on: day)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                if model.deck.board == nil {
                    Panel {
                        Text("Connect your Notion board").font(.headline)
                        Text("Open Settings to bring in your goals and start tracking NeetCode and GitHub.").foregroundStyle(Color.secondary)
                    }
                }
                if !tasks.isEmpty {
                    Panel {
                        Text("Tasks from your plans").font(.headline)
                        ForEach(tasks) { task in
                            CheckRow(title: task.title, label: "\(task.goalTitle) · \(task.minutes) min",
                                     color: Look.color(task.color), done: task.done) {
                                model.change { $0.toggle(taskID: task.taskID, day: task.day) }
                            }
                            .disabled(offset > 0)
                        }
                    }
                } else if model.deck.goals.isEmpty {
                    Panel {
                        Text("Want daily tasks for a goal?").font(.headline)
                        Text("Claude can break any goal into small steps with a deadline.").foregroundStyle(Color.secondary)
                        Button("New goal") { adding = true }.buttonStyle(.borderedProminent)
                    }
                }
                if offset == 0, let board = model.deck.board {
                    Panel {
                        Text("Next up from your board").font(.headline)
                        ForEach(board.focus(on: day)) { f in
                            CheckRow(title: f.step.title, label: f.goal, color: Look.area(f.area), done: f.step.done) {
                                model.change { $0.withBoard { $0.tick(f.id, day: day) } }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(heading).font(.system(size: 26, weight: .bold, design: .rounded))
                Spacer()
                Button { offset -= 1 } label: { Image(systemName: "chevron.left") }.help("Previous day")
                Button("Today") { offset = 0 }.disabled(offset == 0)
                Button { offset += 1 } label: { Image(systemName: "chevron.right") }.help("Next day")
            }
            if let board = model.deck.board {
                HStack(alignment: .top) {
                    ForEach(Metric.allCases) { m in
                        VStack(spacing: 6) {
                            Ring(value: board.value(m, on: day), target: m.target, color: Look.metric(m), size: 70)
                            Text(Look.name(m)).font(.callout)
                            if m == .calories || m == .water || m == .sleep {
                                NumberField(metric: m, day: day, value: board.value(m, on: day)).id(m.rawValue + day)
                            } else {
                                Text("automatic").font(.caption).opacity(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(22)
        .foregroundStyle(Color.white)
        .background(Dawn())
        .clipShape(RoundedRectangle(cornerRadius: 22))
    }
}

/// Type a number and press Return to log it.
struct NumberField: View {
    @EnvironmentObject private var model: AppModel
    var metric: Metric
    var day: String
    var value: Double
    @State private var text = ""

    var body: some View {
        TextField("", text: $text, prompt: Text("log"))
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.center)
            .frame(width: 64)
            .onSubmit {
                guard let n = Double(text.replacingOccurrences(of: ",", with: ".")) else { return }
                model.change { $0.withBoard { $0.set(metric, to: n, day: day) } }
                text = ""
            }
            .help("Type the total for the day and press Return")
    }
}

struct BoardView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            if let board = model.deck.board {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Vision board").font(.system(size: 26, weight: .bold, design: .rounded))
                        Spacer()
                        Text("\(board.stepsDone) of \(board.stepsTotal) steps").foregroundStyle(Color.secondary)
                    }
                    Text("Pin a step to keep it at the top of your widget.").foregroundStyle(Color.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                        ForEach(board.goals) { goal in card(goal, board) }
                    }
                }
                .padding(20)
            } else {
                Text("Connect Notion in Settings to see your board here.").padding(20)
            }
        }
    }

    private func card(_ goal: BoardGoal, _ board: Board) -> some View {
        let color = Look.area(goal.area)
        return Panel {
            Text(goal.area.uppercased()).font(.caption2).bold().foregroundStyle(color)
            Text(goal.title).font(.headline)
            ShareBar(share: goal.share, color: color)
            ForEach(goal.steps) { step in
                HStack(spacing: 6) {
                    CheckRow(title: step.title, label: "", color: color, done: step.done) {
                        model.change { $0.withBoard { $0.tick(step.id, day: Day.today) } }
                    }
                    if !step.done {
                        Button { model.change { $0.withBoard { $0.togglePin(step.id) } } } label: {
                            Image(systemName: board.pins.contains(step.id) ? "pin.fill" : "pin")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(board.pins.contains(step.id) ? color : Color.secondary)
                        .help("Keep at the top of the widget")
                    }
                }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var token = ""
    @State private var user = ""
    @State private var showSite = false
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Settings").font(.system(size: 26, weight: .bold, design: .rounded))
                Panel {
                    Label("Notion", systemImage: model.hasToken && model.syncError == nil ? "checkmark.circle.fill" : "1.circle").font(.headline)
                    Text("Create a connection with an API token in Notion, then open your “Evin 2027” page, choose ••• > Connections and add it. Paste the token here. It stays in your Mac's keychain.")
                        .foregroundStyle(Color.secondary)
                    Link("Open Notion's connections page", destination: URL(string: "https://www.notion.so/my-integrations")!)
                    HStack {
                        SecureField("Token", text: $token, prompt: Text(model.hasToken ? "Saved. Paste a new one to replace it." : "Paste the token"))
                            .labelsHidden()
                        Button("Connect") {
                            model.connect(token: token)
                            token = ""
                        }
                        .disabled(token.isEmpty)
                    }
                    if let error = model.syncError { Text(error).foregroundStyle(Color.red).textSelection(.enabled) }
                }
                Panel {
                    Label("NeetCode", systemImage: "2.circle").font(.headline)
                    Text("Sign in once. GoalDeck then counts each newly solved problem. Solving an old problem again is not counted.")
                        .foregroundStyle(Color.secondary)
                    if let solved = model.deck.board?.solved { Text("Reading your list: \(solved.count) solved so far.") }
                    Button("Open NeetCode sign-in") { showSite = true }
                }
                Panel {
                    Label("GitHub", systemImage: "3.circle").font(.headline)
                    Text("Counts your public commits each day. Private repositories are not included.").foregroundStyle(Color.secondary)
                    HStack {
                        TextField("Username", text: $user).labelsHidden().frame(width: 200)
                        Button("Save") {
                            model.githubUser = user
                            model.sync(trackNow: true)
                        }
                        .disabled(user.isEmpty)
                    }
                }
                Panel {
                    Toggle("Start GoalDeck when I log in", isOn: $atLogin)
                        .onChange(of: atLogin) { _, on in
                            do {
                                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                loginError = nil
                            } catch { loginError = error.localizedDescription }
                        }
                    Text("NeetCode and GitHub are counted at 4am, 10am, 4pm and 10pm, or when you choose Sync now. This only happens while GoalDeck is running. Closing the window keeps it in the menu bar.").foregroundStyle(Color.secondary)
                    if let loginError { Text(loginError).foregroundStyle(Color.red) }
                    HStack {
                        Button(model.syncing ? "Syncing..." : "Sync now") { model.sync(trackNow: true) }.disabled(model.syncing || !model.hasToken)
                        if let date = model.deck.board?.syncedAt {
                            Text("Last Notion sync \(date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(Color.secondary)
                        }
                    }
                    ForEach(model.syncNotes, id: \.self) { Text($0).foregroundStyle(Color.orange) }
                }
            }
            .padding(20)
        }
        .onAppear { user = model.githubUser }
        .sheet(isPresented: $showSite) {
            VStack(spacing: 0) {
                NeetCodeSite(reader: model.neetcode).frame(width: 980, height: 620)
                HStack {
                    Text("Sign in, then choose Done.")
                    Spacer()
                    Button("Done") {
                        showSite = false
                        model.sync(trackNow: true)
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .padding()
            }
        }
    }
}

struct PlanView: View {
    var plan: Plan
    private let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    private func days(_ weekdays: [Int]) -> String {
        weekdays.count == 7 ? "every day" : weekdays.map { names[$0 - 1] }.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(plan.summary)
            if !plan.realityCheck.isEmpty {
                Label(plan.realityCheck, systemImage: "exclamationmark.bubble").foregroundStyle(Color.orange)
            }
            ForEach(plan.phases) { phase in
                VStack(alignment: .leading, spacing: 4) {
                    Text(phase.title).font(.headline)
                    Text("\(phase.start) to \(phase.end)").font(.caption).foregroundStyle(Color.secondary)
                    ForEach(phase.tasks) { task in
                        Text("• \(task.title) (\(task.minutes) min, \(days(task.weekdays)))")
                    }
                }
            }
            if !plan.milestones.isEmpty {
                Text("Milestones").font(.headline)
                ForEach(plan.milestones) { m in
                    Text("• \(m.date): \(m.title) (\(m.minutes) min)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

/// Shows a proposed plan before anything is saved.
struct ProposalView: View {
    var plan: Plan
    var deadline: String
    var limit: Int

    var body: some View {
        let busiest = Planner.busiestDay(plan, deadline: deadline)
        VStack(alignment: .leading, spacing: 8) {
            if busiest > limit {
                Label("The busiest day takes \(busiest) min, over your limit of \(limit).", systemImage: "clock")
                    .foregroundStyle(Color.orange)
            }
            PlanView(plan: plan)
        }
    }
}

struct NewGoalView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var details = ""
    @State private var deadline = Day.date(Day.adding(90, to: Day.today)) ?? Date()
    @State private var minutes = 30
    @State private var plan: Plan?
    @State private var busy = false
    @State private var error: String?
    @State private var work: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New goal").font(.title2).bold()
            Form {
                TextField("Goal", text: $title, prompt: Text("Read 24 books"))
                TextField("Details", text: $details, prompt: Text("Where you are now, what matters, days off"), axis: .vertical)
                    .lineLimit(2...5)
                DatePicker("Deadline", selection: $deadline, in: Date()..., displayedComponents: .date)
                Stepper("Time per day: \(minutes) min", value: $minutes, in: 5...480, step: 5)
            }
            .disabled(busy || plan != nil)
            if busy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Claude is planning. This can take a minute or two.")
                }
            }
            if let error { Text(error).foregroundStyle(Color.red).textSelection(.enabled) }
            if let plan {
                ScrollView { ProposalView(plan: plan, deadline: Day.string(deadline), limit: minutes) }
            }
            Spacer(minLength: 0)
            HStack {
                Button("Cancel") {
                    work?.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                if plan != nil {
                    Button("Change details") { plan = nil }
                    Button("Use this plan") { save() }.buttonStyle(.borderedProminent)
                } else {
                    Button("Plan with Claude") { ask() }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .padding()
        .frame(width: 560, height: 600)
    }

    private func ask() {
        busy = true
        error = nil
        let start = Day.today, end = Day.string(deadline)
        let prompt = Planner.newGoalPrompt(title: title, details: details, deadline: end, minutes: minutes, today: start)
        work = Task {
            do {
                let result = try await AppModel.ask(prompt, start: start, deadline: end)
                if !Task.isCancelled { plan = result }
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    private func save() {
        guard let plan else { return }
        let goal = Goal(title: title, details: details, deadline: Day.string(deadline),
                        minutesPerDay: minutes, color: model.deck.goals.count, plan: plan)
        if model.change({ $0.goals.append(goal) }) { dismiss() } else { error = model.error }
    }
}

struct GoalView: View {
    @EnvironmentObject private var model: AppModel
    var goal: Goal
    @State private var request = ""
    @State private var proposal: Plan?
    @State private var busy = false
    @State private var error: String?
    @State private var confirmDelete = false

    var body: some View {
        let progress = model.deck.progress(goal)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(goal.title).font(.title2).bold()
                    Spacer()
                    Button("Delete", role: .destructive) { confirmDelete = true }.disabled(busy)
                }
                GoalBar(progress: progress, color: Look.color(goal.color))
                Text("\(Int(progress.done * 100))% done · \(progress.status) · deadline \(goal.deadline)")
                    .foregroundStyle(Color.secondary)

                GroupBox("Ask Claude to change the plan") {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Request", text: $request, prompt: Text("I missed a week. Make weekends lighter."), axis: .vertical)
                            .labelsHidden()
                            .disabled(busy)
                        HStack {
                            Button("Update plan") { ask() }.disabled(busy || goal.deadline < model.changeStart(for: goal))
                            if busy {
                                ProgressView().controlSize(.small)
                                Text("Claude is planning. This can take a minute or two.")
                            }
                        }
                        if let error { Text(error).foregroundStyle(Color.red).textSelection(.enabled) }
                    }
                    .padding(6)
                }

                if let proposal {
                    GroupBox("New plan, not used yet") {
                        VStack(alignment: .leading, spacing: 8) {
                            ProposalView(plan: proposal, deadline: goal.deadline, limit: goal.minutesPerDay)
                            HStack {
                                Button("Use this plan") { use(proposal) }.buttonStyle(.borderedProminent)
                                Button("Keep the current plan") { self.proposal = nil }
                            }
                        }
                        .padding(6)
                    }
                }
                PlanView(plan: goal.plan)
            }
            .padding()
        }
        .confirmationDialog("Delete “\(goal.title)” and its history?", isPresented: $confirmDelete) {
            Button("Delete goal", role: .destructive) { model.change { $0.delete(goalID: goal.id) } }
        }
    }

    private func ask() {
        busy = true
        error = nil
        proposal = nil
        let start = model.changeStart(for: goal), deadline = goal.deadline
        Task {
            do {
                let prompt = try Planner.changePrompt(goal: goal, deck: model.deck, request: request, start: start)
                proposal = try await AppModel.ask(prompt, start: start, deadline: deadline)
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    private func use(_ plan: Plan) {
        // Tasks may have been ticked while the proposal was open.
        var plan = plan
        plan.start = max(plan.start, model.changeStart(for: goal))
        let saved = model.change { deck in
            if let i = deck.goals.firstIndex(where: { $0.id == goal.id }) { deck.goals[i].plan = plan }
        }
        if saved {
            proposal = nil
            request = ""
        } else { error = model.error }
    }
}
