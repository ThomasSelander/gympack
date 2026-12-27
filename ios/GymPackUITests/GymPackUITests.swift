import XCTest

final class GymPackUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    private func launch(_ flag: String = "-home") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-gympack-fixture", flag, "-AppleLanguages", "(nb)", "-AppleLocale", "nb_NO"]
        app.launch()
        return app
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testNavigationAndWorkout() {
        let app = launch()
        XCTAssertTrue(app.buttons["Logg økt"].waitForExistence(timeout: 10))
        shot("Raketten")
        app.buttons["Logg økt"].tap()
        XCTAssertTrue(app.buttons["Lagre økt"].waitForExistence(timeout: 5))
        shot("Ny økt")
        app.buttons["Lagre økt"].tap()
        XCTAssertTrue(app.buttons["Lagre økt"].waitForNonExistence(timeout: 5))
        for title in ["Økter", "Middag", "Kropp", "Chat", "Raketten"] {
            app.tabBars.buttons[title].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[title == "Raketten" ? "GymPack" : title].waitForExistence(timeout: 5))
            shot(title)
        }
        app.buttons["Innstillinger"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Innstillinger"].waitForExistence(timeout: 5))
        shot("Innstillinger")
    }

    @MainActor
    func testValidation() {
        let app = launch("-login")
        XCTAssertTrue(app.buttons["Logg inn"].waitForExistence(timeout: 8))
        shot("Innlogging")
        app.buttons["Logg inn"].tap()
        XCTAssertTrue(
            app.staticTexts["Skriv en gyldig e-post og et passord med minst 8 tegn."].waitForExistence(timeout: 4))
    }
}
