import XCTest

/// End-to-end checks on the simulator. "-ui-testing" gives a clean, offline
/// app (temporary storage, on-device demo backend, no Spotify).
final class RetroTVUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(onboarding: Bool = false, dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + (onboarding ? ["-show-onboarding"] : [])
            + (dark ? ["-ui-dark"] : [])
        app.launch()
        return app
    }

    private func signUp(_ app: XCUIApplication) {
        let start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        app.buttons["onboarding.permissionsContinue"].tap()
        let name = app.textFields["onboarding.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sam")
        app.buttons["onboarding.create"].tap()
    }

    // MARK: - Shell

    func testLaunchShowsFourTabsAndHome() {
        let app = launch()
        for id in ["tab.home", "tab.studio", "tab.friends", "tab.drops"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 8), "\(id) missing")
        }
        XCTAssertTrue(app.buttons["home.customize"].exists)
        XCTAssertTrue(app.buttons["home.checkDrop"].exists)
        XCTAssertTrue(app.otherElements["device.preview"].exists || app.images["device.preview"].exists
                      || app.descendants(matching: .any)["device.preview"].exists)
        // No old furniture.
        XCTAssertFalse(app.buttons["drawer.0"].exists, "drawers are gone in the redesign")
    }

    // MARK: - Drops

    /// Check Drop → found (sender, no contents yet) → Not now keeps it
    /// unopened → check again → Open → animation → contents, stickers kept once.
    func testCheckDropNotNowThenOpen() {
        let app = launch(onboarding: true)
        signUp(app)
        XCTAssertTrue(app.buttons["home.checkDrop"].waitForExistence(timeout: 10))
        app.buttons["home.checkDrop"].tap()

        XCTAssertTrue(app.descendants(matching: .any)["drop.found"].waitForExistence(timeout: 8), "a demo Drop should be found")
        XCTAssertFalse(app.descendants(matching: .any)["drop.message"].exists, "contents stay hidden until opened")
        app.buttons["drop.notNow"].tap()

        // It stays in Saved as not opened.
        XCTAssertTrue(app.buttons["drops.saved"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["drops.check"].tap()
        let accept = app.buttons["drop.accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 8))
        accept.tap()

        // The opening animation plays to the end by itself (tapping to skip it
        // raced with it finishing), then the contents appear.
        XCTAssertTrue(app.descendants(matching: .any)["drop.viewer"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.descendants(matching: .any)["drop.message"].waitForExistence(timeout: 3))
        app.buttons["drop.close"].tap()
    }

    func testCreateDropMessageOnly() {
        let app = launch(onboarding: true)
        signUp(app)
        XCTAssertTrue(app.buttons["tab.drops"].waitForExistence(timeout: 10))
        app.buttons["tab.drops"].tap()
        app.buttons["drops.create"].tap()
        let send = app.buttons["composer.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertFalse(send.isEnabled, "an empty Drop can't be sent")
        let message = app.textFields["composer.message"].exists ? app.textFields["composer.message"] : app.textViews["composer.message"]
        message.tap()
        message.typeText("hi from the simulator")
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertTrue(app.descendants(matching: .any)["composer.sent"].waitForExistence(timeout: 8))
    }

    // MARK: - Studio

    func testStudioChangesDeviceAndAddsSticker() {
        let app = launch()
        XCTAssertTrue(app.buttons["tab.studio"].waitForExistence(timeout: 8))
        app.buttons["tab.studio"].tap()
        let device = app.buttons["studio.device.arcade_pink"]
        XCTAssertTrue(device.waitForExistence(timeout: 5))
        device.tap()
        app.buttons["studio.section.stickers"].tap()
        let add = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "studio.addSticker.")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studio.sticker"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["studio.sticker.remove"].waitForExistence(timeout: 3))
        app.buttons["studio.sticker.remove"].tap()
    }

    func testLyricsStyleOpensTheOriginalStyles() {
        let app = launch()
        XCTAssertTrue(app.buttons["tab.studio"].waitForExistence(timeout: 8))
        app.buttons["tab.studio"].tap()
        app.buttons["studio.section.display"].tap()
        let lyrics = app.buttons["Lyrics"].firstMatch
        XCTAssertTrue(lyrics.waitForExistence(timeout: 5), "Lyrics is a screen style")
        lyrics.tap()
        XCTAssertTrue(app.descendants(matching: .any)["studio.lyricsScripts"].firstMatch.waitForExistence(timeout: 3),
                      "every script is previewed")
        let later = app.buttons["studio.lyricsOffset.later"]
        XCTAssertTrue(later.waitForExistence(timeout: 3), "lyrics timing control")
        later.tap(); later.tap()
        XCTAssertTrue(app.staticTexts["studio.lyricsOffset.value"].label.contains("+0.2"),
                      "offset shows +0.2 s, got \(app.staticTexts["studio.lyricsOffset.value"].label)")
        app.buttons["studio.lyricsOffset.reset"].tap()
        shot(app, "lyrics-languages")
        // A short drag so the Arabic and Hebrew samples are on screen.
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.66)))
        shot(app, "lyrics-languages-rtl")
        app.swipeUp()
        shot(app, "lyrics-languages-scrolled")
        app.swipeDown()
        let styles = app.buttons["studio.lyricStyles"]
        XCTAssertTrue(styles.waitForExistence(timeout: 3))
        styles.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Colour pop")).firstMatch.waitForExistence(timeout: 5), "original styles are back")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Rolling")).firstMatch.exists)
        shot(app, "lyrics-styles")
        app.buttons["lyricStyles.done"].tap()
    }

    func testSeamlessWidgetSetupOpensFromStudio() {
        let app = launch()
        XCTAssertTrue(app.buttons["tab.studio"].waitForExistence(timeout: 8))
        app.buttons["tab.studio"].tap()
        app.buttons["studio.preview.small"].tap()
        XCTAssertTrue(app.buttons["studio.blend"].waitForExistence(timeout: 3))
        app.buttons["studio.blend"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["blend.pick"].firstMatch.waitForExistence(timeout: 5))
        shot(app, "seamless-setup")
        app.buttons["blend.done"].tap()
    }

    // MARK: - Screenshots for review (attached to the test results)

    /// Walks every redesigned screen and attaches a screenshot of each.
    /// CI exports them from the result bundle as PNG artifacts.
    func testCaptureScreenshots() {
        continueAfterFailure = true
        let app = launch(onboarding: true)
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 5))
        shot(app, "01-welcome")
        signUp(app)
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 10))
        pause(2)
        shot(app, "02-home")

        // Studio: every section, then a few devices.
        app.buttons["tab.studio"].tap()
        pause(1)
        shot(app, "03-studio-device")
        for (i, section) in ["colors", "stickers", "display", "background", "type"].enumerated() {
            app.buttons["studio.section.\(section)"].tap()
            pause(0.6)
            if section == "stickers" {
                let add = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "studio.addSticker.")).firstMatch
                if add.waitForExistence(timeout: 3) { add.tap(); pause(0.4) }
                let second = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "studio.addSticker.")).element(boundBy: 30)
                if second.exists { second.tap(); pause(0.4) }
            }
            shot(app, String(format: "04-studio-%02d-%@", i, section))
        }
        app.buttons["studio.preview.small"].tap(); pause(0.6); shot(app, "05-studio-widget-small")
        app.buttons["studio.preview.medium"].tap(); pause(0.6); shot(app, "05-studio-widget-medium")
        app.buttons["studio.preview.device"].tap()
        app.buttons["studio.section.device"].tap()
        for id in DeviceIDs.all {
            let button = app.buttons["studio.device.\(id)"]
            if !button.exists { app.swipeUp() }
            guard button.waitForExistence(timeout: 2) else { continue }
            button.tap()
            pause(0.5)
            shot(app, "06-device-\(id)")
        }

        // Friends.
        app.buttons["tab.friends"].tap()
        pause(1.5)
        shot(app, "07-friends")

        // Drops: check, found, animation, reveal.
        app.buttons["tab.home"].tap()
        pause(0.5)
        app.buttons["home.checkDrop"].tap()
        pause(0.3)
        shot(app, "08-drop-checking")
        if app.descendants(matching: .any)["drop.found"].waitForExistence(timeout: 8) {
            shot(app, "09-drop-found")
            app.buttons["drop.accept"].tap()
            pause(0.5)
            shot(app, "10-drop-animation")
            pause(2)
            shot(app, "11-drop-revealed")
            app.swipeUp()
            pause(0.5)
            shot(app, "12-drop-revealed-scrolled")
            app.buttons["drop.close"].tap()
        }
        pause(0.5)
        shot(app, "13-drops-library")
        app.buttons["drops.create"].tap()
        pause(1)
        shot(app, "14-composer")
        app.swipeUp()
        pause(0.5)
        shot(app, "15-composer-scrolled")
        app.buttons["composer.cancel"].tap()
        pause(0.5)

        app.buttons["tab.home"].tap()
        app.buttons["home.settings"].tap()
        pause(1)
        shot(app, "16-settings")
    }

    func testCaptureDarkMode() {
        continueAfterFailure = true
        let app = launch(dark: true)
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 8))
        pause(1.5)
        shot(app, "20-dark-home")
        app.buttons["tab.studio"].tap()
        pause(1)
        shot(app, "21-dark-studio")
        app.buttons["tab.drops"].tap()
        pause(1)
        shot(app, "22-dark-drops")
    }

    private enum DeviceIDs {
        static let all = ["crt_silver", "crt_black", "pocket_heart_white", "pocket_pink", "arcade_pink", "pixel_arcade_white",
                          "arcade_metal", "mp3_classic", "dual_clear_cyan", "dual_clear_pink", "dual_red_navy", "cyber_clear",
                          "music_deck_silver", "terminal_black"]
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
}
