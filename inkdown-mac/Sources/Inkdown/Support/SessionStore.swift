import Foundation

/// Persists the open tabs and active note per vault.
///
/// Storage is keyed by the vault's stable identity rather than its absolute
/// path, so moving or renaming the notes folder keeps its session. Legacy
/// path-keyed entries are migrated on first read, and entries untouched for
/// three months are pruned so old paths do not accumulate in UserDefaults.
struct SessionStore: Sendable {
    struct State: Equatable, Sendable {
        var tabs: [UUID]
        var active: UUID?
    }

    static let version = 2
    static let staleAfter: TimeInterval = 90 * 24 * 60 * 60

    let folderURL: URL
    let vaultIdentifier: String

    init(folderURL: URL, vaultIdentifier: String) {
        self.folderURL = folderURL
        self.vaultIdentifier = vaultIdentifier
    }

    var storageKey: String {
        "inkdown.session.v\(Self.version).\(vaultIdentifier)"
    }

    private var legacyKeys: [String] {
        let path = folderURL.standardizedFileURL.path
        return [
            "inkdown.session.v\(Self.version)." + path,
            "inkdown.session." + path,
        ]
    }

    func load() -> State {
        let defaults = UserDefaults.standard
        var values = defaults.dictionary(forKey: storageKey)
        if values == nil {
            for legacyKey in legacyKeys {
                guard let legacy = defaults.dictionary(forKey: legacyKey) else { continue }
                values = legacy
                defaults.set(legacy, forKey: storageKey)
                defaults.removeObject(forKey: legacyKey)
                break
            }
        }
        guard let values else { return State(tabs: [], active: nil) }
        let tabs = (values["tabs"] as? [String])?.compactMap(UUID.init(uuidString:)) ?? []
        let active = (values["active"] as? String).flatMap(UUID.init(uuidString:))
        return State(tabs: tabs, active: active)
    }

    func save(_ state: State) {
        var values: [String: Any] = [
            "version": Self.version,
            "savedAt": Date(),
            "tabs": state.tabs.map(\.uuidString),
        ]
        if let active = state.active {
            values["active"] = active.uuidString
        }
        let defaults = UserDefaults.standard
        defaults.set(values, forKey: storageKey)
        pruneStaleSessions()
    }

    /// Drops session entries that have not been touched for `staleAfter`.
    /// The current vault is always kept.
    func pruneStaleSessions(now: Date = Date()) {
        let defaults = UserDefaults.standard
        let prefix = "inkdown.session.v\(Self.version)."
        let cutoff = now.addingTimeInterval(-Self.staleAfter)
        for candidate in defaults.dictionaryRepresentation().keys
            where candidate.hasPrefix(prefix) && candidate != storageKey {
            guard let values = defaults.dictionary(forKey: candidate),
                  let savedAt = values["savedAt"] as? Date,
                  savedAt < cutoff else { continue }
            defaults.removeObject(forKey: candidate)
        }
    }
}
