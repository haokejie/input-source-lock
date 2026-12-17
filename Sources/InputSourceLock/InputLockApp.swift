import AppKit
import Carbon
import Foundation
import ServiceManagement

@MainActor
final class InputLockApp: NSObject, NSApplicationDelegate {
    private enum PreferenceKey {
        static let applicationEnabled = "applicationEnabled"
        static let hideWindowAtLogin = "hideWindowAtLogin"
        static let hideMenuBarIcon = "hideMenuBarIcon"
        static let preferredSource = "preferredInputSourceID"
        static let lockEnabled = "lockEnabled"
        static let restoreAfterPassword = "restoreAfterPassword"
    }

    private let defaults: UserDefaults
    private var applicationEnabled: Bool
    private var preferredSourceID: String?
    private var sources: [InputSource]?
    private var policy: LockPolicy
    private var restoresAfterPassword: Bool
    private var passwordRestorePolicy = PasswordRestorePolicy()
    private var settingsWindow: SettingsWindow?
    private var accessibilityRefreshTimer: Timer?
    private var requestedAccessibility = false
    private var statusItem: NSStatusItem?
    private let statusRow = NSMenuItem()
    private let applicationToggleItem = NSMenuItem()
    private let toggleItem = NSMenuItem()
    private var checkTimer: Timer?
    private var nextCheckAt: TimeInterval?
    private var status: LockStatus = .unconfigured
    private var workspaceObservers: [any NSObjectProtocol] = []

    init(defaults: UserDefaults) {
        self.defaults = defaults
        // Preserve the startup behavior of earlier versions.
        defaults.register(defaults: [
            PreferenceKey.applicationEnabled: true,
            PreferenceKey.hideWindowAtLogin: true,
            PreferenceKey.hideMenuBarIcon: false,
        ])
        applicationEnabled = defaults.bool(forKey: PreferenceKey.applicationEnabled)
        let preferredSourceID = defaults.string(forKey: PreferenceKey.preferredSource)
        self.preferredSourceID = preferredSourceID
        restoresAfterPassword = defaults.bool(forKey: PreferenceKey.restoreAfterPassword)
        policy = LockPolicy(
            desktopIsActive: false,
            isEnabled: preferredSourceID != nil && defaults.bool(forKey: PreferenceKey.lockEnabled)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shouldShowSettings = !wasLaunchedAtLogin || !hidesWindowAtLogin
        createMenu()
        startObserving()
        policy.setDesktopActive(SystemInput.desktopIsActive)
        refreshSources()
        if shouldShowSettings { openSettings(nil) }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshAccessibilityStatus()
        refreshLaunchAtLoginStatus()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings(nil)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        cancelCheck()
        accessibilityRefreshTimer?.invalidate()
        DistributedNotificationCenter.default().removeObserver(self)
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
    }

    private var wasLaunchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventClass == AEEventClass(kCoreEventClass),
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }

    private var hidesWindowAtLogin: Bool {
        get { defaults.bool(forKey: PreferenceKey.hideWindowAtLogin) }
        set { defaults.set(newValue, forKey: PreferenceKey.hideWindowAtLogin) }
    }

    private var hidesMenuBarIcon: Bool {
        get { defaults.bool(forKey: PreferenceKey.hideMenuBarIcon) }
        set {
            defaults.set(newValue, forKey: PreferenceKey.hideMenuBarIcon)
            statusItem?.isVisible = !newValue
        }
    }

    private var preferredSource: InputSource? {
        sources?.first { $0.id == preferredSourceID }
    }

    private var statusBlockingChecks: LockStatus? {
        guard applicationEnabled else { return .applicationDisabled }
        guard sources != nil else { return .sourcesUnavailable }
        guard preferredSourceID != nil else { return .unconfigured }
        guard preferredSource != nil else { return .sourceMissing }
        return policy.idleStatus
    }

    private var usesStandalonePasswordRestore: Bool {
        applicationEnabled && restoresAfterPassword && policy.desktopIsActive && statusBlockingChecks != nil
    }

    private func createMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        statusRow.isEnabled = false
        menu.addItem(statusRow)

        applicationToggleItem.title = "启用"
        applicationToggleItem.target = self
        applicationToggleItem.action = #selector(toggleApplication(_:))
        menu.addItem(applicationToggleItem)

        toggleItem.target = self
        toggleItem.action = #selector(toggleLock(_:))
        menu.addItem(toggleItem)
        let settings = NSMenuItem(title: "设置…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        menu.addItem(quit)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.imagePosition = .imageOnly
        item.menu = menu
        item.isVisible = !hidesMenuBarIcon
        statusItem = item
    }

