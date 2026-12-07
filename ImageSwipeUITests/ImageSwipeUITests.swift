import XCTest

/// End-to-end check: the app loads the library, lets the user swipe, asks iOS to
/// delete the discarded photos, and ends up with an empty library.
final class ImageSwipeUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testSwipeThenDeleteRemovesPhotos() {
        let app = XCUIApplication()
        app.launch()

        let discard = app.buttons["discardButton"]
        let keep = app.buttons["keepButton"]
        XCTAssertTrue(discard.waitForExistence(timeout: 30), "The swipe deck never appeared")

        // Go through the whole deck, discarding everything.
        var steps = 0
        while !app.buttons["deleteButton"].firstMatch.exists && steps < 120 {
            if discard.exists {
                discard.tap()
            } else if keep.exists {
                keep.tap()
            } else {
                break
            }
            steps += 1
            Thread.sleep(forTimeInterval: 0.3)
        }

        let deleteButton = app.buttons["deleteButton"].firstMatch
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 10), "The summary screen never appeared")
        deleteButton.tap()

        // iOS asks "Allow “ImageSwipe” to delete N photos?" — tap the Delete button.
        XCTAssertTrue(tapDeleteOnSystemAlert(timeout: 20), "No delete confirmation appeared")

        let restart = app.buttons["restartButton"].firstMatch
        XCTAssertTrue(restart.waitForExistence(timeout: 30), "The app never reached the done screen")
        XCTAssertTrue(app.staticTexts["Library cleaned"].exists, "Expected the deletion confirmation")

        // The library should now be empty — this proves the photos were really deleted.
        restart.tap()
        XCTAssertTrue(
            app.staticTexts["Nothing to show"].waitForExistence(timeout: 30),
            "The photo library was not actually emptied"
        )
    }

    /// Runs first (name order) so the video is still in the library before the
    /// destructive delete test below empties it.
    func testAVideoPlayback() {
        let app = XCUIApplication()
        app.launch()

        let filter = app.buttons["filterMenu"]
        XCTAssertTrue(filter.waitForExistence(timeout: 30), "The deck never appeared")
        filter.tap()

        let videosOnly = app.buttons["Videos only"]
        XCTAssertTrue(videosOnly.waitForExistence(timeout: 10), "No “Videos only” option")
        videosOnly.tap()

        let mute = app.buttons["muteButton"]
        XCTAssertTrue(mute.waitForExistence(timeout: 30), "No video player appeared for a video asset")

        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "video-card"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tapDeleteOnSystemAlert(timeout: TimeInterval) -> Bool {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let alert = springboard.alerts.firstMatch
            if alert.exists {
                for label in ["Delete", "Allow"] {
                    let button = alert.buttons[label]
                    if button.exists {
                        button.tap()
                        return true
                    }
                }
                for button in alert.buttons.allElementsBoundByIndex {
                    let label = button.label
                    if label.contains("Delete") || (label.contains("Allow") && !label.contains("Don’t") && !label.contains("Don't")) {
                        button.tap()
                        return true
                    }
                }
            }
            Thread.sleep(forTimeInterval: 0.4)
        }
        return false
    }
}
