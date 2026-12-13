import XCTest
@testable import TinyBrain

@MainActor
final class ContinuousScreenPolicyTests: XCTestCase {
    func testLegacyOptInCannotStartContinuousCapture() {
        let suite = "tinybrain-screen-policy-\(UUID().uuidString)"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set(true, forKey: "screenMemoryEnabled")
        let controller = ScreenMemoryController(preferences: preferences)
        XCTAssertFalse(controller.enabled)
        XCTAssertFalse(preferences.bool(forKey: "continuousScreenCaptureEnabled"))
    }

    func testAllEligibleAppsRespectExplicitUserExclusions() {
        XCTAssertTrue(ScreenMemoryController.isAppAllowed("com.example.Editor", excludedBundleIDs: []))
        XCTAssertFalse(ScreenMemoryController.isAppAllowed("com.example.Editor", excludedBundleIDs: ["com.example.editor"]))
        XCTAssertFalse(ScreenMemoryController.isAppAllowed("", excludedBundleIDs: []))
    }
}
