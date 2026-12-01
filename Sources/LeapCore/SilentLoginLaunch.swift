import Foundation

/// 记录登录项启动时是否静默（不显示启动器）；从未写过时默认静默。
public final class SilentLoginLaunch {
    public static let defaultKey = "silentLoginLaunch"

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = SilentLoginLaunch.defaultKey) {
        self.defaults = defaults
        self.key = key
    }

    public var isEnabled: Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    public func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: key)
    }
}
