import Foundation

/// The one data file, shared by the app and the widget.
struct Store {
    var folder: URL

    static let shared = Store(folder: sharedFolder())

    private static func sharedFolder() -> URL {
        #if os(macOS)
        if let group = Bundle.main.object(forInfoDictionaryKey: "GoalDeckGroup") as? String,
           let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return url
        }
        #endif
        return FileManager.default.temporaryDirectory.appendingPathComponent("GoalDeck")
    }

    var file: URL { folder.appendingPathComponent("goals.json") }

    /// Throws if the file exists but cannot be read, so that it is never overwritten by an empty one.
    func load() throws -> Deck {
        guard FileManager.default.fileExists(atPath: file.path) else { return Deck() }
        return try JSONDecoder().decode(Deck.self, from: Data(contentsOf: file))
    }

    /// Read, change and write under a lock: the widget and the app may both write.
    @discardableResult
    func update(_ change: (inout Deck) -> Void) throws -> Deck {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lock = open(folder.appendingPathComponent("goals.lock").path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        var deck = try load()
        change(&deck)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(deck).write(to: file, options: .atomic)
        return deck
    }
}