    @objc private func openSettings(_ sender: Any?) {
        if settingsWindow == nil {
            settingsWindow = SettingsWindow(
                onApplicationEnabledChange: { [weak self] enabled in self?.setApplicationEnabled(enabled) },
                onLaunchAtLoginChange: { [weak self] enabled in self?.setLaunchAtLogin(enabled) },
                onLoginItemApprovalRequest: {
                    if #available(macOS 13, *) { SMAppService.openSystemSettingsLoginItems() }
                },
                onHideWindowAtLoginChange: { [weak self] hidden in self?.hidesWindowAtLogin = hidden },
                onHideMenuBarIconChange: { [weak self] hidden in self?.hidesMenuBarIcon = hidden },
                onSourceChange: { [weak self] id in self?.setPreferredSource(id) },
                onLockChange: { [weak self] enabled in self?.setLockEnabled(enabled) },
                onPasswordRestoreChange: { [weak self] enabled in self?.setPasswordRestoreEnabled(enabled) },
                onAccessibilityRequest: { [weak self] in self?.requestAccessibility() }
            )
        }
        updateSettings()
        refreshAccessibilityStatus()
        refreshLaunchAtLoginStatus()
        settingsWindow?.updateHideWindowAtLogin(hidesWindowAtLogin)
        settingsWindow?.updateHideMenuBarIcon(hidesMenuBarIcon)
        settingsWindow?.present()
        watchAccessibilityStatus()
    }

    private func updateSettings() {
        guard let settingsWindow else { return }
        settingsWindow.updateSources(sources ?? [], selectedID: preferredSourceID)
        settingsWindow.updateState(
            applicationEnabled: applicationEnabled,
            lockEnabled: policy.isEnabled,
            canEnableLock: preferredSource != nil,
            restoresAfterPassword: restoresAfterPassword,
            status: status
        )
    }

    private func refreshAccessibilityStatus() {
        settingsWindow?.updateAccessibility(
            granted: SecureInputAccess.accessibilityGranted, requested: requestedAccessibility
        )
    }

