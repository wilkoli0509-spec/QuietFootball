import XCTest

// These are native simulator journeys, not tests of the web prototype.
@MainActor
final class NativeAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private func launch(dark: Bool = false, reset: Bool = true, slowScores: Bool = false,
                        followingOffline: Bool = false, standingsSample: String? = nil) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing", dark ? "--ui-dark" : "--ui-light",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if reset { app.launchArguments.append("--reset-ui-favorites") }
        if slowScores { app.launchArguments.append("--ui-score-delay") }
        if followingOffline { app.launchArguments.append("--ui-following-offline") }
        app.launchEnvironment["UI_STANDINGS_SAMPLE"] = standingsSample
        app.launch()
        XCTAssertTrue(app.buttons["今天"].waitForExistence(timeout: 15))
    }
    // Duo can put navigation controls in a vertical toolbar outside the navigation bar.
    private func selectTab(_ name: String) {
        if app.segmentedControls["sidebar-tabs"].exists {
            app.segmentedControls["sidebar-tabs"].buttons[name].tap()
            return
        }
        let target = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        if !target.exists {
            print(app.debugDescription)
        }
        target.tap()
    }
    private func returnToMatches() {
        if app.buttons["今天"].exists && app.buttons["今天"].isHittable { return }
        let systemBack = app.buttons.matching(NSPredicate(
            format: "identifier == 'BackButton' OR label IN %@", ["返回", "Back", "比赛"]
        )).allElementsBoundByIndex.first { $0.isHittable }
        if let systemBack {
            systemBack.tap()
        } else {
            print(app.debugDescription)
            app.swipeRight()
        }
        XCTAssertTrue(app.buttons["今天"].waitForExistence(timeout: 5))
    }
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    private func revealText(_ title: String) {
        let label = app.staticTexts[title]
        for _ in 0..<6 {
            if label.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(label.waitForExistence(timeout: 5), "未找到详情内容：\(title)")
    }
    func testA01SlowScoresShowLoadingKeepRowsAndSeedMatchDetail() {
        launch(slowScores: true)
        let skeleton = app.descendants(matching: .any).matching(identifier: "score-loading-card").firstMatch
        let liveMatch = app.buttons["match-2010"]
        XCTAssertTrue(skeleton.waitForExistence(timeout: 4))
        XCTAssertFalse(liveMatch.exists)
        capture("score-01-first-load")
        let release = app.buttons["ui-release-initial-score-fixture"]
        XCTAssertTrue(release.waitForExistence(timeout: 5))
        release.tap()
        XCTAssertTrue(liveMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(skeleton.exists)
        capture("score-02-loaded")

        // Returning from the background keeps the existing rows while refreshing.
        XCUIDevice.shared.press(.home)
        let backgrounded = NSPredicate { _, _ in self.app.state != .runningForeground }
        wait(for: [XCTNSPredicateExpectation(predicate: backgrounded, object: app)], timeout: 6)
        app.activate()
        let refresh = app.descendants(matching: .any).matching(identifier: "score-refresh-in-place").firstMatch
        XCTAssertTrue(refresh.waitForExistence(timeout: 4))
        XCTAssertTrue(liveMatch.exists)
        XCTAssertFalse(skeleton.exists)
        capture("score-03-foreground-refresh")
        XCTAssertTrue(refresh.waitForNonExistence(timeout: 22))

        // Date navigation never carries today's scoreboard into yesterday.
        app.buttons["昨天"].tap()
        XCTAssertTrue(skeleton.waitForExistence(timeout: 4))
        XCTAssertFalse(liveMatch.exists)
        let past = app.buttons["match-1010"]
        XCTAssertTrue(past.waitForExistence(timeout: 22))
        past.tap()
        let header = app.descendants(matching: .any).matching(identifier: "detail-score-1010").firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertTrue(skeleton.waitForExistence(timeout: 10))
        capture("score-04-detail-seed")
        let releaseDetail = app.buttons["ui-release-detail-score-fixture"]
        XCTAssertTrue(releaseDetail.waitForExistence(timeout: 5))
        releaseDetail.tap()
        XCTAssertTrue(skeleton.waitForNonExistence(timeout: 15))
        revealText("比赛事件")
    }

    func testFollowingTeamFromMatchMovesItsGamesToTopWithoutDuplicates() {
        launch()
        let match = app.buttons["match-2010"]
        XCTAssertTrue(match.waitForExistence(timeout: 10))
        match.tap()
        let follow = app.buttons["detail-follow-team-101"]
        XCTAssertTrue(follow.waitForExistence(timeout: 10))
        XCTAssertEqual(follow.value as? String, "未关注")
        follow.tap()
        XCTAssertEqual(follow.value as? String, "已关注")
        returnToMatches()
        let heading = app.descendants(matching: .any).matching(identifier: "followed-matches-heading").firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "match-2010").count, 1)
        XCTAssertLessThan(heading.frame.midY, match.frame.midY)
        capture("follow-01-matches-prioritized")

        // The shortcut shares the existing on-device favorites store.
        selectTab("关注")
        XCTAssertTrue(app.staticTexts["近 7 天及未来 7 天"].waitForExistence(timeout: 10))
        selectTab("比赛")
        // On iPhone the tab keeps its navigation stack; on iPad selection is reset.
        if !follow.exists {
            XCTAssertTrue(match.waitForExistence(timeout: 10))
            match.tap()
        }
        XCTAssertTrue(follow.waitForExistence(timeout: 10))
        XCTAssertEqual(follow.value as? String, "已关注")
        capture("follow-02-detail-shortcuts")
        follow.tap()
        XCTAssertEqual(follow.value as? String, "未关注")
        returnToMatches()
        XCTAssertFalse(heading.exists)
    }

    func testLiveFilterHidesScheduledAndShowsExplicitEmptyState() {
        launch()
        let live = app.buttons["match-2010"]
        let upcoming = app.buttons["match-2011"]
        XCTAssertTrue(live.waitForExistence(timeout: 10) && upcoming.exists)
        let filter = app.buttons["match-live-filter"]
        filter.tap()
        XCTAssertTrue(filter.isSelected && live.exists)
        XCTAssertFalse(upcoming.exists)
        app.buttons["昨天"].tap()
        XCTAssertTrue(app.staticTexts["暂无进行中的比赛"].waitForExistence(timeout: 10))
        filter.tap()
        XCTAssertTrue(app.buttons["match-1010"].waitForExistence(timeout: 10))
    }

    func testMatchCalendarReturnsToTodayFromYesterday() {
        launch()
        app.buttons["昨天"].tap()
        XCTAssertTrue(app.buttons["match-1010"].waitForExistence(timeout: 10))
        let calendar = app.buttons["match-calendar"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        calendar.tap()
        XCTAssertTrue(app.navigationBars["比赛日历"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["日期按北京时间计算"].exists)
        capture("date-01-beijing-calendar")
        app.buttons["calendar-back-to-today"].tap()
        XCTAssertTrue(app.buttons["match-2010"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["今天"].isSelected)
        XCTAssertFalse(app.buttons["match-1010"].exists)
    }

    func testCompetitionMenuListsExpansionAndShowsUnconfiguredSource() {
        launch()
        let filter = app.buttons["match-competition-filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5))
        filter.tap()
        func item(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }
        XCTAssertTrue(item("欧冠").waitForExistence(timeout: 5))
        XCTAssertTrue(item("中国足协杯").exists)
        item("中超").tap()
        XCTAssertTrue(app.staticTexts["数据源未接入"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["match-2010"].exists)
    }

    func testSidebarDatesHaveEqualWidthAndSpacing() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        launch()
        let yesterday = app.buttons["昨天"]
        let today = app.buttons["今天"]
        let tomorrow = app.buttons["明天"]
        XCTAssertTrue(yesterday.isHittable && today.isHittable && tomorrow.isHittable)
        XCTAssertTrue(today.isSelected)
        XCTAssertEqual(yesterday.frame.width, today.frame.width, accuracy: 2)
        XCTAssertEqual(today.frame.width, tomorrow.frame.width, accuracy: 2)
        XCTAssertEqual(today.frame.midX - yesterday.frame.midX, tomorrow.frame.midX - today.frame.midX, accuracy: 2)
        let sidebar = app.segmentedControls["sidebar-tabs"]
        XCTAssertEqual(yesterday.frame.minX + tomorrow.frame.maxX, 2 * sidebar.frame.midX, accuracy: 4)
        capture("00-sidebar-three-dates")
    }

    func testMatchDatesDetailAndStandings() {
        launch()
        XCTAssertTrue(app.buttons["今天"].isSelected)
        XCTAssertTrue(app.buttons["match-2010"].waitForExistence(timeout: 10))
        capture("01-today-light")
        app.buttons["昨天"].tap()
        XCTAssertTrue(app.buttons["match-1010"].waitForExistence(timeout: 10))
        capture("02-yesterday")
        app.buttons["明天"].tap()
        XCTAssertTrue(app.buttons["match-3010"].waitForExistence(timeout: 10))
        capture("03-tomorrow")
        app.buttons["match-3010"].tap()
        XCTAssertTrue(app.navigationBars["比赛详情"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.segmentedControls["real-match-panels"].exists)
        XCTAssertFalse(app.staticTexts["首发阵容"].exists)
        XCTAssertFalse(app.staticTexts["比赛事件"].exists)
        XCTAssertFalse(app.staticTexts["基础统计 · 主 / 客"].exists)
        if UIDevice.current.userInterfaceIdiom == .pad {
            let row = app.buttons["match-3010"]
            XCTAssertTrue(row.isHittable)
            XCTAssertTrue(app.segmentedControls["sidebar-tabs"].exists)
            let score = app.descendants(matching: .any).matching(identifier: "detail-score-3010").firstMatch
            XCTAssertTrue(score.waitForExistence(timeout: 10))
            XCTAssertLessThan(row.frame.maxX, score.frame.midX)
        }
        XCTAssertTrue(app.staticTexts["英超 · 第16轮"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "北京时间 ")).firstMatch.exists)
        capture("04-pregame-detail")
        returnToMatches()
        app.buttons["今天"].tap()
        XCTAssertTrue(app.buttons["match-2010"].waitForExistence(timeout: 10))
        app.buttons["match-2010"].tap()
        XCTAssertTrue(app.navigationBars["比赛详情"].waitForExistence(timeout: 10))
        let panels = app.segmentedControls["real-match-panels"]
        XCTAssertTrue(panels.waitForExistence(timeout: 10))
        revealText("进球与红牌")
        capture("matchday-01-key-events")
        panels.buttons["阵容"].tap()
        revealText("首发阵容")
        XCTAssertFalse(app.staticTexts["比赛事件"].exists)
        capture("matchday-02-lineups")
        // The test stays in the panel's top area after switching.
        panels.buttons["统计"].tap()
        revealText("基础统计 · 主 / 客")
        XCTAssertFalse(app.staticTexts["首发阵容"].exists)
        capture("matchday-03-statistics")
        returnToMatches()
        app.buttons["英超积分榜"].tap()
        XCTAssertTrue(app.staticTexts["总排名 · 示例节选"].waitForExistence(timeout: 10))
        let scroll = app.scrollViews["standings-scroll"]
        let arsenal = scroll.descendants(matching: .any).matching(identifier: "standings-team-101").firstMatch
        XCTAssertTrue(arsenal.waitForExistence(timeout: 10))
        let record = arsenal.value as? String
        XCTAssertEqual(record, "6场，5胜，1平，0负，净胜+10，16分")
        for title in ["排名", "球队", "场", "胜", "平", "负", "进:失", "净胜", "积分"] {
            let heading = scroll.staticTexts[title].firstMatch
            XCTAssertTrue(heading.isHittable, title)
            XCTAssertGreaterThanOrEqual(heading.frame.minX, scroll.frame.minX - 1)
            XCTAssertLessThanOrEqual(heading.frame.maxX, scroll.frame.maxX + 1)
        }
        let initial = arsenal.frame
        capture("06-standings-full")
        arsenal.swipeLeft()
        XCTAssertTrue(arsenal.isHittable)
        XCTAssertEqual(arsenal.frame.minX, initial.minX, accuracy: 1)
        XCTAssertEqual(arsenal.value as? String, record)
        arsenal.tap()
        XCTAssertTrue(arsenal.isHittable)
        app.segmentedControls.buttons["精简数据"].tap()
        XCTAssertFalse(scroll.staticTexts["进:失"].exists)
        app.segmentedControls.buttons["完整数据"].tap()
        XCTAssertTrue(scroll.staticTexts["进:失"].exists)
    }

    func testLaLigaDoubleDigitRanksStayInViewDuringHorizontalDrag() throws {
        // A labelled, offline excerpt exercises long names and two-digit ranks.
        let clubs = ["皇家马德里", "巴塞罗那", "马德里竞技"]
        let table: [[String: Any]] = clubs.enumerated().map { index, name in
            let rank = 10 + index
            let id = 201 + index
            return ["rank": rank, "team": ["id": id, "leagueID": 2,
                    "name": ["id": id, "officialName": name, "zhHansName": name]],
                    "played": 20, "won": 8, "drawn": 4, "lost": 8, "points": 28,
                    "goalsFor": 32 - index, "goalsAgainst": 29, "goalDifference": 3 - index]
        }
        let data = try JSONSerialization.data(withJSONObject: table)
        launch(standingsSample: String(decoding: data, as: UTF8.self))
        let link = app.buttons["西甲积分榜"]
        for _ in 0..<5 where !link.isHittable {
            let list = app.buttons["英超积分榜"]
            if list.isHittable { list.swipeUp() } else { app.swipeUp() }
        }
        XCTAssertTrue(link.isHittable)
        link.tap()
        let scroll = app.scrollViews["standings-scroll"]
        for (index, name) in clubs.enumerated() {
            let row = scroll.descendants(matching: .any).matching(identifier: "standings-team-\(201 + index)").firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertEqual(row.label, "第\(10 + index)名，\(name)")
            let before = row.frame
            row.swipeLeft()
            XCTAssertEqual(row.frame.minX, before.minX, accuracy: 1)
            XCTAssertGreaterThanOrEqual(row.frame.minX, scroll.frame.minX - 1)
            XCTAssertLessThanOrEqual(row.frame.maxX, scroll.frame.maxX + 1)
        }
        capture("standings-laliga-ranks-10-12")
    }

    func testColdFollowingAndDirectoryOfferRetryAndRestoreClickableDiskCache() {
        launch(followingOffline: true)
        selectTab("关注")
        let manage = app.buttons["following-manage-local"]
        let retry = app.buttons["重试"]
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        XCTAssertTrue(retry.waitForExistence(timeout: 20))
        capture("following-cold-retry")
        retry.tap()
        let schedules = app.staticTexts["近 7 天及未来 7 天"]
        XCTAssertTrue(schedules.waitForExistence(timeout: 5))
        manage.tap()
        XCTAssertTrue(app.navigationBars["管理球队"].waitForExistence(timeout: 5))
        XCTAssertTrue(retry.waitForExistence(timeout: 20))
        capture("directory-cold-retry")
        retry.tap()
        XCTAssertTrue(app.buttons["favorite-team-101"].waitForExistence(timeout: 5))
        app.terminate()

        launch(reset: false, followingOffline: true)
        selectTab("关注")
        XCTAssertTrue(app.staticTexts["近 7 天及未来 7 天"].waitForExistence(timeout: 5))
        let fixture = app.buttons["following-match-1010"]
        XCTAssertTrue(fixture.isHittable)
        capture("following-warm-relaunch")
        app.buttons["following-manage-local"].tap()
        let team = app.buttons["favorite-team-101"]
        XCTAssertTrue(team.waitForExistence(timeout: 5))
        XCTAssertEqual(team.value as? String, "已关注")
        team.tap()
        XCTAssertEqual(team.value as? String, "未关注")
        capture("directory-warm-relaunch")
        team.tap()
        app.buttons["完成"].tap()
        fixture.tap()
        XCTAssertTrue(app.navigationBars["比赛详情"].waitForExistence(timeout: 5))
    }
    func testFavoritesPersistAcrossRelaunchAndRemove() {
        launch()
        selectTab("关注")
        XCTAssertTrue(app.buttons["选择球队"].waitForExistence(timeout: 10))
        capture("07-following-empty")
        app.buttons["选择球队"].tap()
        let arsenal = app.buttons["favorite-team-101"]
        XCTAssertTrue(arsenal.waitForExistence(timeout: 10))
        arsenal.tap()
        XCTAssertEqual(arsenal.value as? String, "已关注")
        capture("08-team-selection")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.staticTexts["近 7 天及未来 7 天"].waitForExistence(timeout: 10))
        capture("09-following")
        app.terminate()
        launch(reset: false)
        selectTab("关注")
        let localCount = app.buttons["following-manage-local"]
        XCTAssertTrue(localCount.waitForExistence(timeout: 5))
        XCTAssertEqual(localCount.label, "已关注 1 支球队")
        XCTAssertTrue(app.staticTexts["近 7 天及未来 7 天"].waitForExistence(timeout: 10))
        app.buttons["管理球队"].tap()
        XCTAssertTrue(app.buttons["favorite-team-101"].waitForExistence(timeout: 10))
        app.buttons["favorite-team-101"].tap()
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["选择球队"].waitForExistence(timeout: 10))
    }
    func testVirtualMatchPreviewFromMore() {
        launch()
        selectTab("更多")
        app.buttons["最终版界面预览（虚拟数据）"].tap()
        XCTAssertTrue(app.navigationBars["虚拟数据演示"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["西甲 · 里亚索球场"].exists)
        let panels = app.segmentedControls["detail-panels"]
        XCTAssertTrue(panels.waitForExistence(timeout: 5))
        capture("12-virtual-events")
        panels.buttons["阵容"].tap()
        let teams = app.segmentedControls["lineup-teams"]
        XCTAssertTrue(teams.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["拉科鲁尼亚 · 4-2-3-1"].exists)
        capture("13-virtual-home-lineup")
        teams.buttons["巴塞罗那"].tap()
        XCTAssertTrue(app.staticTexts["巴塞罗那 · 4-3-3"].waitForExistence(timeout: 5))
        capture("14-virtual-away-lineup")
        panels.buttons["统计"].tap()
        XCTAssertTrue(app.staticTexts["基础统计 · 主 / 客"].waitForExistence(timeout: 5))
        capture("15-virtual-statistics")
    }

    func testPlayerProfilesFromTimelinePitchStartersAndBench() {
        launch()
        selectTab("更多")
        app.buttons["最终版界面预览（虚拟数据）"].tap()
        let venue = app.staticTexts["西甲 · 里亚索球场"]
        XCTAssertTrue(venue.waitForExistence(timeout: 10))
        let columnX = venue.frame.midX - app.frame.minX

        func open(_ identifier: String, name: String, screenshot: String? = nil) {
            let button = app.buttons[identifier].firstMatch
            let origin = app.coordinate(withNormalizedOffset: .zero)
            for _ in 0..<12 {
                if button.exists && button.isHittable { break }
                let start = origin.withOffset(CGVector(dx: columnX, dy: app.frame.height * 0.78))
                let end = origin.withOffset(CGVector(dx: columnX, dy: app.frame.height * 0.40))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
            XCTAssertTrue(button.isHittable, identifier)
            if identifier.hasPrefix("pitch-") { capture("16-formation-pitch") }
            button.tap()
            XCTAssertTrue(app.navigationBars["球员情报"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts[name].exists)
            XCTAssertTrue(app.staticTexts["虚拟数据演示"].exists)
            if let screenshot { capture(screenshot) }
            app.buttons["完成"].tap()
        }

        open("event-player-8110", name: "亚马尔", screenshot: "17-player-profile")
        open("event-player-8109", name: "莱万多夫斯基")
        app.segmentedControls["detail-panels"].buttons["阵容"].tap()
        open("pitch-player-56009", name: "奥巴梅扬")
        open("roster-player-56001", name: "帕雷尼奥")
        open("roster-player-56013", name: "埃尔顿·莱特")
    }

    func testTeamSearchFindsClubByLocalInitials() {
        launch()
        selectTab("关注")
        let manage = app.buttons["管理球队"]
        XCTAssertTrue(manage.waitForExistence(timeout: 10))
        manage.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("hjmdl")
        let real = app.buttons["favorite-team-201"]
        XCTAssertTrue(real.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["favorite-team-202"].exists)
        capture("zh-01-team-initials")
    }

    func testDarkAppearanceAndMoreScope() {
        launch(dark: true)
        XCTAssertTrue(app.buttons["match-2010"].waitForExistence(timeout: 10))
        capture("10-today-dark")
        selectTab("更多")
        for title in ["数据来源", "关于我们", "语言", "隐私政策"] {
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 10))
        }
        capture("11-more-dark")
    }
}
