import AppKit
import SwiftUI

struct GeneralSettingsPage: View {
    let coordinator: SettingsCoordinator
    let appearance: Binding<AppearancePreference>
    @Bindable var updates: AppUpdateController

    var body: some View {
        Form {
            LaunchBehaviorSection(coordinator: coordinator, appearance: appearance)
            GlobalShortcutSection(coordinator: coordinator)
            Section("更新") {
                Toggle("启动时自动检查更新", isOn: $updates.automaticallyChecksOnLaunch)
                    .accessibilityIdentifier("settings.autoUpdateToggle")
                Text("仅在启动时检查正式版更新，更改从下次启动生效。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: coordinator.refreshLoginItemState)
    }
}

private struct LaunchBehaviorSection: View {
    let coordinator: SettingsCoordinator
    let appearance: Binding<AppearancePreference>

    var body: some View {
        Section("启动器") {
            Toggle(
                "登录时启动 Leap",
                isOn: Binding(
                    get: { coordinator.loginItemState.isEnabled },
                    set: { isEnabled in
                        coordinator.setLaunchAtLogin(isEnabled)
                    }
                )
            )
            .accessibilityIdentifier("settings.launchAtLoginToggle")

            if let detail = coordinator.loginItemState.detail {
                VStack(alignment: .leading, spacing: 6) {
                    Text(detail)
                        .foregroundStyle(.secondary)
                    if coordinator.loginItemState == .requiresApproval {
                        Button("打开登录项设置", action: coordinator.openSystemLoginItems)
                    }
                }
            }
            if let error = coordinator.loginItemError {
                SettingsErrorMessage(error)
            }

            Toggle(
                "登录启动时静默",
                isOn: Binding(
                    get: { coordinator.silencesLoginLaunch },
                    set: { coordinator.setSilencesLoginLaunch($0) }
                )
            )
            .accessibilityIdentifier("settings.silentLoginLaunchToggle")
            .disabled(!coordinator.loginItemState.isEnabled)
            Text("登录启动时不弹出启动器，只注册全局快捷键；按快捷键、点程序坞图标或用 Finder 重开时才显示。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(
                "在程序坞中显示图标",
                isOn: Binding(
                    get: { coordinator.showsDockIcon },
                    set: { coordinator.setShowsDockIcon($0) }
                )
            )
            .accessibilityIdentifier("settings.showDockIconToggle")
            Text("关闭后图标会同时从程序坞和 ⌘Tab 中移除，仍可用全局快捷键唤起 Leap。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let error = coordinator.dockVisibilityError {
                SettingsErrorMessage(error)
            }

            Picker("外观", selection: appearance) {
                ForEach(AppearancePreference.allCases) { preference in
                    Text(preference.title).tag(preference)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("settings.appearancePicker")
        }
    }
}

private struct GlobalShortcutSection: View {
    let coordinator: SettingsCoordinator

    var body: some View {
        Section("全局快捷键") {
            LabeledContent("唤起 Leap") {
                ShortcutRecorder(shortcut: coordinator.shortcut, onRecord: coordinator.updateShortcut)
                    .frame(width: 160)
            }
            Text("快捷键必须包含 Command、Option 或 Control；如果系统拒绝注册，将继续使用原来的组合。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("恢复默认（⌥Space）", action: coordinator.restoreDefaultShortcut)
                .disabled(coordinator.shortcut == .defaultValue)
            if let error = coordinator.shortcutError {
                SettingsErrorMessage(error)
            }
        }
    }
}

private struct ShortcutRecorder: NSViewRepresentable {
    let shortcut: HotKeyShortcut
    let onRecord: (HotKeyShortcut) -> Void

    func makeNSView(context: Context) -> HotKeyRecorderButton {
        let button = HotKeyRecorderButton(title: shortcut.displayName, target: nil, action: nil)
        button.identifier = NSUserInterfaceItemIdentifier("settings.shortcutRecorder")
        button.onRecord = onRecord
        return button
    }

    func updateNSView(_ button: HotKeyRecorderButton, context: Context) {
        button.title = shortcut.displayName
        button.onRecord = onRecord
    }
}

private final class HotKeyRecorderButton: NSButton {
    var onRecord: ((HotKeyShortcut) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        // NSButton 点击后默认不会保留键盘焦点，录制器必须主动接收随后的组合键事件。
        window?.makeFirstResponder(self)
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        title = "按下新快捷键"
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard let shortcut = HotKeyShortcut(event: event) else {
            NSSound.beep()
            return
        }
        onRecord?(shortcut)
        window?.makeFirstResponder(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        keyDown(with: event)
        return true
    }
}
