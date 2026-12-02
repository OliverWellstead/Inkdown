import Foundation
import Testing
@testable import Inkdown

@Suite("Session store", .serialized)
struct SessionStoreTests {
    private func makeStore() -> (SessionStore, URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("inkdown-session-\(UUID().uuidString)", isDirectory: true)
        let store = SessionStore(
            folderURL: folder,
            vaultIdentifier: "test-\(UUID().uuidString)"
        )
        return (store, folder)
    }

    @Test func missingSessionLoadsEmpty() {
        let (store, _) = makeStore()
        defer { UserDefaults.standard.removeObject(forKey: store.storageKey) }
        #expect(store.load() == SessionStore.State(tabs: [], active: nil))
    }

    @Test func tabsAndActiveNoteRoundTrip() {
        let (store, _) = makeStore()
        defer { UserDefaults.standard.removeObject(forKey: store.storageKey) }
        let tabs = [UUID(), UUID(), UUID()]
        store.save(SessionStore.State(tabs: tabs, active: tabs[1]))
        #expect(store.load() == SessionStore.State(tabs: tabs, active: tabs[1]))
    }

    @Test func legacyPathKeyIsMigratedToTheVaultIdentity() {
        let (store, folder) = makeStore()
        let legacyKey = "inkdown.session.v\(SessionStore.version)." + folder.path
        defer {
            UserDefaults.standard.removeObject(forKey: store.storageKey)
            UserDefaults.standard.removeObject(forKey: legacyKey)
            UserDefaults.standard.removeObject(forKey: "inkdown.session." + folder.path)
        }
        let tabs = [UUID(), UUID()]
        UserDefaults.standard.set(
            ["version": SessionStore.version, "tabs": tabs.map(\.uuidString), "active": tabs[0].uuidString],
            forKey: legacyKey
        )

        #expect(store.load() == SessionStore.State(tabs: tabs, active: tabs[0]))
        #expect(UserDefaults.standard.dictionary(forKey: legacyKey) == nil)
        #expect(UserDefaults.standard.dictionary(forKey: store.storageKey) != nil)
    }

    @Test func entriesOlderThanNinetyDaysArePrunedButTheCurrentVaultSurvives() {
        let (current, _) = makeStore()
        let staleKey = "inkdown.session.v\(SessionStore.version).stale-\(UUID().uuidString)"
        defer {
            UserDefaults.standard.removeObject(forKey: current.storageKey)
            UserDefaults.standard.removeObject(forKey: staleKey)
        }
        let old = Date().addingTimeInterval(-SessionStore.staleAfter - 86_400)
        UserDefaults.standard.set(
            ["version": SessionStore.version, "savedAt": old, "tabs": [UUID().uuidString]],
            forKey: staleKey
        )
        current.save(SessionStore.State(tabs: [], active: nil))

        #expect(UserDefaults.standard.dictionary(forKey: staleKey) == nil)
        #expect(UserDefaults.standard.dictionary(forKey: current.storageKey) != nil)
    }
}
