struct PasswordFocusPolicy<Element: Equatable> {
    enum Focus: Equatable {
        case password(confirmed: Element?)
        case ordinary(Element, takesText: Bool)
        case unknown
    }

    private struct Observation {
        let appPID: Int32?
        let source: SelectedInputSource?
        let systemSecureInput: Bool
    }

    private struct PasswordField {
        let appPID: Int32
        let element: Element
    }

    private var previous: Observation?
    private var asciiSwitchApp: Int32?
    private var passwordField: PasswordField?

    mutating func reset() {
        self = Self()
    }

    mutating func shouldDeferSelection(
        appPID: Int32?,
        systemSecureInput: Bool,
        source: SelectedInputSource?,
        focus: Focus,
        passwordLostFocus: (Element) -> Bool
    ) -> Bool {
        defer { previous = Observation(appPID: appPID, source: source, systemSecureInput: systemSecureInput) }

        if case .password(let confirmed) = focus {
            passwordField = nil
            if let appPID, let confirmed {
                passwordField = PasswordField(appPID: appPID, element: confirmed)
            }
            asciiSwitchApp = nil
            return true
        }
        guard systemSecureInput else {
            asciiSwitchApp = nil
            passwordField = nil
            return false
        }
        guard let appPID else { return true }

        // The OS can require an ASCII layout for a field that exposes an ordinary AX role.
        if source?.isASCIILayout != true || asciiSwitchApp != appPID { asciiSwitchApp = nil }
        if let previous, let before = previous.source, let source,
           previous.appPID == appPID, source.isASCIILayout,
           before.id != source.id || (!previous.systemSecureInput && passwordField == nil) {
            asciiSwitchApp = appPID
        }
        if asciiSwitchApp == appPID {
            if case .ordinary(let element, takesText: true) = focus {
                passwordField = PasswordField(appPID: appPID, element: element)
                asciiSwitchApp = nil
            }
            return true
        }

        guard let passwordField, case .ordinary(let current, _) = focus else { return true }
        // An app in the background may still report its own field as focused.
        if passwordField.appPID != appPID { return false }
        return passwordField.element == current || !passwordLostFocus(passwordField.element)
    }
}
