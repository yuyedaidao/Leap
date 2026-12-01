import Foundation
import Testing

@testable import LeapCore

struct SilentLoginLaunchTests {
    private func makeDefaults() -> UserDefaults {
        let name = "LeapSilentLoginLaunch-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("未写过时默认静默，写入后按新值读到并持久化")
    func persistence() {
        let defaults = makeDefaults()
        let store = SilentLoginLaunch(defaults: defaults)
        #expect(store.isEnabled)

        store.setEnabled(false)
        #expect(!store.isEnabled)
        #expect(!SilentLoginLaunch(defaults: defaults).isEnabled)

        store.setEnabled(true)
        #expect(SilentLoginLaunch(defaults: defaults).isEnabled)
    }
}
