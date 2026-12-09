import XCTest

final class SetupConsentUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-noteExportDestination", "off", "-obsidianVaultBookmark", ""]
        app.launch()
    }

    func testDownloadRequiresExplicitConfirmationAndCanBeDeclined() throws {
        let setupButton = app.buttons["Set Up Transcription"]
        XCTAssertTrue(setupButton.waitForExistence(timeout: 5))

        setupButton.tap()

        XCTAssertTrue(app.staticTexts["Download speech model?"].waitForExistence(timeout: 2))
        XCTAssertTrue(
            app.staticTexts.matching(
                NSPredicate(
                    format: "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@",
                    "0.5 GB",
                    "standard connection information",
                    "transcription happens locally on your iPhone"
                )
            ).firstMatch.exists
        )
        XCTAssertTrue(app.buttons["Not Now"].exists)
        XCTAssertTrue(app.buttons["Download 0.5 GB"].exists)
        keepScreenshot(named: "Download consent")

        app.buttons["Not Now"].tap()

        XCTAssertTrue(setupButton.waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Download speech model?"].exists)
        XCTAssertFalse(app.progressIndicators.firstMatch.exists)
    }

    func testSettingsAndAboutLinksAreAvailableFromNotesList() throws {
        let notesButton = app.buttons["Notes"]
        XCTAssertTrue(notesButton.waitForExistence(timeout: 5))
        notesButton.tap()

        let linksButton = app.buttons["Settings"]
        XCTAssertTrue(linksButton.waitForExistence(timeout: 2))
        linksButton.tap()

        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 2))
        let appPicker = app.buttons["taskExportApp"]
        XCTAssertTrue(appPicker.waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Destination"].exists)
        XCTAssertFalse(app.buttons["reminderExportList"].exists)
        appPicker.tap()
        XCTAssertTrue(app.buttons["Apple Reminders"].waitForExistence(timeout: 2))
        app.buttons["Things"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Destination")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["Get Things"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["Privacy Policy"].firstMatch.waitForExistence(timeout: 2))
        XCTAssertTrue(app.descendants(matching: .any)["Support"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["View Source"].firstMatch.exists)
        keepScreenshot(named: "Settings")
        appPicker.tap()
        app.buttons["Off"].tap()
        // Newer runtimes place the system back control in a separate toolbar.
        let backButton = app.descendants(matching: .any)["BackButton"].firstMatch
        XCTAssertTrue(backButton.waitForExistence(timeout: 2))
        backButton.tap()
        XCTAssertTrue(app.navigationBars["Notes"].waitForExistence(timeout: 2))
    }

    func testObsidianUsesTheDestinationPickerAndCancelsFolderSelection() {
        openSettings()
        let picker = app.buttons["taskExportApp"]
        let chooseFolder = app.buttons["Choose vault folder…"]
        XCTAssertFalse(chooseFolder.exists)

        picker.tap()
        app.buttons["Obsidian"].tap()
        XCTAssertTrue(chooseFolder.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Obsidian"))
        chooseFolder.tap()

        let pickerBar = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        XCTAssertTrue(pickerBar.waitForExistence(timeout: 35), app.debugDescription)
        let cancel = app.buttons["Cancel"].firstMatch
        // Files can reopen inside a folder, where the compact toolbar hides Cancel.
        if !cancel.exists {
            let recents = app.tabBars.buttons["Recents"].firstMatch
            XCTAssertTrue(recents.waitForExistence(timeout: 10), app.debugDescription)
            recents.tap()
        }
        XCTAssertTrue(cancel.waitForExistence(timeout: 35), pickerBar.debugDescription)
        cancel.tap()
        XCTAssertTrue(pickerBar.waitForNonExistence(timeout: 20))
        XCTAssertTrue(chooseFolder.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Obsidian"))
        keepScreenshot(named: "Obsidian destination setup")

        picker.tap()
        app.buttons["Things"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["Get Things"].firstMatch.exists)
        XCTAssertFalse(chooseFolder.exists)
    }

    func testConnectedVaultSurvivesDestinationSwitchAndCanBeDisconnected() {
        app.terminate()
        app.launchArguments = ["-teika-debug-vault", NSTemporaryDirectory()]
        app.launch()
        openSettings()

        let picker = app.buttons["taskExportApp"]
        let disconnect = app.buttons["Disconnect vault"]
        let changeVault = app.buttons["Choose another vault…"]
        XCTAssertTrue(picker.label.contains("Obsidian"))
        XCTAssertTrue(changeVault.exists)
        XCTAssertTrue(disconnect.exists)

        picker.tap()
        app.buttons["Things"].tap()
        XCTAssertFalse(disconnect.exists)
        picker.tap()
        app.buttons["Obsidian"].tap()
        XCTAssertTrue(disconnect.waitForExistence(timeout: 5))

        disconnect.tap()
        XCTAssertTrue(app.buttons["Choose vault folder…"].waitForExistence(timeout: 5))
        XCTAssertFalse(changeVault.exists)
        XCTAssertTrue(picker.label.contains("Obsidian"))
    }

    private func openSettings() {
        let notes = app.buttons["Notes"]
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.buttons["taskExportApp"].waitForExistence(timeout: 5))
    }

    func testAffirmativeActionStartsModelDownload() throws {
        let liveDownloadEnabled =
            Bundle(for: Self.self).object(forInfoDictionaryKey: "RUN_MODEL_DOWNLOAD_TEST") as? Bool
            ?? false
        guard liveDownloadEnabled else {
            throw XCTSkip("Pass RUN_MODEL_DOWNLOAD_TEST=YES to exercise the live 0.5 GB download.")
        }
        defer { app.terminate() }

        let setupButton = app.buttons["Set Up Transcription"]
        XCTAssertTrue(setupButton.waitForExistence(timeout: 5))
        setupButton.tap()

        let downloadButton = app.buttons["Download 0.5 GB"]
        XCTAssertTrue(downloadButton.waitForExistence(timeout: 2))
        downloadButton.tap()

        let downloadStatus = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Downloading model")
        ).firstMatch
        XCTAssertTrue(downloadStatus.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Start recording"].isEnabled)
    }

    private func keepScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
