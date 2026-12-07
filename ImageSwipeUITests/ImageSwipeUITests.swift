import XCTest

/// End-to-end checks for the swipe session.
final class ImageSwipeUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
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
    }

    func testSwipeThenDeleteRemovesPhotos() {
        let app = XCUIApplication()
        app.launch()

        let discard = app.buttons["discardButton"]
        XCTAssertTrue(discard.waitForExistence(timeout: 30), "The swipe deck never appeared")

        // Discard everything. Each swipe deletes right away, so iOS shows its
        // delete confirmation for each one — answer it as it appears.
        var steps = 0
        while discard.exists && steps < 200 {
            discard.tap()
            steps += 1
            _ = tapDeleteOnSystemAlert(timeout: 2)
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThan(steps, 0, "Nothing was swiped")

        // In case the last confirmation is still pending.
        _ = tapDeleteOnSystemAlert(timeout: 5)

        let restart = app.buttons["restartButton"].firstMatch
        XCTAssertTrue(restart.waitForExistence(timeout: 30), "The app never reached the summary screen")

        restart.tap()
        XCTAssertTrue(
            app.staticTexts["Nothing to show"].waitForExistence(timeout: 30),
            "The photo library was not actually emptied"
        )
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
            Thread.sleep(forTimeInterval: 0.2)
        }
        return false
    }
}
