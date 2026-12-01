# 登录启动时静默，只有用户主动触发才显示启动器

## Context

现状：`AppDelegate.applicationDidFinishLaunching` 无条件在下一个主线程 tick 调用 `launcherPanelController.present()`（`Sources/Leap/AppDelegate.swift:47-58`）。因此「登录时启动 Leap」打开后，用户每次开机/登录都会立刻被启动器面板挡住屏幕。

目标：登录项启动（launchd 在登录时拉起）时**不显示启动器面板**，应用静默常驻并注册全局快捷键；用户按全局快捷键、点程序坞图标、或用 Finder 再次打开应用时才显示。

**已确认的决策：**

- 加设置开关「登录启动时静默」，**默认静默**（`UserDefaults` 无记录 = 静默），放在设置 → 通用 → 启动器 里「登录时启动 Leap」下方。
- 登录启动时**照常**静默检查应用更新（不改 `AppUpdateController`）。
- 只写本计划文件，不动 `openspec/`。

## 现状（代码事实）

- 唯一 `NSApplicationDelegate`：`Sources/Leap/AppDelegate.swift`，由 `LeapApp.swift` 的 `@NSApplicationDelegateAdaptor` 接入；`applicationWillFinishLaunching` 已在其中（设激活策略）。
- 启动展示点：`applicationDidFinishLaunching` 内 `Task { @MainActor in ... }` 的 `launcherPanelController.present(on: testingDisplay)`（DEBUG + `-leap-testing-support-directory`）或 `present()`（Release）。
- 面板懒创建：`LauncherPanelController.present(on:fallbackLocation:)` 里 `panel ?? createPanel()`，所以「启动时不 present」不会留下空窗口，首次快捷键唤起时才建窗。
- 其它展示入口（都属「用户主动触发」，无需改动）：`AppDelegate.makeGlobalHotKey()` 的全局快捷键回调、`applicationShouldHandleReopen`（程序坞图标 / Finder 重开）。
- 全局快捷键注册在 `applicationDidFinishLaunching` 同步段，与 `present()` 无关，静默启动时照常执行。
- 登录项注册：`SettingsCoordinator.setLaunchAtLogin` 走 `SMAppService.mainApp.register()`（macOS 13+）；设置页「登录时启动 Leap」默认关闭。
- 持久化惯例：`UserDefaults` + 可注入 `defaults`/`key` 的小 Store（`Sources/LeapCore/DockVisibility.swift`、`PluginEnabledStore.swift`），单测用独立 suite（`Tests/LeapTests/DockVisibilityTests.swift`）。
- 现有 `UserDefaults` 键：`appearancePreference`、`globalHotKeyShortcut`、`showsDockIcon`、`disabledPluginIDs`、`launcherUsageRecords`。
- UI 测试：`app.launch()`（`Tests/LeapUITests/LeapUITests.swift`）走普通 LaunchServices 启动，不触发登录项判定，`present()` 行为不变。

## 判定「登录项启动」的方式

`SMAppService` 没有对应 API。用 AppKit 官方事件通道：启动时收到的 `kAEOpenApplication` 事件若 `keyAEPropData == keyAELaunchedAsLogInItem` 即为登录项启动；`keyAEPropData` 缺失或为 0 表示普通启动（Electron `wasOpenedAtLogin` 与社区方案都走这条）。

```swift
private static var wasLaunchedAsLoginItem: Bool {
    guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
    return event.eventID == kAEOpenApplication
        && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
}
```

关键约束：`currentAppleEvent` 只在启动事件派发期间有效，必须在 `applicationWillFinishLaunching` 读出来存进属性，不能在后面的 `Task` 里再读。

## Approach

1. **新增 `Sources/LeapCore/SilentLoginLaunch.swift`**（小 Store，惯例同 `DockVisibility`）：
   - `defaultKey = "silentLoginLaunch"`，`init(defaults:key:)` 可注入。
   - `isEnabled`：未写过 → `true`（默认静默）；`setEnabled(_:)` 写入。
2. **`AppDelegate`**：
   - 新增 `private let silentLoginLaunch = SilentLoginLaunch()` 与 `private var launchedAsLoginItem = false`。
   - `applicationWillFinishLaunching` 里赋值 `launchedAsLoginItem = Self.wasLaunchedAsLoginItem`（同一处已读一次 `DockVisibility`）。
   - `applicationDidFinishLaunching` 的启动 task：`shouldPresentAtLaunch`（`!(launchedAsLoginItem && silentLoginLaunch.isEnabled)`）为假时跳过 `present()`；DEBUG 的测试夹具分支（`-leap-testing-support-directory` / `-leap-measure-hot-wakes`）保持无条件 present，避免 UI 测试与性能脚本失依赖。
