import AppKit

@main
struct InputSourceLock {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = InputLockApp(defaults: .standard)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
