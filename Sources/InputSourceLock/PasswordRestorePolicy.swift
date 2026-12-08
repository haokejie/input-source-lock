struct PasswordRestorePolicy {
    struct Context: Equatable {
        let appPID: Int32
        let source: SelectedInputSource
    }

    enum Action: Equatable {
        case none
        case waitForSecureInputToEnd
        case restore(sourceID: String)
    }

    private enum SecureState {
        case watching(Context)
        case switched(before: Context, forcedSourceID: String)
        case ignored
    }

    private enum Phase {
        case ordinary(Context?)
        case secure(SecureState)
    }

    private var phase: Phase = .ordinary(nil)

    mutating func reset(ordinaryContext: Context? = nil) {
        phase = .ordinary(ordinaryContext)
    }

    mutating func observe(secureInput: Bool, current: Context?) -> Action {
        if secureInput {
            observeSecureInput(current)
            return .waitForSecureInputToEnd
        }

        let previous = phase
        phase = .ordinary(current)
        guard case .secure(.switched(let before, let forcedSourceID)) = previous,
              let current,
              current.appPID == before.appPID,
              current.source.id == forcedSourceID else {
            return .none
        }
        return .restore(sourceID: before.source.id)
    }

    private mutating func observeSecureInput(_ current: Context?) {
        switch phase {
        case .ordinary(let previous):
            phase = .secure(matchSwitch(from: previous, to: current))
        case .secure(.watching(let previous)):
            phase = .secure(matchSwitch(from: previous, to: current))
        case .secure(.switched(let before, let forcedSourceID)):
            // Treat any further source or app change as a new choice.
            if current?.appPID != before.appPID || current?.source.id != forcedSourceID {
                phase = .secure(.ignored)
            }
        case .secure(.ignored):
            break
        }
    }

    private func matchSwitch(from previous: Context?, to current: Context?) -> SecureState {
        guard let previous, let current, previous.appPID == current.appPID else {
            return .ignored
        }
        if previous.source.id == current.source.id {
            return .watching(previous)
        }
        guard current.source.isASCIILayout else { return .ignored }
        return .switched(before: previous, forcedSourceID: current.source.id)
    }
}