    private func watchAccessibilityStatus() {
        guard accessibilityRefreshTimer == nil else { return }
        let timer = Timer(
            timeInterval: 1, target: self, selector: #selector(checkVisibleAccessibilityStatus(_:)),
            userInfo: nil, repeats: true
        )
        timer.tolerance = 0.2
        accessibilityRefreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func checkVisibleAccessibilityStatus(_ timer: Timer) {
        guard settingsWindow?.window?.isVisible == true else {
            timer.invalidate()
            accessibilityRefreshTimer = nil
            return
        }
        refreshAccessibilityStatus()
    }

    private func requestAccessibility() {
        defer { refreshAccessibilityStatus() }
        guard !SecureInputAccess.accessibilityGranted else { return }
        if requestedAccessibility {
            SecureInputAccess.openAccessibilitySettings()
        } else {
            requestedAccessibility = true
            SecureInputAccess.requestAccessibility()
        }
    }

    private func refreshLaunchAtLoginStatus() {
        guard let settingsWindow else { return }
        guard #available(macOS 13, *) else {
            settingsWindow.updateLaunchAtLogin(.unavailable("需要 macOS 13 或更新版本"))
            return
        }
        let state: SettingsWindow.LaunchAtLoginState = switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .pendingApproval
        // Before the first registration, macOS can return .notFound.
        case .notRegistered, .notFound: .off
        @unknown default: .unavailable("无法读取登录项状态")
        }
        settingsWindow.updateLaunchAtLogin(state)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        guard #available(macOS 13, *) else { return }
        defer { refreshLaunchAtLoginStatus() }

        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            switch (enabled, service.status) {
            case (true, .enabled), (true, .requiresApproval),
                 (false, .notRegistered), (false, .notFound):
                return
            default:
                settingsWindow?.showLaunchAtLoginError(enabling: enabled, error: error)
            }
        }
    }

    private func setApplicationEnabled(_ enabled: Bool) {
        guard applicationEnabled != enabled else { return }
        applicationEnabled = enabled
        defaults.set(enabled, forKey: PreferenceKey.applicationEnabled)
        policy.allowRetry()
        SecureInputAccess.resetFocusHistory()
        resetPasswordContext()
        resetCheck()
    }

    private func setPreferredSource(_ id: String) {
        guard id != preferredSourceID, sources?.contains(where: { $0.id == id }) == true else { return }
        preferredSourceID = id
        defaults.set(id, forKey: PreferenceKey.preferredSource)
        policy.allowRetry()
        resetCheck()
    }

    private func setLockEnabled(_ enabled: Bool) {
        guard !enabled || preferredSource != nil else { return }
        policy.setEnabled(enabled)
        defaults.set(enabled, forKey: PreferenceKey.lockEnabled)
        resetPasswordContext()
        resetCheck()
    }

    private func setPasswordRestoreEnabled(_ enabled: Bool) {
        restoresAfterPassword = enabled
        defaults.set(enabled, forKey: PreferenceKey.restoreAfterPassword)
        resetPasswordContext()
        resetCheck()
    }

    private func refreshSources() {
        sources = SystemInput.availableSources()
        policy.allowRetry()
        resetPasswordContext()
        resetCheck()
    }

    private func startObserving() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(
            self, selector: #selector(inputSourceChanged(_:)), name: SystemInput.selectionChanged,
            object: nil, suspensionBehavior: .deliverImmediately
        )
        center.addObserver(
            self, selector: #selector(enabledSourcesChanged(_:)), name: SystemInput.enabledSourcesChanged,
            object: nil, suspensionBehavior: .deliverImmediately
        )

        observeWorkspace(NSWorkspace.didActivateApplicationNotification, change: .applicationActivated)
        observeWorkspace(NSWorkspace.sessionDidBecomeActiveNotification, change: .desktopReturned)
        observeWorkspace(NSWorkspace.didWakeNotification, change: .desktopReturned)
        observeWorkspace(NSWorkspace.sessionDidResignActiveNotification, change: .desktopLeft)
        observeWorkspace(NSWorkspace.willSleepNotification, change: .desktopLeft)
    }

    private enum WorkspaceChange: Sendable {
        case applicationActivated
        case desktopReturned
        case desktopLeft
    }

    private func observeWorkspace(_ name: Notification.Name, change: WorkspaceChange) {
        let observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: name, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.workspaceChanged(change)
            }
        }
        workspaceObservers.append(observer)
    }

    private func workspaceChanged(_ change: WorkspaceChange) {
        switch change {
        case .applicationActivated:
            policy.allowRetry()
        case .desktopReturned:
            SecureInputAccess.resetFocusHistory()
            policy.setDesktopActive(SystemInput.desktopIsActive)
            refreshSources()
            return
        case .desktopLeft:
            SecureInputAccess.resetFocusHistory()
            policy.setDesktopActive(false)
        }
        resetPasswordContext()
        checkSoon()
    }

    @objc private func inputSourceChanged(_ notification: Notification) {
        checkSoon()
    }

    @objc private func enabledSourcesChanged(_ notification: Notification) {
        refreshSources()
    }

    @objc private func toggleApplication(_ sender: NSMenuItem) {
        setApplicationEnabled(!applicationEnabled)
    }

    @objc private func toggleLock(_ sender: NSMenuItem) {
        setLockEnabled(!policy.isEnabled)
    }

    private func resetCheck() {
        cancelCheck()
        if statusBlockingChecks == nil { display(.restoring) }
        checkSoon()
    }

    private func checkSoon() {
        if let status = statusBlockingChecks, !usesStandalonePasswordRestore {
            cancelCheck()
            display(status)
            return
        }
        scheduleCheck(after: LockPolicy.inputChangeDelay)
    }

    private func scheduleCheck(after delay: TimeInterval) {
        let due = ProcessInfo.processInfo.systemUptime + delay
        if let nextCheckAt, nextCheckAt <= due { return }

        cancelCheck()
        let timer = Timer(
            timeInterval: delay, target: self, selector: #selector(checkInputSource(_:)),
            userInfo: nil, repeats: false
        )
        checkTimer = timer
        nextCheckAt = due
        RunLoop.main.add(timer, forMode: .common)
    }

    private func cancelCheck() {
        checkTimer?.invalidate()
        checkTimer = nil
        nextCheckAt = nil
    }

    @objc private func checkInputSource(_ timer: Timer) {
        guard checkTimer === timer else { return }
        cancelCheck()
        if let status = statusBlockingChecks {
            if usesStandalonePasswordRestore {
                checkPasswordRestore(ordinaryStatus: status)
            } else {
                display(status)
            }
            return
        }
        guard let target = preferredSource else { return }

        let current = SystemInput.currentSource
        let secure = SecureInputAccess.selectionIsProtected(currentSource: current)
        let action = policy.action(
            at: ProcessInfo.processInfo.systemUptime,
            secureInput: secure,
            preferredIsCurrent: current.map { $0.id == target.id }
        )
        switch action {
        case .show(let status): display(status)
        case .recheck(let status, let delay):
            if self.status != status { display(status) }
            scheduleCheck(after: delay)
        case .restore:
            restoreInputSource(id: target.id)
        }
    }

    private func checkPasswordRestore(ordinaryStatus: LockStatus) {
        let source = SystemInput.currentSource
        let secure = SecureInputAccess.selectionIsProtected(currentSource: source)
        let context = passwordRestoreContext(source: source)
        switch passwordRestorePolicy.observe(secureInput: secure, current: context) {
        case .none:
            if status != ordinaryStatus { display(ordinaryStatus) }
            scheduleCheck(after: LockPolicy.idleCheckDelay)
        case .waitForSecureInputToEnd:
            display(.secureInput)
            scheduleCheck(after: LockPolicy.secureInputCheckDelay)
        case .restore(let sourceID):
            // An app or input source can change while macOS is queried.
            guard context == passwordRestoreContext(source: SystemInput.currentSource) else {
                passwordRestorePolicy.reset()
                checkSoon()
                return
            }
            switch SystemInput.selectSource(id: sourceID) {
            case .requested:
                display(ordinaryStatus)
                scheduleCheck(after: LockPolicy.selectionCheckDelay)
            case .alreadySelected:
                display(ordinaryStatus)
                scheduleCheck(after: LockPolicy.idleCheckDelay)
            case .secureInputStarted:
                display(.secureInput)
                scheduleCheck(after: LockPolicy.secureInputCheckDelay)
            case .rejected(let error):
                NSLog("恢复密码框前的输入法失败（OSStatus %d）", error)
                display(.selectionUnconfirmed)
            case .sourceMissing, .listUnavailable:
                display(.selectionUnconfirmed)
            }
        }
    }

    private func resetPasswordContext() {
        let source = usesStandalonePasswordRestore ? SystemInput.currentSource : nil
        if usesStandalonePasswordRestore && !SecureInputAccess.selectionIsProtected(currentSource: source) {
            passwordRestorePolicy.reset(ordinaryContext: passwordRestoreContext(source: source))
        } else {
            passwordRestorePolicy.reset()
        }
    }

    private func passwordRestoreContext(source: SelectedInputSource?) -> PasswordRestorePolicy.Context? {
        guard let source, let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return .init(appPID: app.processIdentifier, source: source)
    }

    private func restoreInputSource(id: String) {
        switch SystemInput.selectSource(id: id) {
        case .requested:
            display(.restoring)
        case .alreadySelected:
            policy.allowRetry()
            display(.locked)
            scheduleCheck(after: LockPolicy.idleCheckDelay)
            return
        case .rejected(let error):
            if status != .selectionUnconfirmed {
                NSLog("切换所选输入法失败（OSStatus %d）", error)
            }
            display(.selectionUnconfirmed)
        case .secureInputStarted:
            display(.secureInput)
        case .sourceMissing, .listUnavailable:
            sources = SystemInput.availableSources()
            if let blocked = statusBlockingChecks {
                display(blocked)
                return
            }
            display(.selectionUnconfirmed)
        }
        scheduleCheck(after: LockPolicy.selectionCheckDelay)
    }

    private func display(_ status: LockStatus) {
        self.status = status
        applicationToggleItem.state = applicationEnabled ? .on : .off
        toggleItem.title = policy.isEnabled ? "暂停锁定" : "启用锁定"
        toggleItem.isEnabled = policy.isEnabled || preferredSource != nil
        updateSettings()

        let (title, icon): (String, MenuBarIcon) = switch status {
        case .applicationDisabled: ("应用已停用", .idle)
        case .unconfigured where usesStandalonePasswordRestore, .paused where usesStandalonePasswordRestore:
            ("密码框恢复已开启", .idle)
        case .unconfigured: ("请选择首选输入法", .idle)
        case .sourcesUnavailable: ("暂时无法读取系统输入法", .attention)
        case .locked: ("已锁定首选输入法", .locked)
        case .paused: ("锁定已暂停", .idle)
        case .secureInput: (usesStandalonePasswordRestore ? "安全输入中" : "安全输入中，锁定暂缓", .idle)
        case .waitingForDesktop: ("等待返回桌面", .idle)
        case .restoring: ("正在切回所选输入法", .restoring)
        case .sourceMissing: ("所选输入法已停用", .attention)
        case .selectionUnconfirmed: ("暂时无法确认输入法已恢复", .attention)
        }

        statusRow.title = title
        guard let button = statusItem?.button, button.image?.accessibilityDescription != title else { return }
        button.image = icon.image(accessibilityDescription: title)
        button.setAccessibilityLabel(title)
    }
}
