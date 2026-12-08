import AppKit

@MainActor
final class SettingsWindow: NSWindowController {
    enum LaunchAtLoginState: Equatable {
        case off
        case on
        case pendingApproval
        case unavailable(String)
    }

    private let applicationSwitch = NSSwitch()
    private let launchAtLoginSwitch = NSSwitch()
    private let loginItemApprovalButton = NSButton(title: "在系统设置中允许…", target: nil, action: nil)
    private let launchAtLoginNote = NSTextField(labelWithString: "")
    private let hideWindowAtLoginSwitch = NSSwitch()
    private let hideMenuBarIconSwitch = NSSwitch()
    private let sourcePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let lockSwitch = NSSwitch()
    private let passwordRestoreSwitch = NSSwitch()
    private let accessibilityStatusDot = NSImageView()
    private let accessibilityStatus = NSTextField(labelWithString: "未授权")
    private let accessibilityButton = NSButton(title: "去授权…", target: nil, action: nil)
    private let accessibilityExplanation = NSTextField(wrappingLabelWithString:
        "授权后可识别当前焦点，在离开密码框时更准确地回切。无需开启输入监控。"
    )
    private let hint = NSTextField(wrappingLabelWithString: "")
    private var displayedSources: [InputSource]?
    private var displayedSourceID: String?
    private let onApplicationEnabledChange: (Bool) -> Void
    private let onLaunchAtLoginChange: (Bool) -> Void
    private let onLoginItemApprovalRequest: () -> Void
    private let onHideWindowAtLoginChange: (Bool) -> Void
    private let onHideMenuBarIconChange: (Bool) -> Void
    private let onSourceChange: (String) -> Void
    private let onLockChange: (Bool) -> Void
    private let onPasswordRestoreChange: (Bool) -> Void
    private let onAccessibilityRequest: () -> Void

    init(
        onApplicationEnabledChange: @escaping (Bool) -> Void,
        onLaunchAtLoginChange: @escaping (Bool) -> Void,
        onLoginItemApprovalRequest: @escaping () -> Void,
        onHideWindowAtLoginChange: @escaping (Bool) -> Void,
        onHideMenuBarIconChange: @escaping (Bool) -> Void,
        onSourceChange: @escaping (String) -> Void,
        onLockChange: @escaping (Bool) -> Void,
        onPasswordRestoreChange: @escaping (Bool) -> Void,
        onAccessibilityRequest: @escaping () -> Void
    ) {
        self.onApplicationEnabledChange = onApplicationEnabledChange
        self.onLaunchAtLoginChange = onLaunchAtLoginChange
        self.onLoginItemApprovalRequest = onLoginItemApprovalRequest
        self.onHideWindowAtLoginChange = onHideWindowAtLoginChange
        self.onHideMenuBarIconChange = onHideMenuBarIconChange
        self.onSourceChange = onSourceChange
        self.onLockChange = onLockChange
        self.onPasswordRestoreChange = onPasswordRestoreChange
        self.onAccessibilityRequest = onAccessibilityRequest

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 390, height: 461),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "输入法锁定"
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.isReleasedWhenClosed = false
        super.init(window: window)

