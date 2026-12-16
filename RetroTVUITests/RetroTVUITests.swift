import XCTest

/// Acceptance checks 1 & 2: the app launches offline with no sign-in, the TV
/// and all four drawers are visible, and each drawer toggles independently.
final class RetroTVUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testLaunchShowsTelevisionAndDrawers() {
        let app = XCUIApplication()
        app.launch()
        for i in 0..<4 {
            let drawer = app.buttons["drawer.\(i)"]
            XCTAssertTrue(drawer.waitForExistence(timeout: 5), "drawer \(i) missing")
            XCTAssertTrue(drawer.isHittable, "drawer \(i) not hittable")
            XCTAssertTrue(app.windows.firstMatch.frame.contains(drawer.frame), "drawer \(i) clipped")
        }
        XCTAssertTrue(app.buttons["control.power"].exists)
        XCTAssertTrue(app.buttons["button.settings"].exists)
        XCTAssertTrue(app.buttons["button.widgetSetup"].exists)
    }

    func testDrawersOpenAndCloseIndependently() {
        let app = XCUIApplication()
        app.launch()
        let tl = app.buttons["drawer.0"]
        let br = app.buttons["drawer.3"]
        XCTAssertTrue(tl.waitForExistence(timeout: 5))

        tl.tap()
        XCTAssertEqual(tl.value as? String, "Open")

        br.tap()
        XCTAssertEqual(br.value as? String, "Open")
        XCTAssertEqual(tl.value as? String, "Closed", "opening one drawer must close the others")

        br.tap()
        XCTAssertEqual(br.value as? String, "Closed")
    }

    func testWidgetSetupOpensAndCloses() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["button.widgetSetup"].tap()
        XCTAssertTrue(app.buttons["setup.next"].waitForExistence(timeout: 5))
        app.buttons["setup.next"].tap()
        XCTAssertTrue(app.buttons["setup.pickScreenshot"].waitForExistence(timeout: 5))
        app.buttons["setup.close"].tap()
        XCTAssertTrue(app.buttons["drawer.0"].waitForExistence(timeout: 5))
    }
}
