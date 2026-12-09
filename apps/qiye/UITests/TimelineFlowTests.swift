import XCTest

@MainActor
final class TimelineFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication(bundleIdentifier: "top.mmddskq.qiye")
        app.launchArguments = ["--tab", "talks", "--uitest-content", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
    }

    override func tearDownWithError() throws {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "Timeline final"
        image.lifetime = .keepAlways
        add(image)
        if testRun?.hasSucceeded == false {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }
        app.terminate()
        app = nil
    }

    func testSixGridAndNativeViewerDismiss() {
        let row = app.descendants(matching: .any)["talk-row-fixture-six"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let buttons = row.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "talk-image-"))
        XCTAssertEqual(buttons.count, 6)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Six images in three columns"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        buttons.element(boundBy: 0).tap()
        let viewer = app.descendants(matching: .any)["media-viewer"].firstMatch
        XCTAssertTrue(viewer.waitForExistence(timeout: 5), "An image must open inside the app")
        XCTAssertEqual(app.state, .runningForeground)
        let close = app.buttons["media-viewer-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertEqual(close.frame.width, 48, accuracy: 0.5)
        XCTAssertEqual(close.frame.height, 48, accuracy: 0.5)

        let nextPage = app.staticTexts["2 / 6"]
        let pageStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.5))
        let pageEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
        pageStart.press(forDuration: 0.05, thenDragTo: pageEnd)
        XCTAssertTrue(nextPage.waitForExistence(timeout: 5))
        XCTAssertEqual(nextPage.frame.midX, app.frame.midX, accuracy: 2)

        dragViewerDown()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: viewer)], timeout: 5) == .completed)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    func testUnpublishDeleteAndRestore() {
        let row = app.descendants(matching: .any)["talk-row-fixture-six"].firstMatch
        let badge = app.descendants(matching: .any)["talk-status-badge-fixture-six"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertTrue(badge.label.contains("已发表"))
        XCTAssertFalse(app.buttons["talk-actions-fixture-six"].exists, "Card header ellipsis button must be removed.")

        triggerRowAction(swipeTitle: "下架", contextTitle: "下架到未发表", on: row, fallbackAnchor: badge)
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertTrue(badge.label.contains("未发表"))

        let filterMenu = app.buttons["talk-filter-menu"].firstMatch
        XCTAssertTrue(filterMenu.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["talk-filter-clear"].exists, "Default view must show zero filter rows.")

        filterMenu.tap()
        let published = talkFilterOption(identifier: "talk-filter-published", title: "已发表")
        XCTAssertTrue(published.waitForExistence(timeout: 5))
        published.tap()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: badge
        )], timeout: 5) == .completed)
        XCTAssertTrue(app.buttons["talk-filter-clear"].waitForExistence(timeout: 5))

        filterMenu.tap()
        let unpublished = talkFilterOption(identifier: "talk-filter-unpublished", title: "未发表")
        XCTAssertTrue(unpublished.waitForExistence(timeout: 5))
        unpublished.tap()
        XCTAssertTrue(badge.waitForExistence(timeout: 5))

        app.buttons["talk-filter-clear"].tap()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.buttons["talk-filter-clear"]
        )], timeout: 5) == .completed)

        XCTAssertTrue(row.waitForExistence(timeout: 5))
        triggerRowAction(swipeTitle: "删除", contextTitle: "移到回收站", on: row, fallbackAnchor: badge)
        let confirmTrash = app.alerts.buttons["移到回收站"].firstMatch
        if confirmTrash.waitForExistence(timeout: 5) {
            confirmTrash.tap()
        } else {
            let fallbackTrash = app.buttons["移到回收站"].firstMatch
            XCTAssertTrue(fallbackTrash.waitForExistence(timeout: 5))
            fallbackTrash.tap()
        }
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: badge
        )], timeout: 5) == .completed)
        XCTAssertFalse(app.buttons["talk-filter-deleted"].exists)

        app.tabBars.buttons["首页"].tap()
        let accountButton = app.buttons["home-account-button"]
        XCTAssertTrue(accountButton.waitForExistence(timeout: 5))
        accountButton.tap()
        XCTAssertTrue(app.navigationBars["个人中心"].waitForExistence(timeout: 5))
        app.staticTexts["回收站"].tap()
        XCTAssertTrue(app.navigationBars["回收站"].waitForExistence(timeout: 5))
        let restore = app.buttons["恢复"].firstMatch
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.tap()
        app.navigationBars["回收站"].buttons.element(boundBy: 0).tap()
        app.buttons["完成"].tap()
        app.tabBars.buttons["说说"].tap()
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertTrue(badge.label.contains("未发表"))
    }

    private func talkFilterOption(identifier: String, title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@ OR label BEGINSWITH %@",
            identifier, title, "\(title)（"
        )).firstMatch
    }

    private func triggerRowAction(swipeTitle: String, contextTitle: String, on row: XCUIElement, fallbackAnchor: XCUIElement) {
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.08))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.08))
        start.press(forDuration: 0.05, thenDragTo: end)
        let swipeButton = app.buttons[swipeTitle].firstMatch
        if swipeButton.waitForExistence(timeout: 3) {
            swipeButton.tap()
            return
        }
        fallbackAnchor.press(forDuration: 1.0)
        let contextButton = app.buttons[contextTitle].firstMatch
        XCTAssertTrue(contextButton.waitForExistence(timeout: 5), "Expected swipe action '\(swipeTitle)' or context menu action '\(contextTitle)'.")
        contextButton.tap()
    }

    func testNineGridHasThreeRows() {
        app.terminate()
        app.launchArguments += ["--nine-first"]
        app.launch()
        let row = app.descendants(matching: .any)["talk-row-fixture-nine"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let images = row.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "talk-image-"))
        XCTAssertEqual(images.count, 9)
        XCTAssertEqual(images.element(boundBy: 0).frame.minY, images.element(boundBy: 2).frame.minY, accuracy: 2)
        XCTAssertGreaterThan(images.element(boundBy: 3).frame.minY, images.element(boundBy: 0).frame.minY)
        XCTAssertGreaterThan(images.element(boundBy: 6).frame.minY, images.element(boundBy: 3).frame.minY)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Nine images in three rows"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testSignedOutShowsEmptyGate() {
        app.terminate()
        app.launchArguments = ["--tab", "home", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let loginButton = app.buttons["signed-out-login-button"].firstMatch
        XCTAssertTrue(loginButton.waitForExistence(timeout: 10), "Unauthenticated launch must display the signed-out login gate.")
        XCTAssertFalse(app.buttons["home-quick-talk"].exists, "Signed-out Home must hide quick create and repository content.")
        XCTAssertFalse(app.buttons["home-latest-blog"].exists, "Signed-out Home must not render bundled blog content.")
        capture("Signed out gate")
    }

    func testCollectionNavigationWalkthrough() {
        app.terminate()
        app.launchArguments = ["--tab", "home", "--uitest-signed-in", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.buttons["home-quick-talk"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["home-studio-button"].exists)
        capture("Home")

        app.buttons["home-studio-button"].tap()
        XCTAssertTrue(app.navigationBars["发布工作台"].waitForExistence(timeout: 5))
        capture("Publishing studio")
        app.buttons["关闭"].firstMatch.tap()

        app.tabBars.buttons["博客"].tap()
        let article = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "article-")).firstMatch
        XCTAssertTrue(article.waitForExistence(timeout: 10))
        capture("Article collection")
        article.tap()
        XCTAssertTrue(app.navigationBars["博客"].waitForExistence(timeout: 5))
        capture("Article reader")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.tabBars.buttons["图片"].tap()
        let photos = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "photo-tile-"))
        let photo = photos.firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        capture("Photo collection")
        let selectedPhoto = app.buttons[photo.identifier]
        app.buttons["photo-select-button"].tap()
        selectedPhoto.tap()
        let initialHeight = selectedPhoto.frame.midY
        // Start the scroll on the page margin so the synthesized drag cannot land on
        // another tile; the check is that selection mode still scrolls.
        let marginStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.8))
        let marginEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.35))
        marginStart.press(forDuration: 0.05, thenDragTo: marginEnd)
        XCTAssertTrue(app.navigationBars["已选 1 张"].exists, "Vertical scrolling must preserve the selection")
        XCTAssertTrue(!selectedPhoto.isHittable || selectedPhoto.frame.midY < initialHeight - 30,
                      "Selection mode must allow vertical scrolling")
        app.buttons["取消选择"].tap()
        app.swipeDown()
        XCTAssertTrue(photo.isHittable)
        let nextThumbnail = app.buttons[photos.element(boundBy: 1).identifier]
        photo.tap()
        let close = app.buttons["关闭"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        let counter = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+ / [0-9]+$")).firstMatch
        XCTAssertTrue(counter.waitForExistence(timeout: 5), "The viewer must show its position in the collection")
        XCTAssertFalse(counter.label.hasSuffix(" / 1"), "The first photo must open with the complete collection for browsing")
        XCTAssertEqual(counter.frame.midX, app.frame.midX, accuracy: 2)
        let initialPage = counter.label
        let pageStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.5))
        let pageEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
        pageStart.press(forDuration: 0.05, thenDragTo: pageEnd)
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label != %@", initialPage), object: counter
        )], timeout: 5) == .completed, "The gallery must page before dismissal")
        capture("Photo viewer")
        dragViewerDown()
        XCTAssertTrue(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)], timeout: 5) == .completed)
        XCTAssertTrue(nextThumbnail.waitForExistence(timeout: 5))
        XCTAssertTrue(nextThumbnail.isHittable, "The current photo's thumbnail must be visible after closing")

        app.tabBars.buttons["首页"].tap()
        let projects = app.buttons["collection-projects"]
        scrollToHittable(projects)
        XCTAssertTrue(projects.waitForExistence(timeout: 5))
        projects.tap()
        XCTAssertTrue(app.descendants(matching: .any)["directory-projects"].firstMatch.waitForExistence(timeout: 5))
        capture("Projects")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let friends = app.buttons["collection-friends"]
        scrollToHittable(friends)
        XCTAssertTrue(friends.waitForExistence(timeout: 5))
        friends.tap()
        XCTAssertTrue(app.descendants(matching: .any)["directory-friends"].firstMatch.waitForExistence(timeout: 5))
        capture("Friends")
    }

    func testTalkSwipeSeparatesPinAndEditing() {
        let row = app.descendants(matching: .any)["talk-row-fixture-six"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))

        row.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.10))
            .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.10)))
        let pin = app.buttons["置顶"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["编辑"].exists)
        pin.tap()

        row.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.10))
            .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.10)))
        let unpin = app.buttons["取消置顶"].firstMatch
        XCTAssertTrue(unpin.waitForExistence(timeout: 5))
        unpin.tap()

        row.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.10))
            .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.10)))
        XCTAssertTrue(app.buttons["编辑"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["置顶"].exists)
    }

    func testBlogEditorToolbarStaysInPlace() {
        app.tabBars.buttons["首页"].tap()
        let heading = app.staticTexts["栖页"].firstMatch
        let profile = app.buttons["home-account-button"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        XCTAssertTrue(heading.exists)
        XCTAssertLessThan(heading.frame.midX, app.frame.midX)
        XCTAssertGreaterThan(profile.frame.midX, app.frame.midX)

        let compose = app.buttons["home-quick-blog"]
        scrollToHittable(compose)
        XCTAssertTrue(compose.isHittable)
        compose.tap()

        let body = app.textViews["blog-editor-body"]
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        let editorHeading = app.navigationBars.staticTexts["app-nav-heading"].firstMatch
        let cancelButton = app.navigationBars.buttons["取消"].firstMatch
        XCTAssertTrue(editorHeading.exists)
        XCTAssertEqual(editorHeading.label, "写文章")
        XCTAssertTrue(cancelButton.exists)
        XCTAssertGreaterThan(editorHeading.frame.width, 45, "3-character leading title must not be truncated")
        XCTAssertGreaterThan(editorHeading.frame.minX, cancelButton.frame.midX, "Sheet title must sit to the right of the close button")
        body.tap()
        let format = app.buttons["blog-editor-format"]
        XCTAssertTrue(format.waitForExistence(timeout: 8))
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
        let toolbar = app.descendants(matching: .any)["blog-editor-toolbar"].firstMatch
        XCTAssertTrue(toolbar.exists)
        let initialX = format.frame.midX
        let initialGap = keyboard.frame.minY - format.frame.maxY
        toolbar.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: toolbar.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.5)))
        XCTAssertTrue(format.isHittable)
        XCTAssertTrue(keyboard.exists, "Swiping across the fixed toolbar must neither drag it nor trigger format panel")
        XCTAssertEqual(format.frame.midX, initialX, accuracy: 2)
        XCTAssertEqual(keyboard.frame.minY - format.frame.maxY, initialGap, accuracy: 3)
        capture("Fixed glass editor toolbar")

        format.tap()
        let bold = app.buttons["粗体"]
        XCTAssertTrue(bold.waitForExistence(timeout: 5))
        bold.tap()
        capture("Editor format panel")
    }

    func testPhotoDragMovesTileInManualOrder() {
        app.tabBars.buttons["图片"].tap()
        let menu = app.buttons["photo-filter-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        let manual = app.buttons["手动排序"].firstMatch
        if manual.waitForExistence(timeout: 2) {
            manual.tap()
        } else {
            XCTAssertTrue(app.buttons["按月份分组"].firstMatch.exists)
            menu.tap()
        }

        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "photo-tile-"))
        let first = tiles.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        let moving = app.buttons[first.identifier]
        let second = tiles.element(boundBy: 1)
        XCTAssertTrue(second.isHittable)
        let target = app.buttons[second.identifier]
        let originalFrame = moving.frame

        moving.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(
                forDuration: 0.5,
                thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                withVelocity: .default,
                thenHoldForDuration: 0.2
            )
        XCTAssertTrue(moving.exists)
        XCTAssertFalse(app.buttons["media-viewer-close"].exists, "Dropping a dragged photo must not open the lightbox")
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let landedFrame = moving.frame
            return hypot(landedFrame.midX - originalFrame.midX, landedFrame.midY - originalFrame.midY) > 24
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed,
                       "The dragged photo must land at its new grid position")
        capture("Photo order after drag")

        menu.tap()
        let byMonth = app.buttons["按月份分组"].firstMatch
        XCTAssertTrue(byMonth.waitForExistence(timeout: 5))
        byMonth.tap()
    }

    private func scrollToHittable(_ element: XCUIElement, maxSwipes: Int = 3) {
        for _ in 0..<maxSwipes where !element.isHittable {
            app.swipeUp()
        }
    }

    private func dragViewerDown() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