3. **`SettingsCoordinator`**：持有 `private let silentLoginLaunch: SilentLoginLaunch` 与 `private(set) var silencesLoginLaunch: Bool`（init 读取，参数带默认值 `= .init()`），提供 `setSilencesLoginLaunch(_:)`（写 store + 更新状态，纯 UserDefaults 无失败路径）。
4. **设置页 `LaunchBehaviorSection`**：「登录时启动 Leap」下方加 `Toggle("登录启动时静默", ...)`，caption 说明「登录启动时不弹出启动器，只注册全局快捷键；按快捷键或点程序坞图标时显示。」，`accessibilityIdentifier("settings.silentLoginLaunchToggle")`，并在未开启登录项时 `.disabled(...)`。
5. **单测** `Tests/LeapTests/SilentLoginLaunchTests.swift`：未写过默认静默、写入后读到并持久化。
6. 不做的事：不加 `LSUIElement`、不改 `AppUpdateController` 的启动检查、不动 `openspec/`、不做「登录启动后延迟 N 秒自动收起」之类的额外逻辑。

## Files to modify

- 新增 `Sources/LeapCore/SilentLoginLaunch.swift`
- `Sources/Leap/AppDelegate.swift`（登录项判定 + 启动是否 present）
- `Sources/Leap/SettingsCoordinator.swift`（`silencesLoginLaunch` 状态 + setter）
- `Sources/Leap/GeneralSettingsPage.swift`（新 Toggle + caption）
- 新增 `Tests/LeapTests/SilentLoginLaunchTests.swift`

## Reuse

- `LauncherPanelController.present(...)`：不变，懒创建面板即天然支持「启动不显示」。
- `AppDelegate.applicationShouldHandleReopen` / `makeGlobalHotKey()`：已是主动触发入口。
- `Sources/LeapCore/DockVisibility.swift` 的 Store 形态与 `Tests/LeapTests/DockVisibilityTests.swift` 的 suite 写法。
- `SettingsErrorMessage`、`LoginItemState.detail` 等既有设置页片段。

## Steps

- [x] 新增 `SilentLoginLaunch`（默认静默 + 读写）
- [x] `AppDelegate` 在 `applicationWillFinishLaunching` 记录 `launchedAsLoginItem`
- [x] 启动 task 按「登录项启动 + 开关开启」跳过 `present()`
- [x] `SettingsCoordinator` 暴露 `silencesLoginLaunch` / `setSilencesLoginLaunch`
- [x] `LaunchBehaviorSection` 加开关与说明文案（登录项未开启时禁用）
- [x] 单测 `SilentLoginLaunchTests`
- [x] 构建 + 单测 + `swiftlint` + 手动验收（用户亲眼确认后再提交）

## Verification

- `xcodebuild build -workspace Leap.xcworkspace -scheme Leap -destination 'platform=macOS'`
- `xcodebuild test -workspace Leap.xcworkspace -scheme Leap -destination 'platform=macOS' -only-testing:LeapTests`
- `swiftlint`
- 手动（用户亲眼确认，确认前不提交）：
  1. 设置里打开「登录时启动 Leap」，退出登录再登录 → **不出现**启动器面板；程序坞图标（若开启）在，但没有窗口。
  2. 登录后按全局快捷键（默认 ⌥⌘L）→ 面板正常显示在前台窗口所在屏幕，可直接输入。
  3. 关闭「登录启动时静默」后重新登录 → 面板照旧自动显示（开关生效）。
  4. 退出应用后从 Finder / 程序坞手动启动 → 面板照旧立即显示（普通启动不受影响）。
  5. 点程序坞图标 → 面板显示（`applicationShouldHandleReopen` 回归）。

## 风险

- AppleEvent 判定在打包/签名差异下若失效（返回 `false`），行为退化为「照旧显示」，不会更糟；需要一次真实重新登录验证。
- Xcode 直接运行（未打包/无登录项上下文）时事件不带 `keyAEPropData`，判定为普通启动 → 开发时行为不变。
- 登录启动时 `appUpdates.start()` 仍静默检查更新，发现更新才弹 Sparkle 窗口（本次有意保留）。
- 登录项未开启时开关被禁用，但键值仍保留；重新开启登录项后沿用上次选择。
