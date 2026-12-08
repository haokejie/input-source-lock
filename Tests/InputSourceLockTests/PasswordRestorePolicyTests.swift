import XCTest
@testable import InputSourceLock

final class PasswordRestorePolicyTests: XCTestCase {
    private let original = SelectedInputSource(id: "original", isASCIILayout: false)
    private let abc = SelectedInputSource(id: "abc", isASCIILayout: true)
    private let other = SelectedInputSource(id: "other", isASCIILayout: true)

    private func context(_ source: SelectedInputSource, app: Int32 = 1) -> PasswordRestorePolicy.Context {
        .init(appPID: app, source: source)
    }

    func testRestoresPreviousSourceOnceAtEndOfSecureInput() {
        var policy = PasswordRestorePolicy()
        XCTAssertEqual(policy.observe(secureInput: false, current: context(original)), .none)
        XCTAssertEqual(policy.observe(secureInput: true, current: context(abc)), .waitForSecureInputToEnd)
        XCTAssertEqual(policy.observe(secureInput: false, current: context(abc)), .restore(sourceID: original.id))
        XCTAssertEqual(policy.observe(secureInput: false, current: context(abc)), .none)
    }

    func testCanObserveSecureInputBeforeTheASCIISwitch() {
        var policy = PasswordRestorePolicy()
        _ = policy.observe(secureInput: false, current: context(original))
        XCTAssertEqual(policy.observe(secureInput: true, current: context(original)), .waitForSecureInputToEnd)
        XCTAssertEqual(policy.observe(secureInput: true, current: context(abc)), .waitForSecureInputToEnd)
        XCTAssertEqual(policy.observe(secureInput: false, current: context(abc)), .restore(sourceID: original.id))
    }

    func testNormalSwitchesDoNotTriggerRecovery() {
        var policy = PasswordRestorePolicy()
        XCTAssertEqual(policy.observe(secureInput: false, current: context(original)), .none)
        XCTAssertEqual(policy.observe(secureInput: false, current: context(abc)), .none)
        _ = policy.observe(secureInput: true, current: context(abc))
        XCTAssertEqual(policy.observe(secureInput: false, current: context(abc)), .none)
    }

    func testAppChangeOrNewInputSourceCancelsRecovery() {
        for replacement in [context(abc, app: 2), context(other)] {
            var policy = PasswordRestorePolicy()
            _ = policy.observe(secureInput: false, current: context(original))
            _ = policy.observe(secureInput: true, current: context(abc))
            _ = policy.observe(secureInput: true, current: replacement)
            XCTAssertEqual(policy.observe(secureInput: false, current: context(abc)), .none)
        }
    }

    func testDoesNotRestoreOverAnAlreadyChangedSourceAtExit() {
        var policy = PasswordRestorePolicy()
        _ = policy.observe(secureInput: false, current: context(original))
        _ = policy.observe(secureInput: true, current: context(abc))
        XCTAssertEqual(policy.observe(secureInput: false, current: context(other)), .none)
    }

    func testResetCanCaptureTheSourceBeforeAnImmediateSecureSwitch() {
        var policy = PasswordRestorePolicy()
        policy.reset(ordinaryContext: context(original))
        XCTAssertEqual(policy.observe(secureInput: true, current: context(abc)), .waitForSecureInputToEnd)
        XCTAssertEqual(policy.observe(secureInput: false, current: context(abc)), .restore(sourceID: original.id))
    }

    func testResetCancelsRecoveryAndDiscardsThePreviousContext() {
        var policy = PasswordRestorePolicy()
        _ = policy.observe(secureInput: false, current: context(original))
        _ = policy.observe(secureInput: true, current: context(abc))
        policy.reset()
        XCTAssertEqual(policy.observe(secureInput: false, current: context(abc)), .none)
    }
}
