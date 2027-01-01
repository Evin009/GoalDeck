import Foundation
import SwiftUI
import WidgetKit

@MainActor
final class AppModel: ObservableObject {
    @Published var deck = Deck()
    @Published var error: String?
    @Published var syncing = false
    @Published var syncError: String?
    /// Sources that could not be tracked in the last sync.
    @Published var syncNotes: [String] = []
    @Published var hasToken: Bool
    let neetcode = NeetCodeReader()
    private var token: String?
    private var lastTry = Date.distantPast
    private var timer: Timer?
    private let awake: NSObjectProtocol

    init() {
        // Keeps the sync on time while no window is open. The Mac can still sleep.
        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Syncing goals")
        token = Keychain.read()
        hasToken = token != nil
        reload()
        // After an update the widget may still show what the old version drew.
        WidgetCenter.shared.reloadAllTimelines()
        // Picks up tasks ticked in the widget.
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.reload()
                self?.syncIfDue()
            }
        }
    }

    func reload() {
        do {
            let latest = try Store.shared.load()
            if latest != deck { deck = latest }
        } catch {
            let message = "Your goals file could not be read: \(Store.shared.file.path)"
            if self.error != message { self.error = message }
        }
    }

    @discardableResult
    func change(_ edit: (inout Deck) -> Void) -> Bool {
        do {
            deck = try Store.shared.update(edit)
            error = nil
            WidgetCenter.shared.reloadAllTimelines()
            return true
        } catch {
            self.error = "That could not be saved: \(error.localizedDescription)"
            return false
        }
    }

    var githubUser: String {
        get { UserDefaults.standard.string(forKey: "githubUser") ?? "Evin009" }
        set { UserDefaults.standard.set(newValue, forKey: "githubUser") }
    }

    func connect(token new: String) {
        let clean = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        guard Keychain.save(clean) else {
            syncError = "The token could not be saved in your keychain."
            return
        }
        token = clean
        hasToken = true
        sync()
    }

    /// Changes made here go to Notion within seconds. Notion is read every 15 seconds, so that
    /// changes made there show up almost at once, GitHub every hour and
    /// NeetCode every 6 hours.
    private func syncIfDue() {
        // After a failure, such as Notion asking for fewer requests, wait a minute.
        let wait: TimeInterval = syncError != nil ? 60 : deck.board?.hasPending == true ? 5 : 15
        if Date().timeIntervalSince(lastTry) > wait { sync() }
    }

    func sync(trackNow: Bool = false) {
        guard let token, !syncing else { return }
        syncing = true
        lastTry = Date()
        let user = githubUser, reader = neetcode
        let track = trackNow || deck.board?.trackingDue() ?? true
        let countCommits = trackNow || deck.board?.commitsDue() ?? true
        let before = shown(deck)
        Task {
            do {
                let today = Day.today, yesterday = Day.adding(-1, to: today)
                let notes = try await BoardSync.run(
                    store: Store.shared, notion: Notion(token: token), track: track, commits: countCommits,
                    github: {
                        // Yesterday too: the last commits may have come after the last sync of the day.
                        [today: try await GitHub.commits(user: user, day: today),
                         yesterday: try await GitHub.commits(user: user, day: yesterday)]
                    },
                    neetcode: { try await reader.solved() })
                // Keep what the source that was not counted this time said last.
                syncNotes = syncNotes.filter {
                    !(countCommits && $0.hasPrefix("GitHub:")) && !(track && $0.hasPrefix("NeetCode:"))
                } + notes
                syncError = nil
            } catch { syncError = error.localizedDescription }
            syncing = false
            reload()
            // macOS limits how often a widget may redraw, so only ask when there is something new.
            if shown(deck) != before { WidgetCenter.shared.reloadAllTimelines() }
        }
    }

    /// The deck without the times of the last sync, which nothing in the widget shows.
    private func shown(_ deck: Deck) -> Deck {
        var copy = deck
        copy.board?.syncedAt = nil
        copy.board?.trackedAt = nil
        copy.board?.commitsAt = nil
        return copy
    }

    /// Once something is done today, a changed plan starts tomorrow.
    func changeStart(for goal: Goal) -> String {
        let today = Day.today
        let doneToday = deck.completions.contains { $0.goalID == goal.id && $0.day == today }
        return doneToday ? Day.adding(1, to: today) : today
    }

    static func ask(_ prompt: String, start: String, deadline: String) async throws -> Plan {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try Planner.ask(prompt, start: start, deadline: deadline) })
            }
        }
    }
}
