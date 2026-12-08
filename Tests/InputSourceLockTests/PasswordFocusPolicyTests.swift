import XCTest
@testable import InputSourceLock

final class PasswordFocusPolicyTests: XCTestCase {
    private let ime = SelectedInputSource(id: "IME", isASCIILayout: false)
    private let abc = SelectedInputSource(id: "ABC", isASCIILayout: true)
    private let browser: Int32 = 10
    private let editor: Int32 = 20

    func testSystemASCIISwitchIdentifiesAnUnmarkedPasswordField() {
        var policy = PasswordFocusPolicy<String>()
        XCTAssertFalse(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: false, source: ime, focus: .ordinary("Page", takesText: false)
        ) { _ in false })
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .ordinary("Password", takesText: true)
        ) { _ in false })
        XCTAssertFalse(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .ordinary("Page", takesText: false)
        ) { $0 == "Password" })
    }

    func testRetainsASCIISwitchUntilTheNewFieldAppearsInAccessibility() {
        var policy = PasswordFocusPolicy<String>()
        _ = policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: false, source: ime, focus: .ordinary("Page", takesText: false)
        ) { _ in false }
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .unknown
        ) { _ in false })
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .ordinary("Password", takesText: true)
        ) { _ in false })
        XCTAssertFalse(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .ordinary("Account", takesText: true)
        ) { $0 == "Password" })
    }

    func testAnotherAppReceivesFocusWhileTheBackgroundFieldStillReportsFocus() {
        var policy = PasswordFocusPolicy<String>()
        _ = policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .password(confirmed: "Password")
        ) { _ in false }
        XCTAssertFalse(policy.shouldDeferSelection(
            appPID: editor, systemSecureInput: true, source: abc, focus: .ordinary("Editor", takesText: true)
        ) { _ in XCTFail("The old app's focus is not system focus"); return false })
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .password(confirmed: "Password")
        ) { _ in false })
    }

    func testUnknownFocusAndTheSameFieldRemainProtected() {
        var policy = PasswordFocusPolicy<String>()
        _ = policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .password(confirmed: "Password")
        ) { _ in false }
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .ordinary("Password", takesText: true)
        ) { _ in true })
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: editor, systemSecureInput: true, source: abc, focus: .unknown
        ) { _ in true })
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: abc, focus: .ordinary("Page", takesText: false)
        ) { _ in false })
    }

    func testProtectsPasswordEvenWhenTheSystemReportsThePreferredSource() {
        var policy = PasswordFocusPolicy<String>()
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: false, source: ime, focus: .password(confirmed: "Password")
        ) { _ in false })
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: browser, systemSecureInput: true, source: ime, focus: .unknown
        ) { _ in false })
    }

    func testSecureInputAlreadyOnAtStartupRequiresEvidenceOfAPasswordField() {
        var policy = PasswordFocusPolicy<String>()
        XCTAssertTrue(policy.shouldDeferSelection(
            appPID: editor, systemSecureInput: true, source: abc, focus: .ordinary("Editor", takesText: true)
        ) { _ in true })
        XCTAssertFalse(policy.shouldDeferSelection(
            appPID: editor, systemSecureInput: false, source: abc, focus: .ordinary("Editor", takesText: true)
        ) { _ in true })
    }
}
