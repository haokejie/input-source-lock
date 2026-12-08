import Carbon
import CoreGraphics
import Foundation

struct InputSource: Equatable {
    let id: String
    let name: String
}

struct SelectedInputSource: Equatable {
    let id: String
    let isASCIILayout: Bool
}

enum SystemInput {
    static let selectionChanged = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
    static let enabledSourcesChanged = Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String)

    enum SelectionResult {
        case requested
        case alreadySelected
        case secureInputStarted
        case sourceMissing
        case listUnavailable
        case rejected(OSStatus)
    }

    static var desktopIsActive: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session[kCGSessionOnConsoleKey as String] as? Bool == true
    }

    static var currentSource: SelectedInputSource? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let id = stringProperty(kTISPropertyInputSourceID, of: source),
              let type = stringProperty(kTISPropertyInputSourceType, of: source),
              let asciiProperty = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsASCIICapable) else {
            return nil
        }
        let asciiCapable = CFBooleanGetValue(
            Unmanaged<CFBoolean>.fromOpaque(asciiProperty).takeUnretainedValue()
        )
        return SelectedInputSource(
            id: id,
            isASCIILayout: type == kTISTypeKeyboardLayout as String && asciiCapable
        )
    }

    static func availableSources() -> [InputSource]? {
        guard let sources = selectableKeyboardSources() else { return nil }
        var seenIDs = Set<String>()
        return sources.compactMap { source -> InputSource? in
            guard let id = stringProperty(kTISPropertyInputSourceID, of: source),
                  let name = stringProperty(kTISPropertyLocalizedName, of: source),
                  seenIDs.insert(id).inserted else { return nil }
            return InputSource(id: id, name: name)
        }.sorted { first, second in
            let order = first.name.localizedStandardCompare(second.name)
            if order == .orderedSame { return first.id < second.id }
            return order == .orderedAscending
        }
    }

    @MainActor
    static func selectSource(id: String) -> SelectionResult {
        guard let sources = selectableKeyboardSources() else { return .listUnavailable }
        guard let target = sources.first(where: { stringProperty(kTISPropertyInputSourceID, of: $0) == id }) else {
            return .sourceMissing
        }
        if SecureInputAccess.selectionIsProtected(currentSource: currentSource) {
            return .secureInputStarted
        }
        if let selected = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
           stringProperty(kTISPropertyInputSourceID, of: selected) == id {
            return .alreadySelected
        }
        let status = TISSelectInputSource(target)
        return status == noErr ? .requested : .rejected(status)
    }

    private static func selectableKeyboardSources() -> [TISInputSource]? {
        let filter: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsSelectCapable as String: true,
        ]
        return TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource]
    }

    private static func stringProperty(_ key: CFString, of source: TISInputSource) -> String? {
        guard let property = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(property).takeUnretainedValue() as String
    }
}
