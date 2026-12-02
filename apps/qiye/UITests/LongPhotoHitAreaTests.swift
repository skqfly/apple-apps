import XCTest

/// Runs against the real app with a deterministic, local-only portrait fixture.
/// See UITests/README.md for the launch argument and accessibility contract.
@MainActor
final class LongPhotoHitAreaTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication(bundleIdentifier: "top.mmddskq.qiye")
        app.launchArguments = [
            "--tab", "photos", "--uitest-long-photo",
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"
        ]
        app.launch()
    }

    override func tearDownWithError() throws {
        if let app {
            attachScreenshot("Final state")
            if testRun?.hasSucceeded == false {
                let hierarchy = XCTAttachment(string: app.debugDescription)
                hierarchy.name = "Accessibility hierarchy on failure"
                hierarchy.lifetime = .keepAlways
                add(hierarchy)
            }
            app.terminate()
        }
        app = nil
    }

    func testLongPortraitDraftDoesNotInterceptWebsiteSegmentTap() throws {
        let filterMenu = app.buttons["photo-filter-menu"].firstMatch
        XCTAssertTrue(filterMenu.waitForExistence(timeout: 10), "Photos toolbar filter menu must be exposed.")

        let activeFilterBar = app.descendants(matching: .any)["photo-active-filter-bar"].firstMatch
        XCTAssertTrue(activeFilterBar.waitForExistence(timeout: 5), "Fixture launches filtered to 未发表 so the active filter chip must be visible.")

        let draft = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR identifier BEGINSWITH %@",
            "photo-draft", "photo-draft-"
        )).firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 5), "--uitest-long-photo must inject a visible long portrait draft.")
        XCTAssertEqual(app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR identifier BEGINSWITH %@",
            "photo-draft", "photo-draft-"
        )).count, 1, "The fixture must contain exactly one draft, independent of stored user data.")

        XCTAssertTrue(waitForAbsence(draft.activityIndicators.firstMatch), "The long thumbnail must finish loading before testing its hit area.")
        XCTAssertFalse(app.staticTexts["无法读取本地照片"].exists, "A missing image would make the hit-area check meaningless.")

        // Positive control: prove that the same card really opens photo details,
        // and that the detail identifier can detect the accidental presentation.
        XCTAssertTrue(draft.isHittable)
        draft.tap()
        let detail = app.descendants(matching: .any).matching(identifier: "photo-detail-screen").firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "A card tap must open the real photo detail screen.")
        attachScreenshot("Long portrait detail — positive control")
        let closeButton = app.buttons["关闭"].firstMatch
        XCTAssertTrue(closeButton.waitForExistence(timeout: 5))
        closeButton.tap()
        XCTAssertTrue(waitForAbsence(detail), "Close must return to the draft grid.")
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        attachScreenshot("Before filter switch — long portrait draft")

        // Tap the physical center of the filter menu control above the grid;
        // an unclipped long portrait image must not steal the touch.
        XCTAssertTrue(filterMenu.isHittable)
        filterMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let publishedItem = menuOption(identifier: "content-status-published", title: "已发表")
        XCTAssertTrue(publishedItem.waitForExistence(timeout: 5), "Tapping the filter menu must open status options rather than photo details.")
        publishedItem.tap()
        XCTAssertFalse(detail.exists, "Switching to 已发表 must never present photo details.")
        XCTAssertTrue(waitForAbsence(draft), "The local draft must disappear when 已发表 is selected.")
        XCTAssertTrue(filterMenu.isHittable, "Filter controls must remain usable after the switch.")
        attachScreenshot("After filter switch — published selected")

        // Switching back to 未发表 proves the fixture was not deleted or lost.
        filterMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let unpublishedItem = menuOption(identifier: "content-status-unpublished", title: "未发表")
        XCTAssertTrue(unpublishedItem.waitForExistence(timeout: 5))
        unpublishedItem.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertFalse(detail.exists)

        // Also tap the physical center of the active-filter clear button sitting directly above the long portrait tile.
        let clearFilter = app.buttons["photo-clear-filter"].firstMatch
        XCTAssertTrue(clearFilter.waitForExistence(timeout: 5))
        XCTAssertTrue(clearFilter.isHittable)
        clearFilter.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(detail.exists, "Tapping clear-filter directly above the long portrait draft must never open photo details.")
        XCTAssertTrue(waitForAbsence(activeFilterBar), "Clearing the filter must return to the default 全部 photo wall with zero filter rows.")
        XCTAssertTrue(draft.waitForExistence(timeout: 5), "The local draft must remain visible in the 全部 wall.")
    }

    private func menuOption(identifier: String, title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@ OR label BEGINSWITH %@",
            identifier, title, "\(title)（"
        )).firstMatch
    }

    private func waitForAbsence(_ element: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: element
        )], timeout: 5) == .completed
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
