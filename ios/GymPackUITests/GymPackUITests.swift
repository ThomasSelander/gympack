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
        shot("Start")
        app.buttons["Logg økt"].tap()
        XCTAssertTrue(app.buttons["Lagre økt"].waitForExistence(timeout: 5))
        shot("Ny økt")
        app.buttons["Lagre økt"].tap()
        XCTAssertTrue(app.buttons["Lagre økt"].waitForNonExistence(timeout: 5))
        for title in ["Økter", "Middag", "Helse", "Chat", "Raketten"] {
            app.tabBars.buttons[title].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[title == "Raketten" ? "GymPack" : title].waitForExistence(timeout: 5))
            if title == "Chat" {
                let message = app.staticTexts["Klokka ti passer bra for meg."]
                XCTAssertTrue(message.waitForExistence(timeout: 5))
                XCTAssertTrue(message.isHittable)
            }
            shot(title)
        }
        app.buttons["Innstillinger"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Innstillinger"].waitForExistence(timeout: 5))
        shot("Innstillinger")
    }

    @MainActor
    func testChatStartsAtLatestMessage() {
        let app = launch("-chat")
        let last = app.staticTexts["Klokka ti passer bra for meg."]
        XCTAssertTrue(last.waitForExistence(timeout: 8))
        XCTAssertTrue(last.isHittable)
        shot("Siste melding")
    }

    @MainActor
    func testRaceAndForms() {
        let app = launch()
        app.buttons["race"].tap()
        XCTAssertTrue(app.navigationBars["Kappløpet"].waitForExistence(timeout: 5))
        shot("Kappløpet")
        app.buttons["Ferdig"].tap()
        app.tabBars.buttons["Middag"].tap()
        app.buttons["Del middag"].tap()
        XCTAssertTrue(app.buttons["Del med gruppa"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Del med gruppa"].isEnabled)
        shot("Del middag")
        app.buttons["Avbryt"].tap()
        app.tabBars.buttons["Helse"].tap()
        app.buttons["Ny måling"].tap()
        XCTAssertTrue(app.navigationBars["Ny måling"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["measurement-type"].exists)
        shot("Ny måling")
        app.buttons["Avbryt"].tap()
        app.buttons["Helseinnstillinger"].tap()
        XCTAssertTrue(app.navigationBars["Søvn og skritt"].waitForExistence(timeout: 5))
        shot("Helseinnstillinger")
    }

    @MainActor
    func testSelectedMeasurementSkipsTypeMenu() {
        let app = launch("-health")
        for title in ["Push-ups", "Vekt"] {
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            if !row.isHittable { app.swipeUp() }
            row.tap()
            XCTAssertTrue(app.textFields[title].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["measurement-type"].exists)
            shot(title)
            app.buttons["Avbryt"].tap()
        }
    }

    @MainActor
    func testAccountAccessBeforeMembership() {
        for flag in ["-join", "-profile"] {
            let app = launch(flag)
            let deletion = app.buttons["Slett konto"]
            XCTAssertTrue(deletion.waitForExistence(timeout: 8))
            shot(flag == "-join" ? "Gruppekode" : "Profil")
            if !deletion.isHittable { app.swipeUp() }
            deletion.tap()
            let submit = app.buttons["Slett kontoen min"]
            XCTAssertTrue(submit.waitForExistence(timeout: 5))
            XCTAssertFalse(submit.isEnabled)
            if flag == "-join" { shot("Slett konto") }
        }
    }

    @MainActor
    func testHealthAndGarmin() {
        let app = launch("-garmin")
        XCTAssertTrue(app.buttons["Hent fra Garmin"].waitForExistence(timeout: 10))
        shot("Garmin")
        app.tabBars.buttons["Helse"].tap()
        for title in ["Utvikling", "Rekorder", "Oversikt"] {
            let segment = app.segmentedControls.buttons[title]
            XCTAssertTrue(segment.waitForExistence(timeout: 5))
            segment.tap()
            XCTAssertTrue(segment.isSelected)
            shot(title + " helse")
        }
    }

    @MainActor
    func testChallengesAndSummary() {
        let app = launch()
        let link = app.buttons["challenges"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        if !link.isHittable { app.swipeUp() }
        link.tap()
        XCTAssertTrue(app.navigationBars["Høydepunkter"].waitForExistence(timeout: 5))
        for period in ["Uka", "Måneden", "Sesongen"] {
            app.segmentedControls.buttons[period].tap()
            XCTAssertTrue(app.buttons["Del som bilde"].waitForExistence(timeout: 5))
        }
        shot("Høydepunkter")
    }

    @MainActor
    func testStandingsAndRules() {
        let app = launch()
        XCTAssertTrue(app.buttons["Logg økt"].waitForExistence(timeout: 8))
        app.swipeUp()
        for (link, title) in [("Se utvikling", "Utvikling"), ("Slik får du poeng", "Poengregler")] {
            app.buttons[link].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            shot(title)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    @MainActor
    func testSeasonAndPrivacy() {
        let app = launch()
        let settings = app.navigationBars.buttons["Innstillinger"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        for (link, title) in [
            ("Sesong og regler", "Sesong og regler"), ("Inviter og administrer", "Gruppa"),
            ("Personvern", "Personvern")
        ] {
            XCTAssertTrue(app.navigationBars["Innstillinger"].waitForExistence(timeout: 5))
            app.buttons[link].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            shot(title)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    @MainActor
    func testValidation() {
        let app = launch("-login")
        XCTAssertTrue(app.buttons["Logg inn"].waitForExistence(timeout: 8))
        shot("Innlogging")
        app.buttons["Logg inn"].tap()
        XCTAssertTrue(
            app.staticTexts["Skriv en gyldig e-post og et passord med minst 8 tegn."].waitForExistence(timeout: 4))
        app.buttons["Har du en invitasjon? Lag bruker"].tap()
        XCTAssertTrue(app.buttons["Lag bruker"].waitForExistence(timeout: 4))
        shot("Registrering")
    }
}
