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

    func testLaunchShowsTelevisionAndTabs() {
        let app = launch()
        let drawer = app.buttons["drawer.0"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 5), "the drawer is missing")
        XCTAssertTrue(drawer.isHittable, "the drawer is not hittable")
        XCTAssertTrue(app.windows.firstMatch.frame.contains(drawer.frame), "the drawer is clipped")
        XCTAssertTrue(app.buttons["control.knob"].exists)
        XCTAssertTrue(app.buttons["button.widgetSetup"].exists)
        for id in ["home.myTV", "home.friends", "home.settings", "home.decorate", "home.burnCD"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) missing")
        }
    }

    func testDrawerOpensItsSheetAndClosesWhenDismissed() {
        let app = launch()
        let drawer = app.buttons["drawer.0"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 5))
        drawer.tap()
        XCTAssertEqual(drawer.value as? String, "Open")
        let close = app.buttons["sheet.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the drawer sheet should appear")
        close.tap()
        let closed = NSPredicate(format: "value == 'Closed'")
        expectation(for: closed, evaluatedWith: drawer)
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

    /// Onboarding → account → a demo friend's note → reply. The closed
    /// drawer never says what is inside.
    func testOnboardingThenReadAndWriteNotes() {
        let app = launch(onboarding: true)
        signUp(app)

        let drawer = app.buttons["drawer.0"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 10))
        XCTAssertFalse(drawer.label.contains("note"), "the closed drawer must not reveal a waiting note: \(drawer.label)")
        XCTAssertFalse(app.staticTexts["home.hint"].label.lowercased().contains("waiting"), "no hint about surprises")
        drawer.tap()
        let letters = app.buttons["Letters"]
        XCTAssertTrue(letters.waitForExistence(timeout: 5))
        letters.tap()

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
        signUp(app)
        let drawer = app.buttons["drawer.0"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 10))
        drawer.tap()
        let giftsTab = app.buttons["Gifts"]
        XCTAssertTrue(giftsTab.waitForExistence(timeout: 5))
        giftsTab.tap()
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
        signUp(app)

        XCTAssertTrue(app.buttons["drawer.0"].waitForExistence(timeout: 10))
        pause(2.5)
        shot(app, "02-home")

        app.buttons["home.channel"].tap()
        let lyrics = app.buttons["Lyrics"]
        if lyrics.waitForExistence(timeout: 3) {
            shot(app, "03-channel-menu")
            lyrics.tap()
            pause(2)
            shot(app, "04-home-lyrics")
            app.buttons["home.channel"].tap()
            if app.buttons["Song"].waitForExistence(timeout: 3) { app.buttons["Song"].tap() }
        }
        pause(1)

        app.buttons["drawer.0"].tap()
        pause(0.15)
        shot(app, "05-drawer-opening")
        if app.buttons["sheet.close"].firstMatch.waitForExistence(timeout: 5) {
            pause(0.8)
            shot(app, "06-drawer")
            closeSheet(app)
        }
        pause(1)

        app.buttons["home.decorate"].tap()
        if app.buttons["studio.device.arcade"].waitForExistence(timeout: 5) {
            pause(0.8)
            shot(app, "07-decorate")
            app.swipeUp()
            pause(0.6)
            shot(app, "08-decorate-finish")
            closeSheet(app)
        }
        pause(0.8)

        // Every console on the home screen.
        for (i, device) in ["crt", "arcade", "handheld", "flip", "pager", "music", "studio", "glossy"].enumerated() {
            app.buttons["home.decorate"].tap()
            let tile = app.buttons["studio.device.\(device)"]
            guard tile.waitForExistence(timeout: 5) else { break }
            // Scroll the console row (swipe on a tile that is on screen).
            var tries = 0
            while !tile.isHittable && tries < 4 {
                let visible = ["glossy", "crt", "arcade", "handheld", "flip", "pager", "music", "studio"]
                    .map { app.buttons["studio.device.\($0)"] }.first { $0.isHittable }
                visible?.swipeLeft()
                tries += 1
            }
            tile.tap()
            closeSheet(app)
            pause(1.2)
            if device != "glossy" { shot(app, String(format: "%02d-home-%@", 9 + i, device)) }
        }

        app.buttons["home.friends"].tap()
        pause(1.5)
        shot(app, "17-friends")
        let together = app.buttons.matching(NSPredicate(format: "label == %@", "Listen together")).firstMatch
        if together.waitForExistence(timeout: 5) {
            together.tap()
            pause(1.5)
            shot(app, "18-listen-together")
            closeSheet(app)
        }
        app.buttons["home.settings"].tap()
        pause(1.2)
        shot(app, "19-settings")
        app.buttons["home.myTV"].tap()
    }

    /// Same Frequency (demo Alex listens 1.5 s behind you) and Mixtapes.
    func testCaptureSameFrequencyAndMixtapeScreenshots() {
        continueAfterFailure = true
        let app = launch(onboarding: true)
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 5))
        signUp(app)
        XCTAssertTrue(app.buttons["drawer.0"].waitForExistence(timeout: 10))

        // Confirmed only after several fresh readings, so give it time.
        let banner = app.descendants(matching: .any)["home.sameFrequencyBanner"]
        if banner.waitForExistence(timeout: 50) {
            shot(app, "20-same-frequency-banner")
        } else {
            XCTFail("Same Frequency with demo Alex should be confirmed within 50 s")
        }
        pause(5)
        shot(app, "21-home-same-frequency")
        let screen = app.descendants(matching: .any)["tv.screen"]
        XCTAssertTrue(screen.label.contains("Same frequency"), "the TV shows the indicator: \(screen.label)")
        XCTAssertFalse(screen.label.contains("Jam"), "never claims an official Spotify Jam")

        app.buttons["home.friends"].tap()
        pause(1.5)
        shot(app, "22-friends-same-frequency")
        let alex = app.buttons["friends.together.03"]
        if alex.waitForExistence(timeout: 5) {
            alex.tap()
            pause(1.5)
            shot(app, "23-listen-together-alex")
            closeSheet(app)
        }
        pause(1)

        app.buttons["home.settings"].tap()
        let sameFrequency = app.buttons["settings.sameFrequency"]
        if sameFrequency.waitForExistence(timeout: 5) {
            sameFrequency.tap()
            pause(1)
            shot(app, "24-settings-same-frequency")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        app.buttons["home.myTV"].tap()
        pause(1)

        app.buttons["drawer.0"].tap()
        let giftsTab = app.buttons["Gifts"]
        XCTAssertTrue(giftsTab.waitForExistence(timeout: 5))
        giftsTab.tap()
        let make = app.buttons["gifts.makeMixtape"]
        XCTAssertTrue(make.waitForExistence(timeout: 5))
        pause(0.8)
        shot(app, "25-gift-drawer-mixtape")
        let tape = app.buttons["gifts.mixtape.Jules"]
        if tape.waitForExistence(timeout: 5) {
            tape.tap()
            let unwrap = app.buttons["mixtape.unwrap"]
            if unwrap.waitForExistence(timeout: 5) {
                shot(app, "26-mixtape-wrapped")
                unwrap.tap()
                pause(1.5)
                shot(app, "27-mixtape-open")
                app.swipeUp()
                pause(0.8)
                shot(app, "28-mixtape-tracks")
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            pause(0.8)
        }

        make.tap()
        let title = app.textFields["mixtape.title"]
        if title.waitForExistence(timeout: 5) {
            title.tap()
            title.typeText("Songs for you\n")
            for id in ["mixtape.sticker.heart", "mixtape.sticker.cassette"] {
                let sticker = app.buttons[id]
                if sticker.exists { sticker.tap() }
            }
            pause(0.8)
            shot(app, "29-mixtape-compose")
            let add = app.buttons["mixtape.addSongs"]
            if !add.isHittable { app.swipeUp() }
            add.tap()
            let song = app.buttons["mixtape.song.demo-little-song"].firstMatch
            if song.waitForExistence(timeout: 5) {
                song.tap()
                app.buttons["mixtape.song.demo-static"].firstMatch.tap()
                pause(0.6)
                shot(app, "30-mixtape-songs")
                app.buttons["mixtape.pickerDone"].tap()
            }
            pause(0.8)
            app.swipeUp()
            pause(0.6)
            shot(app, "31-mixtape-compose-songs")
            let send = app.buttons["mixtape.send"]
            XCTAssertTrue(send.isEnabled, "title and songs are set, so it can be sent")
            send.tap()
            pause(2)
            shot(app, "32-mixtape-sent")
        }
    }

    /// The new lyric styles on the home TV: rolling, colour pop, neon, poster.
    func testCaptureLyricStyles() {
        continueAfterFailure = true
        let app = launch(onboarding: true)
        signUp(app)
        XCTAssertTrue(app.buttons["drawer.0"].waitForExistence(timeout: 10))
        let styles = [("Rolling lyrics", "60-lyrics-rolling"), ("Colour pop", "61-lyrics-colour-pop"),
                      ("Neon", "62-lyrics-neon"), ("Poster", "63-lyrics-poster")]
        app.buttons["home.settings"].tap()
        let lyricsRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Lyrics")).firstMatch
        XCTAssertTrue(lyricsRow.waitForExistence(timeout: 5))
        lyricsRow.tap()
        for (name, file) in styles {
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            var tries = 0
            while !button.isHittable && tries < 4 { app.swipeUp(); tries += 1 }
            XCTAssertTrue(button.exists, "\(name) style is listed")
            button.tap()
            pause(0.6)
            if file == "60-lyrics-rolling" { shot(app, "59-lyrics-styles") }
            app.buttons["home.myTV"].tap()
            pause(3)
            shot(app, file)
            app.buttons["home.settings"].tap()
            pause(0.6)
        }
    }

    /// Burn a CD: open the sealed demo CD from the drawer (case, letter,
    /// disc, TV, memories), then the shelf and the CD studio.
    func testCaptureCDScreenshots() {
        continueAfterFailure = true
        let app = launch(onboarding: true)
        signUp(app)
        XCTAssertTrue(app.buttons["drawer.0"].waitForExistence(timeout: 10))
        app.buttons["drawer.0"].tap()

        let sealed = app.buttons["shelf.cd.Alex"]
        XCTAssertTrue(sealed.waitForExistence(timeout: 5), "the demo CD waits on the shelf")
        pause(0.8)
        shot(app, "40-drawer-cds-sealed")
        sealed.tap()

        XCTAssertTrue(app.buttons["cd.openCaseButton"].waitForExistence(timeout: 5))
        pause(1.2)
        shot(app, "41-cd-case")
        app.buttons["cd.openCaseButton"].tap()
        XCTAssertTrue(app.buttons["cd.takeDisc"].waitForExistence(timeout: 5))
        pause(1)
        shot(app, "42-cd-open-case")
        if app.buttons["cd.openNote"].exists {
            app.buttons["cd.openNote"].tap()
            let close = app.buttons["cd.letterClose"]
            if close.waitForExistence(timeout: 5) {
                pause(0.8)
                shot(app, "43-cd-letter")
                close.tap()
                pause(0.6)
            }
        }
        app.buttons["cd.takeDisc"].tap()
        XCTAssertTrue(app.buttons["cd.insert"].waitForExistence(timeout: 5))
        pause(0.8)
        shot(app, "44-cd-disc")
        app.buttons["cd.insert"].tap()
        XCTAssertTrue(app.buttons["cd.playMemories"].waitForExistence(timeout: 5))
        pause(1)
        shot(app, "45-cd-in-tv")
        app.buttons["cd.playMemories"].tap()
        if app.buttons["memories.done"].waitForExistence(timeout: 5) {
            pause(2.5)
            shot(app, "46-memories-playing")
            app.buttons["memories.done"].tap()
            pause(0.6)
        }
        app.buttons["cd.keep"].tap()
        pause(1)
        shot(app, "47-shelf-after")
        closeSheet(app)
        pause(1)

        app.buttons["home.burnCD"].tap()
        XCTAssertTrue(app.buttons["cd.kind.memory"].waitForExistence(timeout: 5))
        pause(0.8)
        shot(app, "48-burn-choose-kind")
        app.buttons["cd.kind.memory"].tap()
        let title = app.textFields["cd.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("summer \u{2019}26")
        let memory = app.textFields["cd.memoryField"]
        if memory.waitForExistence(timeout: 3) {
            memory.tap()
            memory.typeText("the rooftop, the fireworks")
            app.buttons["cd.addMemory"].tap()
        }
        app.buttons["cd.finish.holographic"].tap()
        pause(0.8)
        shot(app, "49-burn-studio")
        app.buttons["cd.previewToggle"].buttons["Disc"].tap()
        pause(0.6)
        shot(app, "50-burn-disc")
        app.swipeUp()
        pause(0.6)
        shot(app, "51-burn-studio-more")
        if app.buttons["cd.preview"].isEnabled {
            app.buttons["cd.preview"].tap()
            pause(1.4)
            shot(app, "52-burn-preview")
            if app.buttons["cd.close"].waitForExistence(timeout: 3) { app.buttons["cd.close"].tap() }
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
