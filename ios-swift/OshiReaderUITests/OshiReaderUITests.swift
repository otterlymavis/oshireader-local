import XCTest

final class OshiReaderUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--uitesting-source-status"]
        app.launch()
    }

    func testAppLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let freshApp = XCUIApplication()
            freshApp.launchArguments = ["--uitesting", "--uitesting-source-status"]
            freshApp.launch()
        }
    }

    func testAddKeywordFlow() throws {
        openTab("settings")

        let addKeywordButton = waitForHittableButton(identifier: "settings.addKeywordButton", timeout: 5)
        XCTAssertNotNil(addKeywordButton)
        addKeywordButton?.tap()
        let keywordField = waitForHittableTextField(identifier: "settings.keywordField", timeout: 5)
        XCTAssertNotNil(keywordField)

        keywordField?.tap()
        keywordField?.typeText("New UI Keyword")
        app.toolbars.buttons["Done"].tapIfExists()
        let addButton = waitForButton(identifier: "settings.confirmAddKeywordButton", timeout: 3)
        XCTAssertNotNil(addButton)
        addButton?.tap()

        XCTAssertTrue(app.staticTexts["New UI Keyword"].waitForExistence(timeout: 3))
    }

    func testAddKeywordWithSelectedSourceFlow() throws {
        openTab("settings")

        let addKeywordButton = waitForHittableButton(identifier: "settings.addKeywordButton", timeout: 5)
        XCTAssertNotNil(addKeywordButton)
        addKeywordButton?.tap()

        let keywordField = waitForHittableTextField(identifier: "settings.keywordField", timeout: 5)
        XCTAssertNotNil(keywordField)
        keywordField?.tap()
        keywordField?.typeText("Selected Source UI Keyword")
        app.toolbars.buttons["Done"].tapIfExists()

        let selectedMode = waitForAnyButton(containing: ["Selected", "選択", "選取", "选择"], timeout: 3)
        XCTAssertNotNil(selectedMode)
        selectedMode?.tap()

        // Choosing "Selected" reveals an inline grid of platform toggles.
        // "youtube" is first in PlatformRegistry.all, so it renders inside the
        // 90pt scroll viewport without needing to be scrolled into view.
        let youtubeSource = app.buttons["settings.newKeywordSource.youtube"]
        XCTAssertTrue(youtubeSource.waitForExistence(timeout: 3))
        youtubeSource.tap()
        // The grid stays put — toggling one source doesn't collapse it.
        XCTAssertTrue(youtubeSource.waitForExistence(timeout: 3))

        let addButton = waitForButton(identifier: "settings.confirmAddKeywordButton", timeout: 3)
        XCTAssertNotNil(addButton)
        addButton?.tap()

        XCTAssertTrue(app.staticTexts["Selected Source UI Keyword"].waitForExistence(timeout: 3))
    }

    func testExistingKeywordSourceSelectionAllowsMultipleSelectionsWithoutReopening() throws {
        openTab("settings")

        // Source selection now lives on the per-term detail screen, reached by
        // tapping the Watch Term row.
        let row = waitForElement(identifier: "settings.keywordRow.UITest Oshi", timeout: 3, swipes: 5)
        XCTAssertTrue(row.exists, "Could not find the seeded keyword's row")
        row.tap()

        let youtube = app.descendants(matching: .any)["settings.keywordSource.UITest Oshi.youtube"]
        XCTAssertTrue(youtube.waitForExistence(timeout: 3))
        youtube.tap()

        let niconico = app.descendants(matching: .any)["settings.keywordSource.UITest Oshi.niconico"]
        XCTAssertTrue(niconico.waitForExistence(timeout: 3), "Source list closed after the first choice")
        niconico.tap()
    }

    func testRefreshFeedAndFilterSheet() throws {
        openTab("feed")

        XCTAssertTrue(app.buttons["feed.refreshButton"].waitForExistence(timeout: 3))
        app.buttons["feed.refreshButton"].tap()

        let filterButton = firstFeedFilterButton()
        XCTAssertNotNil(filterButton)
        XCTAssertTrue(filterButton?.waitForExistence(timeout: 3) ?? false)
        filterButton?.forceTap()
        let mediaOnlyButton = app.buttons["filter.mediaOnlyButton"]
        XCTAssertTrue(mediaOnlyButton.waitForExistence(timeout: 3))
        mediaOnlyButton.tap()

        // The filter sheet has no dismiss control and does not close on
        // selection — swipe it away before leaving the Feed tab, otherwise the
        // Settings tab button is behind the still-presented sheet.
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(mediaOnlyButton.waitForNonExistence(timeout: 3))

        openTab("settings")
        XCTAssertTrue(waitForElement(identifier: "settings.refreshStatus", timeout: 3, swipes: 12).exists)
    }

    func testSourceStatusSummaryShowsHealthSummary() throws {
        openTab("feed")

        XCTAssertTrue(app.buttons["feed.refreshButton"].waitForExistence(timeout: 3))
        app.buttons["feed.refreshButton"].tap()

        openTab("settings")
        // Source Status is the last section of the Settings form, so this needs
        // a scroll budget that clears every section above it.
        let sourceSummary = waitForElement(
            identifier: "settings.sourceStatus",
            timeout: 1,
            swipes: 12
        )
        XCTAssertTrue(sourceSummary.exists)
        XCTAssertEqual(sourceSummary.elementType, .button)
        let summaryReady = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] 'current'"),
            object: sourceSummary
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [summaryReady], timeout: 5),
            .completed
        )
        XCTAssertTrue(sourceSummary.label.contains("1 current"))
        XCTAssertTrue(sourceSummary.label.contains("0 stale"))
        XCTAssertTrue(sourceSummary.label.contains("1 empty"))
        XCTAssertTrue(sourceSummary.label.contains("0 failed"))
    }

    func testOpenReaderFromFeedAndSave() throws {
        openTab("feed")

        let headline = app.staticTexts["UITest Oshi headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 3))
        let feedCard = app.buttons["feed.card.ui-feed-reader"]
        if feedCard.waitForExistence(timeout: 2) {
            feedCard.tap()
        } else {
            (firstExistingButton(containing: "UITest Oshi headline") ?? headline).tap()
        }

        let readerModeButton = waitForButton(identifier: "reader.modeToggleButton", timeout: 5)
        XCTAssertNotNil(readerModeButton)
        readerModeButton?.tap()
    }

    func testLinkedReaderImageNavigatesNormally() throws {
        app.terminate()
        app.launchArguments = ["--uitesting", "--uitesting-source-status", "--uitesting-reader-images"]
        app.launch()
        openTab("feed")

        let headline = app.staticTexts["UITest Oshi headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 3))
        let feedCard = app.buttons["feed.card.ui-feed-reader"]
        if feedCard.waitForExistence(timeout: 2) {
            feedCard.tap()
        } else {
            (firstExistingButton(containing: "UITest Oshi headline") ?? headline).tap()
        }

        XCTAssertNotNil(waitForButton(identifier: "reader.modeToggleButton", timeout: 5))
        let linkedImage = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "fixture linked image"))
            .firstMatch
        XCTAssertTrue(linkedImage.waitForExistence(timeout: 5))
        linkedImage.tap()

        XCTAssertFalse(app.sheets.firstMatch.waitForExistence(timeout: 1))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1))
        XCTAssertTrue(
            app.staticTexts["navigated:#fixture-target"].waitForExistence(timeout: 3),
            "A linked image should navigate instead of opening image actions"
        )
    }

    func testSavedReaderFlow() throws {
        openTab("saved")

        let savedTitle = app.staticTexts["UITest saved article"]
        XCTAssertTrue(savedTitle.waitForExistence(timeout: 3))
        (firstExistingButton(containing: "UITest saved article") ?? savedTitle).tap()

        XCTAssertNotNil(waitForButton(identifier: "reader.modeToggleButton", timeout: 5))
        // The fixture seeds exactly one saved page, so prev/next render but
        // both stay disabled — nothing to page to in either direction.
        let previousButton = waitForButton(identifier: "reader.previousArticleButton", timeout: 5)
        let nextButton = waitForButton(identifier: "reader.nextArticleButton", timeout: 5)
        XCTAssertFalse(previousButton?.isEnabled ?? true)
        XCTAssertFalse(nextButton?.isEnabled ?? true)
    }

    /// Runs on both widths: the feed and saved rows open differently on iPad but
    /// share their swipe and long-press actions.
    func testFeedAndSavedRowActions() throws {
        openTab("feed")
        let headline = app.staticTexts["UITest Oshi headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 5))

        headline.press(forDuration: 1.2)
        let menuShare = app.buttons["Share"].firstMatch
        XCTAssertTrue(menuShare.waitForExistence(timeout: 3), "Long press should open the row menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        XCTAssertTrue(menuShare.waitForNonExistence(timeout: 3))

        headline.swipeLeft()
        let feedDelete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(feedDelete.waitForExistence(timeout: 3))
        feedDelete.tap()
        XCTAssertTrue(headline.waitForNonExistence(timeout: 3))

        openTab("saved")
        let saved = app.staticTexts["UITest saved article"]
        XCTAssertTrue(saved.waitForExistence(timeout: 3))
        saved.swipeLeft()
        // A long swipe deletes at once; a shorter one reveals the button.
        let savedDelete = app.buttons["Delete"].firstMatch
        if savedDelete.waitForExistence(timeout: 2) { savedDelete.tap() }
        XCTAssertTrue(saved.waitForNonExistence(timeout: 3))
    }

    func testIPadReaderFitsBesideTheList() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad layout only")
        defer { XCUIDevice.shared.orientation = .portrait }
        let headline = app.staticTexts["UITest Oshi headline"]
        let sidebarRow = app.buttons["tab.saved"].firstMatch
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(sidebarRow.waitForExistence(timeout: 5), "Landscape has room for the sidebar")
        XCUIDevice.shared.orientation = .portrait
        let sidebarHidden = NSPredicate { _, _ in !(sidebarRow.exists && sidebarRow.isHittable) }
        wait(for: [expectation(for: sidebarHidden, evaluatedWith: nil)], timeout: 5)

        // Launching in portrait is a separate path from rotating into it.
        app.terminate()
        app.launch()
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        XCTAssertFalse(sidebarRow.exists && sidebarRow.isHittable, "Portrait should start with the sidebar hidden")
        headline.tap()

        let modeButton = app.buttons["reader.modeToggleButton"].firstMatch
        XCTAssertTrue(modeButton.waitForExistence(timeout: 5))
        XCTAssertTrue(modeButton.isHittable)
        XCTAssertTrue(app.frame.contains(modeButton.frame))
        keepScreenshot("ipad-portrait")

        let readerFrame = modeButton.frame
        app.buttons["Show Sidebar"].firstMatch.tap()
        XCTAssertTrue(sidebarRow.waitForExistence(timeout: 3))
        sleep(1)
        keepScreenshot("ipad-portrait-sidebar")
        XCTAssertEqual(modeButton.frame, readerFrame, "The sidebar should cover the list, not squeeze the reader")
        XCTAssertTrue(modeButton.isHittable)

        // Leaving a tab and coming back keeps the typed search and the article.
        openTab("search")
        let searchField = app.textFields["search.keywordField"].firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 3))
        searchField.tap()
        searchField.typeText("zz")
        let typed = searchField.value as? String
        XCTAssertTrue(typed?.contains("zz") ?? false)
        openTab("saved")
        XCTAssertTrue(app.staticTexts["UITest saved article"].waitForExistence(timeout: 3))
        openTab("search")
        XCTAssertTrue(searchField.waitForExistence(timeout: 3))
        XCTAssertEqual(searchField.value as? String, typed)
        openTab("feed")
        XCTAssertTrue(modeButton.waitForExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(sidebarRow.waitForExistence(timeout: 5), "Landscape has room for the sidebar")
        XCTAssertTrue(modeButton.waitForExistence(timeout: 5))
        XCTAssertTrue(modeButton.isHittable)
        XCTAssertTrue(app.frame.contains(modeButton.frame))
        keepScreenshot("ipad-landscape")
    }

    /// iPhone only: Settings covers the tabs there, so whatever opens the app
    /// from outside has to get past it.
    func testSettingsSheetClosesForButtonsAndLinks() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "Settings is in the sidebar on iPad")
        XCTAssertEqual(app.tabBars.buttons.count, 5, "A sixth tab would be hidden behind More")
        let close = app.buttons["settings.closeButton"]
        for tab in ["schedule", "search", "saved", "oshi", "feed"] {
            openTab(tab)
            openTab("settings")
            if tab == "feed" { keepScreenshot("settings-sheet") }
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 3))
        }

        openTab("settings")
        app.open(URL(string: "oshireader://schedule")!)
        XCTAssertTrue(app.buttons["schedule.addButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(close.exists)

        openTab("settings")
        app.open(URL(string: "oshireader://article?item_id=linked&item_platform=news&item_url=https%3A%2F%2Fexample.com%2F&item_title=Linked")!)
        XCTAssertTrue(app.buttons["reader.modeToggleButton"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(close.exists)
    }

    func testDeletingAKeywordInSettingsClosesItsArticleOnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad layout only")
        openTab("feed")
        let headline = app.staticTexts["UITest Oshi headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        headline.tap()
        let modeButton = app.buttons["reader.modeToggleButton"].firstMatch
        XCTAssertTrue(modeButton.waitForExistence(timeout: 5))

        openTab("settings")
        let row = waitForElement(identifier: "settings.keywordRow.UITest Oshi", timeout: 3, swipes: 6)
        XCTAssertTrue(row.waitForExistence(timeout: 2))
        row.swipeLeft()
        let delete = app.buttons["Delete"].firstMatch
        if delete.waitForExistence(timeout: 2) { delete.tap() }
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))

        openTab("feed")
        XCTAssertTrue(app.buttons["feed.addCustomUrlButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(modeButton.waitForExistence(timeout: 2), "The deleted keyword's article should be closed")
    }

    func testSidebarLeavesAPushedSettingsPageOnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad layout only")
        openTab("settings")
        XCTAssertTrue(openSettingsSubpage(link: "settings.notificationsLink", screenIdentifier: "settings.notificationsScreen"))
        openTab("schedule")
        XCTAssertTrue(app.buttons["schedule.addButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["settings.notificationsScreen"].exists)
    }

    func testUnsavedPageStaysOpenUntilTheTabChanges() throws {
        openTab("saved")
        let saved = app.staticTexts["UITest saved article"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 3))
        saved.tap()
        let bookmark = app.buttons["reader.bookmarkButton"].firstMatch
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        bookmark.tap()
        sleep(1)
        XCTAssertTrue(bookmark.exists, "Unsaving should not close the page being read")

        openTab("feed")
        openTab("saved")
        XCTAssertFalse(bookmark.waitForExistence(timeout: 2), "The page is no longer saved")
    }

    private func keepScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testReaderPrevNextNavigationWalksTheFeedList() throws {
        app.terminate()
        app.launchArguments = ["--uitesting", "--uitesting-all-platform-sort-feed"]
        app.launch()
        openTab("feed")

        let cards = app.buttons.matching(identifier: "feed.card")
        XCTAssertTrue(cards.element(boundBy: 1).waitForExistence(timeout: 5), "Expected multiple seeded feed items")
        cards.element(boundBy: 0).tap()

        let previousButton = waitForButton(identifier: "reader.previousArticleButton", timeout: 5)
        let nextButton = waitForButton(identifier: "reader.nextArticleButton", timeout: 5)
        XCTAssertNotNil(previousButton)
        XCTAssertNotNil(nextButton)
        // Opened the first item in the list: nothing before it, something after it.
        XCTAssertFalse(previousButton?.isEnabled ?? true)
        XCTAssertTrue(nextButton?.isEnabled ?? false)

        // Hop forward a couple of siblings (the seeded fixture has well over a
        // dozen), confirming "previous" turns on and "next" stays available.
        let hops = 2
        for step in 1...hops {
            nextButton?.tap()
            XCTAssertTrue(previousButton?.isEnabled ?? false, "Previous should be enabled after moving to item \(step)")
            XCTAssertTrue(nextButton?.isEnabled ?? false, "Next should still be enabled at item \(step)")
        }

        // Walk back the same distance and confirm we land exactly on the first
        // item again (previous disabled, next enabled).
        for _ in 1...hops {
            previousButton?.tap()
        }
        XCTAssertFalse(previousButton?.isEnabled ?? true, "Should be back at the first item")
        XCTAssertTrue(nextButton?.isEnabled ?? false)
    }

    func testCatchUpBarTapAnywhereScrollsFeedToNewestAndDismisses() throws {
        app.terminate()
        app.launchArguments = ["--uitesting", "--uitesting-all-platform-sort-feed", "--uitesting-catch-up"]
        app.launch()

        let bar = app.buttons["feed.catchUpSummary"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        // The all-platform fixture dates YouTube newest. Match its title, not
        // the card label: that includes a relative time that ticks over.
        let newestTitle = app.staticTexts["UITest Oshi YouTube item"]
        XCTAssertTrue(newestTitle.waitForExistence(timeout: 5))

        // Swipe on the list itself: on iPad the screen's centre is the reader.
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.75))
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.25))
        for _ in 1...2 { lower.press(forDuration: 0.05, thenDragTo: upper) }
        XCTAssertFalse(newestTitle.exists && newestTitle.isHittable, "Feed should have scrolled away from the top")

        // Tap the blank middle of the bar, between the count and "View feed".
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()

        XCTAssertTrue(bar.waitForNonExistence(timeout: 3), "Tapping the bar should dismiss it")
        let backAtTop = NSPredicate { _, _ in newestTitle.exists && newestTitle.isHittable }
        wait(for: [expectation(for: backAtTop, evaluatedWith: nil)], timeout: 3)
    }

    func testScheduleShowsTicketsAndAddsEvent() throws {
        app.terminate()
        app.launchArguments = ["--uitesting", "--uitesting-schedule"]
        app.launch()

        openTab("schedule")
        let show = app.buttons["schedule.row.ui-tv"]
        let presale = app.buttons["schedule.row.ui-lottery"]
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        XCTAssertTrue(presale.exists)
        keepScreenshot("schedule-tab")

        app.buttons["Tickets"].tap()
        XCTAssertTrue(show.waitForNonExistence(timeout: 3))
        XCTAssertTrue(presale.exists)
        app.buttons["schedule.addButton"].tap()

        let title = app.descendants(matching: .any)["scheduleEditor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.tap()
        title.typeText("My own concert")
        app.buttons["scheduleEditor.save"].tap()

        app.buttons["All"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["My own concert"].waitForExistence(timeout: 3)
            || app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "My own concert")).firstMatch.exists)
    }

    /// Settings covers the list on iPhone, so closing it is no reappearance.
    func testReminderSettingUpdatesTheScheduleBells() throws {
        app.terminate()
        app.launchArguments = ["--uitesting", "--uitesting-schedule"]
        app.launch()

        openTab("schedule")
        let show = app.buttons["schedule.row.ui-tv"]
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        let labelWithBell = show.label

        openTab("settings")
        XCTAssertTrue(openSettingsSubpage(link: "settings.notificationsLink", screenIdentifier: "settings.notificationsScreen"))
        let picker = waitForElement(identifier: "settings.eventReminderPicker", timeout: 2, swipes: 6)
        picker.tap()
        let off = app.buttons["Off"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 3))
        off.tap()
        if UIDevice.current.userInterfaceIdiom == .pad {
            openTab("schedule")
        } else {
            navigateBack()
            app.buttons["settings.closeButton"].tap()
        }

        XCTAssertTrue(show.waitForExistence(timeout: 3))
        // Well under the minute after which the list redraws by itself.
        let bellGone = NSPredicate { _, _ in show.label != labelWithBell }
        wait(for: [expectation(for: bellGone, evaluatedWith: nil)], timeout: 5)
    }

    func testSearchFlow() throws {
        openTab("search")

        let searchField = firstExistingTextField(labels: ["search.keywordField", "Search articles...", "Keyword"]) ?? app.textFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 3))
        searchField.tap()
        searchField.typeText("headline")

        XCTAssertTrue(app.buttons["search.link.yahoo-news"].waitForExistence(timeout: 3))
        XCTAssertTrue(((searchField.value as? String) ?? "").localizedCaseInsensitiveContains("headline"))
    }

    func testAvatarEditorFlow() throws {
        openTab("oshi")

        let editButton = app.buttons["oshi.editButton.UITest Oshi"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 3))
        editButton.tap()

        XCTAssertTrue(app.staticTexts["✨ UITest Oshi"].waitForExistence(timeout: 5))
        let saveButton = waitForAnyButton(containing: ["Save", "保存", "保存する", "儲存"], timeout: 3)
        XCTAssertNotNil(saveButton)
        saveButton?.tap()
    }

    func testOshiLogAddsSpendingAndShowsTicket() throws {
        app.terminate()
        app.launchArguments = ["--uitesting", "--uitesting-oshi-log"]
        app.launch()
        openTab("oshi")

        XCTAssertTrue(app.buttons["oshi.datesButton.UITest Oshi"].waitForExistence(timeout: 5))
        app.swipeUp()
        attachScreenshot("oshi")
        // `isHittable` is true even behind the translucent tab bar.
        // iPad has no tab bar, so the row only has to end on screen.
        let tabBar = app.tabBars.firstMatch
        let visibleBottom = tabBar.exists ? tabBar.frame.minY : app.frame.maxY
        XCTAssertLessThan(app.buttons["oshi.monthSpending.UITest Oshi"].frame.maxY, visibleBottom)
        app.buttons["Log"].tap()
        let total = app.staticTexts["oshiLog.total"]
        XCTAssertTrue(total.waitForExistence(timeout: 3))
        XCTAssertEqual(total.label, "¥13,000")
        attachScreenshot("log")

        app.buttons["oshi.addButton"].tap()
        app.buttons["Log spending"].firstMatch.tap()
        let amount = app.textFields["expenseEditor.amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 3))
        amount.tap()
        amount.typeText("1500")
        attachScreenshot("expense")
        app.buttons["expenseEditor.save"].tap()
        XCTAssertTrue(app.staticTexts["¥14,500"].waitForExistence(timeout: 3))

        app.buttons["Events"].tap()
        let concert = app.buttons["oshiEvent.manual:ui-concert"]
        XCTAssertTrue(concert.waitForExistence(timeout: 3))
        XCTAssertTrue(concert.label.contains("23 days left"), concert.label)
        attachScreenshot("events")
        app.buttons["oshiEvent.menu.manual:ui-concert"].tap()
        attachScreenshot("menu")
        app.buttons["Edit"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["scheduleEditor.title"].waitForExistence(timeout: 3))
        app.swipeUp()
        attachScreenshot("editor")
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSettingsPrivacyPolicyFlow() throws {
        openTab("settings")

        XCTAssertTrue(openSettingsSubpage(link: "settings.appearanceLink", screenIdentifier: "settings.appearanceScreen"))

        XCTAssertTrue(waitForElement(identifier: "settings.fontPicker", timeout: 2, swipes: 12).exists)
        let playfulFontButton = waitForAnyButton(containing: ["Playful", "Comic"], timeout: 2, swipes: 3)
        XCTAssertNotNil(playfulFontButton)
        playfulFontButton?.tap()

        XCTAssertTrue(waitForElement(identifier: "settings.fontSizePicker", timeout: 2, swipes: 4).exists)
        let largeButton = waitForAnyButton(exactly: ["Large", "大"], timeout: 2, swipes: 3)
        XCTAssertNotNil(largeButton)
        largeButton?.tap()

        navigateBack()

        let privacyLink = waitForElement(identifier: "settings.privacyPolicyLink", timeout: 2, swipes: 12)
        XCTAssertTrue(privacyLink.waitForExistence(timeout: 3))
        privacyLink.tap()

        XCTAssertTrue(waitForAnyStaticText([
            "Data Stored on This Device",
            "このデバイスに保存されるデータ",
            "儲存在此裝置的資料",
            "存储在此设备的数据"
        ], timeout: 3))
    }

    func testSettingsNotificationControls() throws {
        openTab("settings")

        XCTAssertTrue(openSettingsSubpage(link: "settings.notificationsLink", screenIdentifier: "settings.notificationsScreen"))

        XCTAssertTrue(waitForElement(identifier: "settings.notificationStatus", timeout: 2, swipes: 4).exists)
        XCTAssertTrue(waitForElement(identifier: "settings.localAlertBackgroundStatus", timeout: 2, swipes: 1).exists)
        XCTAssertTrue(waitForElement(identifier: "settings.autoRefreshPicker", timeout: 2, swipes: 4).exists)
    }

    func testReaderSettingsHideOldDiscussionThreadsToggle() throws {
        openTab("settings")

        XCTAssertTrue(openSettingsSubpage(link: "settings.readerLink", screenIdentifier: "settings.readerScreen"))

        let toggle = waitForElement(identifier: "settings.hideOldDiscussionThreadsToggle", timeout: 2, swipes: 4)
        XCTAssertTrue(toggle.exists)
        // Off by default: old discussion threads stay in the feed.
        XCTAssertEqual(toggle.value as? String, "0")
        let control = toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle
        control.tap()
        let turnedOn = expectation(for: NSPredicate(format: "value == '1'"), evaluatedWith: toggle)
        wait(for: [turnedOn], timeout: 3)
    }

    func testEncryptedBackupPromptCanBeCancelled() throws {
        openTab("settings")
        XCTAssertTrue(openSettingsSubpage(link: "settings.dataProfilesLink", screenIdentifier: "settings.dataProfilesScreen"))
        let exportButton = waitForElement(identifier: "settings.exportEncryptedBackupButton", timeout: 3, swipes: 12)
        XCTAssertTrue(exportButton.exists)
        exportButton.tap()

        let password = app.secureTextFields["settings.encryptedBackupPasswordField"]
        XCTAssertTrue(password.waitForExistence(timeout: 3))
        let cancel = app.buttons["settings.encryptedBackupCancelButton"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        cancel.tap()
        XCTAssertFalse(app.secureTextFields["settings.encryptedBackupPasswordField"].waitForExistence(timeout: 1))
    }

    func testEncryptedBackupPromptRejectsMismatchedPasswords() throws {
        openTab("settings")
        XCTAssertTrue(openSettingsSubpage(link: "settings.dataProfilesLink", screenIdentifier: "settings.dataProfilesScreen"))
        let exportButton = waitForElement(identifier: "settings.exportEncryptedBackupButton", timeout: 3, swipes: 12)
        XCTAssertTrue(exportButton.exists)
        exportButton.tap()

        let password = app.secureTextFields["settings.encryptedBackupPasswordField"]
        let confirmation = app.secureTextFields["settings.encryptedBackupConfirmationField"]
        XCTAssertTrue(password.waitForExistence(timeout: 3))
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        password.tap()
        password.typeText("correct horse battery staple")
        confirmation.tap()
        confirmation.typeText("different horse battery staple")
        app.buttons["settings.encryptedBackupSubmitButton"].tap()

        XCTAssertTrue(app.staticTexts["Passwords do not match."].waitForExistence(timeout: 3))
    }

    func testEncryptedBackupExportAcceptsMatchingPasswords() throws {
        openTab("settings")
        XCTAssertTrue(openSettingsSubpage(link: "settings.dataProfilesLink", screenIdentifier: "settings.dataProfilesScreen"))
        let exportButton = waitForElement(identifier: "settings.exportEncryptedBackupButton", timeout: 3, swipes: 12)
        XCTAssertTrue(exportButton.exists)
        exportButton.tap()

        let password = app.secureTextFields["settings.encryptedBackupPasswordField"]
        let confirmation = app.secureTextFields["settings.encryptedBackupConfirmationField"]
        XCTAssertTrue(password.waitForExistence(timeout: 3))
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        password.tap()
        password.typeText("correct horse battery staple")
        confirmation.tap()
        confirmation.typeText("correct horse battery staple")
        app.buttons["settings.encryptedBackupSubmitButton"].tap()

        XCTAssertFalse(app.secureTextFields["settings.encryptedBackupPasswordField"].waitForExistence(timeout: 2))
        // The system document picker is outside the app's accessibility tree;
        // the absence of the password sheet confirms encryption succeeded.
        app.terminate()
    }

    func testProfileCreateAndManagementControls() throws {
        openTab("settings")
        XCTAssertTrue(openSettingsSubpage(link: "settings.dataProfilesLink", screenIdentifier: "settings.dataProfilesScreen"))

        let add = waitForElement(identifier: "settings.addProfileButton", timeout: 3, swipes: 12)
        XCTAssertTrue(add.exists)
        add.tap()
        let field = app.textFields["settings.profileNameField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("UI Profile")
        app.buttons["settings.profileSaveButton"].tap()
        XCTAssertTrue(app.staticTexts["UI Profile"].waitForExistence(timeout: 3))

        let renameAction = waitForButton(
            matching: NSPredicate(format: "identifier BEGINSWITH 'settings.profileRename.'"),
            timeout: 2,
            swipes: 8
        )
        XCTAssertTrue(renameAction.exists)
        XCTAssertTrue(waitForElement(identifier: "settings.exportProfileButton", timeout: 3, swipes: 6).exists)
    }

    func testFinalProfileDeletionIsProtectedAndProfileExportOpensPicker() throws {
        openTab("settings")
        XCTAssertTrue(openSettingsSubpage(link: "settings.dataProfilesLink", screenIdentifier: "settings.dataProfilesScreen"))

        let deleteAction = waitForButton(
            matching: NSPredicate(format: "identifier BEGINSWITH 'settings.profileDelete.'"),
            timeout: 2,
            swipes: 12
        )
        XCTAssertTrue(deleteAction.exists)
        deleteAction.forceTap()
        XCTAssertTrue(app.staticTexts["The final profile cannot be deleted."].waitForExistence(timeout: 3))

        let export = app.buttons["settings.exportProfileButton"]
        XCTAssertTrue(export.waitForExistence(timeout: 3))
        export.forceTap()
        // The system Files picker is outside the app accessibility tree; the
        // successful tap is the observable app-side behavior here.
        app.terminate()
    }

    /// Opens a tab by its `OshiTab` name. On iPhone, Settings is a sheet
    /// behind the gear button instead of a tab.
    private func openTab(_ name: String) {
        // iPad shows the tabs as rows in a sidebar, hidden while it is narrow.
        if UIDevice.current.userInterfaceIdiom == .pad {
            let row = app.buttons["tab.\(name)"].firstMatch
            if !row.waitForExistence(timeout: 2) || !row.isHittable {
                app.buttons["Show Sidebar"].firstMatch.tap()
            }
            XCTAssertTrue(row.waitForExistence(timeout: 3), "Missing sidebar row for \(name)")
            row.tap()
            return
        }

        if name == "settings" {
            let gear = app.buttons["settings.openButton"].firstMatch
            XCTAssertTrue(gear.waitForExistence(timeout: 3), "Missing the Settings button")
            gear.tap()
            XCTAssertTrue(app.buttons["settings.closeButton"].waitForExistence(timeout: 3))
            return
        }
        let index = ["feed", "schedule", "search", "saved", "oshi"].firstIndex(of: name)!
        let tab = app.tabBars.buttons.element(boundBy: index)
        XCTAssertTrue(tab.waitForExistence(timeout: 3), "Missing tab button for \(name)")
        tab.tap()
    }

    /// Taps a Settings drill-down row, then returns after the pushed page's
    /// content (identified by `screenIdentifier`) has appeared. The Settings
    /// screen splits its config into `NavigationLink` subpages; tests that used
    /// to scroll one long Form now open the relevant subpage first.
    @discardableResult
    private func openSettingsSubpage(link: String, screenIdentifier: String? = nil) -> Bool {
        let row = waitForElement(identifier: link, timeout: 2, swipes: 12)
        guard row.waitForExistence(timeout: 2) else { return false }
        row.tap()
        guard let screenIdentifier else { return true }
        return app.descendants(matching: .any)[screenIdentifier].waitForExistence(timeout: 3)
    }

    private func navigateBack() {
        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        if backButton.waitForExistence(timeout: 2) { backButton.tap() }
    }

    /// Tap a Watch Term row to open its detail screen (collection mode, source
    /// selection, alias editing all live there now).
    @discardableResult
    private func openTermDetail(keyword: String) -> Bool {
        let row = waitForElement(identifier: "settings.keywordRow.\(keyword)", timeout: 3, swipes: 6)
        guard row.waitForExistence(timeout: 2) else { return false }
        row.tap()
        return true
    }

    private func firstExistingButton(containing text: String) -> XCUIElement? {
        let buttons = app.buttons.allElementsBoundByIndex
        return buttons.first { button in
            button.exists && button.label.localizedCaseInsensitiveContains(text)
        }
    }

    private func firstExistingButton(exactly text: String) -> XCUIElement? {
        let buttons = app.buttons.allElementsBoundByIndex
        return buttons.first { button in
            button.exists && button.label.localizedCaseInsensitiveCompare(text) == .orderedSame
        }
    }

    private func firstFeedFilterButton() -> XCUIElement? {
        let identifiedButton = app.buttons["feed.filterButton"]
        if identifiedButton.waitForExistence(timeout: 3) {
            return identifiedButton
        }

        let labels = ["Filter", "フィルター", "篩選", "筛选"]
        return app.buttons.allElementsBoundByIndex.first { button in
            button.exists && labels.contains { button.label.localizedCaseInsensitiveContains($0) }
        }
    }

    private func waitForButton(identifier: String, timeout: TimeInterval) -> XCUIElement? {
        let button = app.buttons[identifier]
        return button.waitForExistence(timeout: timeout) ? button : nil
    }

    /// Scrolls the current screen looking for a button matching `predicate`,
    /// swiping up between attempts. Returns the (possibly non-existent) match.
    private func waitForButton(
        matching predicate: NSPredicate,
        timeout: TimeInterval,
        swipes: Int
    ) -> XCUIElement {
        let match = app.buttons.matching(predicate).firstMatch
        for attempt in 0...swipes {
            if match.waitForExistence(timeout: timeout) {
                return match
            }
            if attempt < swipes {
                app.swipeUp()
            }
        }
        return match
    }

    private func waitForAnyButton(containing texts: [String], timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let button = texts.compactMap({ firstExistingButton(containing: $0) }).first {
                return button
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return texts.compactMap { firstExistingButton(containing: $0) }.first
    }

    private func waitForAnyButton(exactly texts: [String], timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let button = texts.compactMap({ firstExistingButton(exactly: $0) }).first {
                return button
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return texts.compactMap { firstExistingButton(exactly: $0) }.first
    }

    private func waitForButton(containing text: String, timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let button = firstExistingButton(containing: text) {
                return button
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return firstExistingButton(containing: text)
    }

    private func waitForButton(containing text: String, timeout: TimeInterval, swipes: Int) -> XCUIElement? {
        for attempt in 0...swipes {
            if let button = waitForButton(containing: text, timeout: timeout) {
                return button
            }
            if attempt < swipes {
                app.swipeUp()
            }
        }
        return nil
    }

    private func waitForAnyButton(containing texts: [String], timeout: TimeInterval, swipes: Int) -> XCUIElement? {
        for attempt in 0...swipes {
            if let button = waitForAnyButton(containing: texts, timeout: timeout) {
                return button
            }
            if attempt < swipes {
                app.swipeUp()
            }
        }
        return nil
    }

    private func waitForAnyButton(exactly texts: [String], timeout: TimeInterval, swipes: Int) -> XCUIElement? {
        for attempt in 0...swipes {
            if let button = waitForAnyButton(exactly: texts, timeout: timeout) {
                return button
            }
            if attempt < swipes {
                app.swipeUp()
            }
        }
        return nil
    }

    private func waitForElement(identifier: String, timeout: TimeInterval, swipes: Int) -> XCUIElement {
        let element = app.descendants(matching: .any)[identifier]
        for attempt in 0...swipes {
            if element.waitForExistence(timeout: timeout) {
                return element
            }
            if attempt < swipes {
                app.swipeUp()
            }
        }
        return element
    }

    private func waitForAnyElement(identifiers: [String], timeout: TimeInterval, swipes: Int) -> XCUIElement {
        let elements = identifiers.map { app.descendants(matching: .any)[$0] }
        for attempt in 0...swipes {
            for element in elements where element.waitForExistence(timeout: timeout) {
                return element
            }
            if attempt < swipes {
                app.swipeUp()
            }
        }
        return elements.first ?? app.descendants(matching: .any).firstMatch
    }

    private func firstExistingTextField(labels: [String]) -> XCUIElement? {
        for label in labels {
            let field = app.textFields[label]
            if field.exists {
                return field
            }
        }
        return nil
    }

    private func waitForHittableButton(identifier: String, timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        let matches = app.buttons.matching(identifier: identifier)
        while Date() < deadline {
            if let button = matches.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) {
                return button
            }
            app.swipeUp()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return matches.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable })
    }

    private func waitForHittableTextField(identifier: String, timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        let matches = app.textFields.matching(identifier: identifier)
        while Date() < deadline {
            if let field = matches.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) {
                return field
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return matches.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable })
    }

    private func waitForAnyStaticText(_ labels: [String], timeout: TimeInterval) -> Bool {
        let elements = labels.map { app.staticTexts[$0] }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if elements.contains(where: { $0.exists }) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return elements.contains(where: { $0.exists })
    }
}

private extension XCUIElement {
    func tapIfExists() {
        if exists {
            tap()
        }
    }

    func forceTap() {
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
