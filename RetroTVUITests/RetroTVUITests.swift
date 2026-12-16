import XCTest

/// End-to-end checks on the simulator. "-ui-testing" gives a clean, offline
/// app (temporary storage, on-device demo backend, no Spotify).
final class RetroTVUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(onboarding: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + (onboarding ? ["-show-onboarding"] : [])
        app.launch()
        return app
    }

    func testLaunchShowsTelevisionAndDrawers() {
        let app = launch()
        for i in 0..<4 {
            let drawer = app.buttons["drawer.\(i)"]
            XCTAssertTrue(drawer.waitForExistence(timeout: 5), "drawer \(i) missing")
            XCTAssertTrue(drawer.isHittable, "drawer \(i) not hittable")
            XCTAssertTrue(app.windows.firstMatch.frame.contains(drawer.frame), "drawer \(i) clipped")
        }
        XCTAssertTrue(app.buttons["control.power"].exists)
        XCTAssertTrue(app.buttons["control.knob"].exists)
        XCTAssertTrue(app.buttons["button.settings"].exists)
        XCTAssertTrue(app.buttons["button.widgetSetup"].exists)
    }

    func testDrawerOpensItsSheetAndClosesWhenDismissed() {
        let app = launch()
        let tl = app.buttons["drawer.0"]
        XCTAssertTrue(tl.waitForExistence(timeout: 5))
        tl.tap()
        XCTAssertEqual(tl.value as? String, "Open")
        let close = app.buttons["letters.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the letters drawer sheet should appear")
        close.tap()
        XCTAssertTrue(tl.waitForExistence(timeout: 5))
        let closed = NSPredicate(format: "value == 'Closed'")
        expectation(for: closed, evaluatedWith: tl)
        waitForExpectations(timeout: 5)

        let br = app.buttons["drawer.3"]
        br.tap()
        XCTAssertTrue(app.buttons["sheet.close"].waitForExistence(timeout: 5), "the background drawer sheet should appear")
        app.buttons["sheet.close"].firstMatch.tap()
        expectation(for: closed, evaluatedWith: br)
        waitForExpectations(timeout: 5)
    }

    func testWidgetSetupOpensAndCloses() {
        let app = launch()
        app.buttons["button.widgetSetup"].tap()
        XCTAssertTrue(app.buttons["setup.next"].waitForExistence(timeout: 5))
        app.buttons["setup.next"].tap()
        XCTAssertTrue(app.buttons["setup.pickScreenshot"].waitForExistence(timeout: 5))
        app.buttons["setup.close"].tap()
        XCTAssertTrue(app.buttons["drawer.0"].waitForExistence(timeout: 5))
    }

    /// Onboarding → account → a demo friend's note → reply.
    func testOnboardingThenReadAndWriteNotes() {
        let app = launch(onboarding: true)
        let start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        app.buttons["onboarding.permissionsContinue"].tap()
        let name = app.textFields["onboarding.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sam")
        app.buttons["onboarding.create"].tap()

        let drawer = app.buttons["drawer.0"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 10))
        XCTAssertTrue((drawer.label).contains("unread note"), "the welcome note should be waiting: \(drawer.label)")
        drawer.tap()

        let note = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "A note from Jules")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        let envelope = app.buttons["note.envelope"]
        if envelope.waitForExistence(timeout: 3) { envelope.tap() }
        XCTAssertTrue(app.buttons["note.save"].waitForExistence(timeout: 5))
        app.buttons["note.save"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let write = app.buttons["letters.write"]
        XCTAssertTrue(write.waitForExistence(timeout: 5))
        write.tap()
        let text = app.textViews["compose.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("Thanks for the note!")
        app.buttons["compose.send"].tap()
        XCTAssertTrue(app.buttons["letters.write"].waitForExistence(timeout: 5), "compose should close after sending")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sent")).firstMatch.waitForExistence(timeout: 5))
    }

    /// The demo friend Alex leaves a gift: unwrap it.
    func testUnwrapGift() {
        let app = launch(onboarding: true)
        app.buttons["onboarding.start"].tap()
        app.buttons["onboarding.permissionsContinue"].tap()
        let name = app.textFields["onboarding.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sam")
        app.buttons["onboarding.create"].tap()

        let drawer = app.buttons["drawer.1"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 10))
        drawer.tap()
        let gift = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "From Alex")).firstMatch
        XCTAssertTrue(gift.waitForExistence(timeout: 5))
        gift.tap()
        let unwrap = app.buttons["gift.unwrap"]
        XCTAssertTrue(unwrap.waitForExistence(timeout: 5))
        unwrap.tap()
        XCTAssertTrue(app.buttons["Put it on my TV"].waitForExistence(timeout: 5))
    }
}
