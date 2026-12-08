import AppKit
import ApplicationServices
import Carbon

@MainActor
enum SecureInputAccess {
    private struct FocusedElement: Equatable {
        let element: AXUIElement

        static func == (lhs: Self, rhs: Self) -> Bool {
            CFEqual(lhs.element, rhs.element)
        }
    }

    private typealias Focus = PasswordFocusPolicy<FocusedElement>.Focus

    private static let messagingTimeout: Float = 0.08
    private static let systemAX = AXUIElementCreateSystemWide()
    private static var focusPolicy = PasswordFocusPolicy<FocusedElement>()

    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        guard !accessibilityGranted else { return }
        // The SDK imports the legacy C key as a mutable global under Swift 6.
        let promptKey = "AXTrustedCheckOptionPrompt"
        _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        if !NSWorkspace.shared.open(url) {
            requestAccessibility()
        }
    }

    static func selectionIsProtected(currentSource: SelectedInputSource?) -> Bool {
        let systemSecure = IsSecureEventInputEnabled()
        guard accessibilityGranted else {
            resetFocusHistory()
            return systemSecure
        }
        guard let appPID = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return true }
        let focus = focusedInput(in: appPID)
        let secureNow = IsSecureEventInputEnabled()
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == appPID else { return true }
        let shouldDefer = focusPolicy.shouldDeferSelection(
            appPID: appPID, systemSecureInput: secureNow, source: currentSource, focus: focus
        ) { former in
            let previous = attribute(kAXFocusedAttribute, of: former.element, as: Bool.self)
            return previous.value == false || previous.status == .invalidUIElement
        }
        if shouldDefer { return true }
        if secureNow {
            return focusedInput(in: appPID) != focus
                || NSWorkspace.shared.frontmostApplication?.processIdentifier != appPID
        }
        return IsSecureEventInputEnabled()
    }

    static func resetFocusHistory() {
        focusPolicy.reset()
    }

    private static func focusedInput(in pid: pid_t) -> Focus {
        var focused: CFTypeRef?
        guard AXUIElementSetMessagingTimeout(systemAX, messagingTimeout) == .success,
              AXUIElementCopyAttributeValue(systemAX, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return .unknown }
        let element = focused as! AXUIElement

        var elementPID: pid_t = 0
        guard AXUIElementGetPid(element, &elementPID) == .success, elementPID == pid else { return .unknown }
        let subrole = attribute(kAXSubroleAttribute, of: element, as: String.self)
        let role = attribute(kAXRoleAttribute, of: element, as: String.self).value
        let isFocused = attribute(kAXFocusedAttribute, of: element, as: Bool.self).value == true
        let current = FocusedElement(element: element)
        if subrole.value == kAXSecureTextFieldSubrole || role == kAXSecureTextFieldSubrole {
            return .password(confirmed: isFocused ? current : nil)
        }
        guard isFocused, let role, role != kAXUnknownRole,
              subrole.value != nil || subrole.status == .noValue || subrole.status == .attributeUnsupported
        else { return .unknown }
        let takesText = role == kAXTextFieldRole || role == kAXTextAreaRole
        return .ordinary(current, takesText: takesText)
    }

    private static func attribute<Value>(
        _ name: String, of element: AXUIElement, as type: Value.Type
    ) -> (status: AXError, value: Value?) {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard status == .success else { return (status, nil) }
        return (status, value as? Value)
    }
}
