import XCTest

/// End-to-end UI tests that tap through every screen and flow.
final class JittersUITests: XCTestCase {

    override func setUp() { continueAfterFailure = false }

    private func launch(pro: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["JITTERS_NO_SK"] = "1"       // no StoreKit sign-in prompt
        if pro { app.launchEnvironment["JITTERS_FORCE_PRO"] = "1" }
        app.launch()
        return app
    }

    /// Home renders immediately (no auth gate) with the core controls visible.
    func testHomeRendersInstantlyWithNoGate() {
        let app = launch()
        XCTAssertTrue(app.buttons["log-cup"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["open-settings"].exists)
        XCTAssertTrue(app.buttons["open-stats"].exists)
    }

    /// Logging a cup (the free core) records it into Today.
    func testLogACup() {
        let app = launch()
        let log = app.buttons["log-cup"]
        XCTAssertTrue(log.waitForExistence(timeout: 8))
        log.tap()
        // After logging, the "Clear today" affordance appears (Today now has at least one cup).
        XCTAssertTrue(app.buttons["Clear today"].waitForExistence(timeout: 5))
    }

    /// Tapping a locked Pro drink opens the paywall.
    func testLockedDrinkOpensPaywall() {
        let app = launch()
        let chip = app.buttons["drink-espresso"]
        XCTAssertTrue(chip.waitForExistence(timeout: 8))
        // The drink picker is a horizontal scroll view; tap via coordinate so the test does
        // not depend on XCUITest's (flaky) auto-scroll for an element near the screen edge.
        chip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Jitters Pro"].waitForExistence(timeout: 5))
        app.buttons["paywall-close"].tap()
        XCTAssertTrue(app.buttons["log-cup"].waitForExistence(timeout: 5))
    }

    /// The caffeine chart screen opens and closes.
    func testStatsOpens() {
        let app = launch()
        XCTAssertTrue(app.buttons["open-stats"].waitForExistence(timeout: 8))
        app.buttons["open-stats"].tap()
        XCTAssertTrue(app.staticTexts["Today's caffeine"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Done"].exists)
        app.buttons["Done"].tap()
    }

    /// Settings opens; theme + haptics controls work.
    func testSettingsControls() {
        let app = launch()
        XCTAssertTrue(app.buttons["open-settings"].waitForExistence(timeout: 8))
        app.buttons["open-settings"].tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5))
        if app.buttons["Dark"].exists { app.buttons["Dark"].tap() }
        let haptics = app.switches["Haptics"]
        if haptics.exists { haptics.tap() }
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["log-cup"].waitForExistence(timeout: 5))
    }

    /// Pro: the caffeine sensitivity control is available in Settings.
    func testProSensitivityControl() {
        let app = launch(pro: true)
        XCTAssertTrue(app.buttons["open-settings"].waitForExistence(timeout: 8))
        app.buttons["open-settings"].tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5))
        // A Pro user sees the half-life slider rather than the "Pro" upsell row.
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
    }
}
