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
        for i in 0..<3 {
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

        let br = app.buttons["drawer.2"]
        br.tap()
        XCTAssertTrue(app.buttons["sheet.close"].waitForExistence(timeout: 5), "the sticker drawer sheet should appear")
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

    // MARK: - Screenshots for review (attached to the test results)

    /// Walks through the main screens and attaches a screenshot of each.
    /// CI exports them from the result bundle as PNG artifacts.
    func testCaptureScreenshots() {
        continueAfterFailure = true
        let app = launch(onboarding: true)
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 5))
        shot(app, "01-welcome")
        app.buttons["onboarding.start"].tap()
        app.buttons["onboarding.permissionsContinue"].tap()
        let name = app.textFields["onboarding.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sam")
        app.buttons["onboarding.create"].tap()

        XCTAssertTrue(app.buttons["drawer.0"].waitForExistence(timeout: 10))
        pause(2.5)
        shot(app, "02-home")

        if app.buttons["Lyrics"].exists {
            app.buttons["Lyrics"].tap()
            pause(2)
            shot(app, "03-home-lyrics")
        }

        app.buttons["drawer.0"].tap()
        pause(0.2)
        shot(app, "04-drawer-opening")
        if app.buttons["letters.close"].waitForExistence(timeout: 5) {
            pause(0.6)
            shot(app, "05-letters")
            app.buttons["letters.close"].tap()
        }
        pause(1)

        app.buttons["home.shape"].tap()
        if app.buttons["studio.shape.cat"].waitForExistence(timeout: 5) {
            pause(0.8)
            shot(app, "06-customize")
            app.buttons["studio.shape.cat"].tap()
            pause(0.8)
            shot(app, "07-customize-kitty")
            app.swipeUp()
            pause(0.6)
            shot(app, "08-customize-finish")
            closeSheet(app)
        }
        pause(1)
        shot(app, "09-home-kitty")

        app.buttons["home.shape"].tap()
        if app.buttons["studio.shape.classic"].waitForExistence(timeout: 5) {
            app.buttons["studio.shape.classic"].tap()
            closeSheet(app)
        }
        pause(1)

        app.buttons["home.decor"].tap()
        if app.buttons["decor.lava_lamp"].waitForExistence(timeout: 5) {
            for id in ["decor.lava_lamp", "decor.plant", "decor.sleeping_cat", "decor.books"] { app.buttons[id].tap() }
            pause(0.8)
            shot(app, "10-decor")
            closeSheet(app)
        }
        pause(1)
        shot(app, "11-home-decorated")

        app.buttons["home.stickers"].tap()
        pause(1.2)
        shot(app, "12-stickers")
        closeSheet(app)
        pause(1)

        app.buttons["home.friends"].tap()
        pause(1.5)
        shot(app, "13-friends")
        let together = app.buttons.matching(NSPredicate(format: "label == %@", "Listen together")).firstMatch
        if together.waitForExistence(timeout: 5) {
            together.tap()
            pause(1.5)
            shot(app, "14-listen-together")
            app.swipeUp()
            pause(0.6)
            shot(app, "15-jam-invite")
        }
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func closeSheet(_ app: XCUIApplication) {
        let close = app.buttons["sheet.close"].firstMatch
        if close.waitForExistence(timeout: 3) { close.tap() } else { app.swipeDown() }
    }
}
