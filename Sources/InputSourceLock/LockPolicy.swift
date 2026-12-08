enum LockStatus: Equatable {
    case applicationDisabled
    case unconfigured
    case sourcesUnavailable
    case locked
    case paused
    case secureInput
    case waitingForDesktop
    case restoring
    case sourceMissing
    case selectionUnconfirmed
}

enum LockAction: Equatable {
    case show(LockStatus)
    case recheck(LockStatus, after: Double)
    case restore
}

struct LockPolicy {
    static let inputChangeDelay = 0.120
    static let selectionCheckDelay = 0.200
    static let secureInputCheckDelay = 0.250
    static let idleCheckDelay = 0.500

    private(set) var isEnabled: Bool
    private(set) var desktopIsActive: Bool
    private var lastAttempt: Double?

    init(desktopIsActive: Bool, isEnabled: Bool) {
        self.desktopIsActive = desktopIsActive
        self.isEnabled = isEnabled
    }

    var idleStatus: LockStatus? {
        if !isEnabled { return .paused }
        if !desktopIsActive { return .waitingForDesktop }
        return nil
    }

    mutating func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        allowRetry()
    }

    mutating func setDesktopActive(_ active: Bool) {
        desktopIsActive = active
        allowRetry()
    }

    mutating func allowRetry() {
        lastAttempt = nil
    }

    mutating func action(
        at uptime: Double,
        secureInput: Bool,
        preferredIsCurrent: Bool?
    ) -> LockAction {
        if let idleStatus { return .show(idleStatus) }

        if secureInput {
            allowRetry()
            return .recheck(.secureInput, after: Self.secureInputCheckDelay)
        }

        if preferredIsCurrent == true {
            allowRetry()
            return .recheck(.locked, after: Self.idleCheckDelay)
        }

        guard preferredIsCurrent == false else {
            return .recheck(.selectionUnconfirmed, after: Self.idleCheckDelay)
        }
        if let lastAttempt {
            let remaining = Self.idleCheckDelay - (uptime - lastAttempt)
            if remaining > 0 { return .recheck(.restoring, after: remaining) }
        }
        lastAttempt = uptime
        return .restore
    }
}