        window.contentView = makeContentView()
        window.initialFirstResponder = sourcePicker
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        // Let the status menu finish tracking before asking for keyboard focus.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                guard let window = self?.window else { return }
                if NSApp.isHidden { NSApp.unhideWithoutActivation() }
                window.makeKeyAndOrderFront(nil)
                if #available(macOS 14, *) {
                    NSApp.activate()
                } else {
                    NSApp.activate(ignoringOtherApps: true)
                }
                if !NSApp.isActive { window.orderFrontRegardless() }
            }
        }
    }

    func updateSources(_ sources: [InputSource], selectedID: String?) {
        guard displayedSources != sources || displayedSourceID != selectedID else { return }
        displayedSources = sources
        displayedSourceID = selectedID

        sourcePicker.removeAllItems()
        guard let menu = sourcePicker.menu else { return }
        menu.autoenablesItems = false

        let selectedSource = sources.first { $0.id == selectedID }
        if selectedSource == nil {
            let title = selectedID == nil ? "选择输入法" : "原输入法不可用"
            sourcePicker.addItem(withTitle: title)
            sourcePicker.lastItem?.isEnabled = false
        }

        let names = Dictionary(grouping: sources, by: \.name)
        for source in sources {
            let title = names[source.name, default: []].count > 1
                ? "\(source.name)（\(source.id)）" : source.name
            sourcePicker.addItem(withTitle: title)
            sourcePicker.lastItem?.representedObject = source.id
        }
        if let selection = sourcePicker.itemArray.first(where: {
            ($0.representedObject as? String) == selectedID
        }) {
            sourcePicker.select(selection)
        }
        sourcePicker.isEnabled = !sources.isEmpty
        sourcePicker.toolTip = selectedSource?.name
    }

    func updateState(
        applicationEnabled: Bool, lockEnabled: Bool, canEnableLock: Bool,
        restoresAfterPassword: Bool, status: LockStatus
    ) {
        applicationSwitch.state = applicationEnabled ? .on : .off
        lockSwitch.state = lockEnabled ? .on : .off
        lockSwitch.isEnabled = lockEnabled || canEnableLock
        passwordRestoreSwitch.state = restoresAfterPassword ? .on : .off
        hint.stringValue = switch status {
        case .applicationDisabled: "已停用。启用后会按当前设置运行。"
        case .sourcesUnavailable: "暂时无法读取 macOS 输入源。"
        case .sourceMissing: "原输入法已停用，请重新选择。"
        case .unconfigured where displayedSources?.isEmpty == true: "请先在系统设置中添加输入法。"
        case .selectionUnconfirmed: "暂时无法确认输入法已恢复。"
        case .secureInput: "安全输入开启，暂停自动切换。"
        default: lockEnabled
            ? "安全输入结束后恢复首选输入法。"
            : "单独开启时，恢复进入密码框前使用的输入法。"
        }
    }

    func updateAccessibility(granted: Bool, requested: Bool) {
        let status = granted ? "已授权" : "未授权"
        if accessibilityStatus.stringValue != status {
            accessibilityStatus.stringValue = status
            accessibilityStatus.textColor = granted ? .labelColor : .secondaryLabelColor
            accessibilityStatusDot.contentTintColor = granted ? .systemGreen : .systemGray
        }
        let action = requested ? "打开系统设置…" : "去授权…"
        if accessibilityButton.title != action {
            accessibilityButton.title = action
        }
        if accessibilityButton.isHidden != granted {
            accessibilityButton.isHidden = granted
        }
    }

    func updateLaunchAtLogin(_ state: LaunchAtLoginState) {
        launchAtLoginSwitch.state = state == .on || state == .pendingApproval ? .on : .off
        loginItemApprovalButton.isHidden = state != .pendingApproval
        if case let .unavailable(reason) = state {
            launchAtLoginSwitch.isEnabled = false
            launchAtLoginNote.stringValue = reason
            launchAtLoginNote.isHidden = false
        } else {
            launchAtLoginSwitch.isEnabled = true
            launchAtLoginNote.isHidden = true
        }
    }

    func updateHideWindowAtLogin(_ hidesWindow: Bool) {
        hideWindowAtLoginSwitch.state = hidesWindow ? .on : .off
    }

    func updateHideMenuBarIcon(_ hidesIcon: Bool) {
        hideMenuBarIconSwitch.state = hidesIcon ? .on : .off
    }

    func showLaunchAtLoginError(enabling: Bool, error: Error) {
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = enabling ? "无法开启登录时启动" : "无法关闭登录时启动"
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "好")
        alert.beginSheetModal(for: window)
    }

    private func makeContentView() -> NSView {
        applicationSwitch.target = self
        applicationSwitch.action = #selector(applicationEnabledChanged)
        applicationSwitch.setAccessibilityLabel("启用应用")

        launchAtLoginSwitch.target = self
        launchAtLoginSwitch.action = #selector(launchAtLoginChanged)
        launchAtLoginSwitch.setAccessibilityLabel("登录时启动")
        launchAtLoginSwitch.toolTip = "登录 macOS 后自动启动应用。"
        loginItemApprovalButton.target = self
        loginItemApprovalButton.action = #selector(openLoginItemSettings)
        loginItemApprovalButton.bezelStyle = .rounded
        loginItemApprovalButton.setAccessibilityLabel("在系统设置中允许登录时启动")
        launchAtLoginNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        launchAtLoginNote.textColor = .secondaryLabelColor
        let loginControls = NSStackView(views: [loginItemApprovalButton, launchAtLoginNote, launchAtLoginSwitch])
        loginControls.orientation = .horizontal
        loginControls.alignment = .centerY
        loginControls.spacing = 8

        hideWindowAtLoginSwitch.target = self
        hideWindowAtLoginSwitch.action = #selector(hideWindowAtLoginChanged)
        hideWindowAtLoginSwitch.setAccessibilityLabel("登录时隐藏窗口")
        hideWindowAtLoginSwitch.toolTip = "随 macOS 登录启动时，隐藏设置窗口。"

        hideMenuBarIconSwitch.target = self
        hideMenuBarIconSwitch.action = #selector(hideMenuBarIconChanged)
        hideMenuBarIconSwitch.setAccessibilityLabel("隐藏菜单栏图标")
        hideMenuBarIconSwitch.toolTip = "隐藏后可从「应用程序」重新打开「输入法锁定」进入设置。"

        sourcePicker.target = self
        sourcePicker.action = #selector(sourceChanged)
        sourcePicker.setAccessibilityLabel("首选输入法")
        sourcePicker.cell?.lineBreakMode = .byTruncatingTail

        lockSwitch.target = self
        lockSwitch.action = #selector(lockChanged)
        lockSwitch.setAccessibilityLabel("锁定输入法")

        passwordRestoreSwitch.target = self
        passwordRestoreSwitch.action = #selector(passwordRestoreChanged)
        passwordRestoreSwitch.setAccessibilityLabel("离开密码框后切回")

        accessibilityButton.target = self
        accessibilityButton.action = #selector(requestAccessibility)
        accessibilityButton.bezelStyle = .rounded
        accessibilityButton.toolTip = "在系统设置的「隐私与安全性 → 辅助功能」中允许「输入法锁定」。"
        let dotImage = NSImage(size: NSSize(width: 6, height: 6), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        dotImage.isTemplate = true
        accessibilityStatusDot.image = dotImage
        accessibilityStatusDot.contentTintColor = .systemGray
        accessibilityStatusDot.setAccessibilityElement(false)
        accessibilityStatus.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        accessibilityStatus.textColor = .secondaryLabelColor
        let accessibilityState = NSStackView(views: [accessibilityStatusDot, accessibilityStatus])
        accessibilityState.orientation = .horizontal
        accessibilityState.alignment = .centerY
        accessibilityState.spacing = 5
        let accessibilityControls = NSStackView(views: [accessibilityState, accessibilityButton])
        accessibilityControls.orientation = .horizontal
        accessibilityControls.alignment = .centerY
        accessibilityControls.spacing = 8
        accessibilityExplanation.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        accessibilityExplanation.textColor = .secondaryLabelColor

        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        let applicationRow = makeRow("启用", control: applicationSwitch, expands: false)
        let launchAtLoginRow = makeRow("登录时启动", control: loginControls, expands: false)
        let hideWindowAtLoginRow = makeRow("登录时隐藏窗口", control: hideWindowAtLoginSwitch, expands: false)
        let hideMenuBarIconRow = makeRow("隐藏菜单栏图标", control: hideMenuBarIconSwitch, expands: false)
        let inputRow = makeRow("首选输入法", control: sourcePicker, expands: true)
        let lockRow = makeRow("锁定输入法", control: lockSwitch, expands: false)
        let passwordRestoreRow = makeRow("离开密码框后切回", control: passwordRestoreSwitch, expands: false)
        let divider = NSBox()
        divider.boxType = .separator
        let permissionDivider = NSBox()
        permissionDivider.boxType = .separator
        let permissionRow = makeRow("辅助功能（可选）", control: accessibilityControls, expands: false)
        let form = NSStackView(views: [
            applicationRow, launchAtLoginRow, hideWindowAtLoginRow, hideMenuBarIconRow, divider,
            inputRow, lockRow, passwordRestoreRow, hint,
            permissionDivider, permissionRow, accessibilityExplanation,
        ])
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 12
        form.setCustomSpacing(7, after: passwordRestoreRow)
        form.setCustomSpacing(5, after: permissionRow)
        form.translatesAutoresizingMaskIntoConstraints = false

        let quitButton = NSButton(title: "退出应用", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quitButton.bezelStyle = .rounded
        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.distribution = .gravityAreas
        footer.addView(quitButton, in: .leading)

        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            let versionLabel = NSTextField(labelWithString: "版本 \(version)")
            versionLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            versionLabel.textColor = .secondaryLabelColor
            footer.addView(versionLabel, in: .trailing)
        }
        form.addArrangedSubview(footer)

        let content = NSView()
        content.addSubview(form)
        NSLayoutConstraint.activate([
            form.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            form.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            form.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            form.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
            applicationRow.widthAnchor.constraint(equalTo: form.widthAnchor),
            launchAtLoginRow.widthAnchor.constraint(equalTo: form.widthAnchor),
            hideWindowAtLoginRow.widthAnchor.constraint(equalTo: form.widthAnchor),
            hideMenuBarIconRow.widthAnchor.constraint(equalTo: form.widthAnchor),
            inputRow.widthAnchor.constraint(equalTo: form.widthAnchor),
            divider.widthAnchor.constraint(equalTo: form.widthAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),
            lockRow.widthAnchor.constraint(equalTo: form.widthAnchor),
            passwordRestoreRow.widthAnchor.constraint(equalTo: form.widthAnchor),
            hint.widthAnchor.constraint(equalTo: form.widthAnchor),
            permissionDivider.widthAnchor.constraint(equalTo: form.widthAnchor),
            permissionDivider.heightAnchor.constraint(equalToConstant: 1),
            permissionRow.widthAnchor.constraint(equalTo: form.widthAnchor),
            accessibilityExplanation.widthAnchor.constraint(equalTo: form.widthAnchor),
            footer.widthAnchor.constraint(equalTo: form.widthAnchor),
        ])
        return content
    }

    private func makeRow(_ title: String, control: NSView, expands: Bool) -> NSView {
        let row = NSView()
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        label.setContentHuggingPriority(.required, for: .horizontal)

        label.translatesAutoresizingMaskIntoConstraints = false
        control.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(label)
        row.addSubview(control)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 27),
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            control.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            control.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            expands
                ? control.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 24)
                : control.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 24),
        ])
        return row
    }

    @objc private func applicationEnabledChanged() {
        onApplicationEnabledChange(applicationSwitch.state == .on)
    }

    @objc private func launchAtLoginChanged() {
        onLaunchAtLoginChange(launchAtLoginSwitch.state == .on)
    }

    @objc private func hideWindowAtLoginChanged() {
        onHideWindowAtLoginChange(hideWindowAtLoginSwitch.state == .on)
    }

    @objc private func hideMenuBarIconChanged() {
        onHideMenuBarIconChange(hideMenuBarIconSwitch.state == .on)
    }

    @objc private func openLoginItemSettings() {
        onLoginItemApprovalRequest()
    }

    @objc private func sourceChanged() {
        guard let id = sourcePicker.selectedItem?.representedObject as? String else { return }
        onSourceChange(id)
    }

    @objc private func lockChanged() {
        onLockChange(lockSwitch.state == .on)
    }

    @objc private func passwordRestoreChanged() {
        onPasswordRestoreChange(passwordRestoreSwitch.state == .on)
    }

    @objc private func requestAccessibility() {
        onAccessibilityRequest()
    }
}
