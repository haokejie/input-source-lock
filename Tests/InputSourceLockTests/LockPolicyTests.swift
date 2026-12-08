import XCTest
@testable import InputSourceLock

final class LockPolicyTests: XCTestCase {
    func testContinuesWatchingWhenTheSourceAlreadyMatches() {
        var policy = LockPolicy(desktopIsActive: true, isEnabled: true)
        XCTAssertEqual(
            policy.action(at: 0, secureInput: false, preferredIsCurrent: true),
            .recheck(.locked, after: LockPolicy.idleCheckDelay)
        )
        XCTAssertEqual(
            policy.action(at: 0.5, secureInput: true, preferredIsCurrent: true),
            .recheck(.secureInput, after: LockPolicy.secureInputCheckDelay)
        )
    }

    func testRechecksAtEndOfSecureInputWithoutSourceNotification() {
        var policy = LockPolicy(desktopIsActive: true, isEnabled: true)
        XCTAssertEqual(
            policy.action(at: 0, secureInput: true, preferredIsCurrent: false),
            .recheck(.secureInput, after: LockPolicy.secureInputCheckDelay)
        )
        XCTAssertEqual(policy.action(at: 0.25, secureInput: false, preferredIsCurrent: false), .restore)
    }

    func testPauseAndInactiveDesktopSuppressSelection() {
        var policy = LockPolicy(desktopIsActive: true, isEnabled: true)
        policy.setEnabled(false)
        XCTAssertEqual(policy.action(at: 0, secureInput: false, preferredIsCurrent: false), .show(.paused))
        policy.setDesktopActive(false)
        policy.setEnabled(true)
        XCTAssertEqual(
            policy.action(at: 0, secureInput: false, preferredIsCurrent: false),
            .show(.waitingForDesktop)
        )
        policy.setDesktopActive(true)
        XCTAssertEqual(policy.action(at: 0, secureInput: false, preferredIsCurrent: false), .restore)
    }

    func testUnconfirmedRecoveryRetriesAtABoundedRateUntilTheSourceMatches() {
        var policy = LockPolicy(desktopIsActive: true, isEnabled: true)
        for time in stride(from: 0.0, to: 3.0, by: 0.5) {
            XCTAssertEqual(policy.action(at: time, secureInput: false, preferredIsCurrent: false), .restore)
            XCTAssertEqual(
                policy.action(at: time + 0.25, secureInput: false, preferredIsCurrent: false),
                .recheck(.restoring, after: 0.25)
            )
        }
        XCTAssertEqual(
            policy.action(at: 3.0, secureInput: false, preferredIsCurrent: nil),
            .recheck(.selectionUnconfirmed, after: LockPolicy.idleCheckDelay)
        )
        XCTAssertEqual(
            policy.action(at: 3.5, secureInput: false, preferredIsCurrent: true),
            .recheck(.locked, after: LockPolicy.idleCheckDelay)
        )
    }

    func testAppActivationCanRetryWithoutWaitingForThePreviousApp() {
        var policy = LockPolicy(desktopIsActive: true, isEnabled: true)
        XCTAssertEqual(policy.action(at: 0, secureInput: false, preferredIsCurrent: false), .restore)
        policy.allowRetry()
        XCTAssertEqual(policy.action(at: 0.25, secureInput: false, preferredIsCurrent: false), .restore)
    }
}
