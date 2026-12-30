import XCTest

// These are native simulator journeys, not tests of the web prototype.
@MainActor
final class NativeAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private func launch(dark: Bool = false, reset: Bool = true, slowScores: Bool = false,
                        followingOffline: Bool = false, diagnosticSample: String? = nil,
                        standingsVisual: Bool = false) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing", dark ? "--ui-dark" : "--ui-light",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if reset { app.launchArguments.append("--reset-ui-favorites") }
        if slowScores { app.launchArguments.append("--ui-score-delay") }
        if followingOffline { app.launchArguments.append("--ui-following-offline") }
        if standingsVisual { app.launchArguments.append("--ui-standings-visual") }
        app.launchEnvironment["UI_DIAGNOSTIC_SAMPLE"] = diagnosticSample
        app.launch()
        XCTAssertTrue(app.buttons["今天"].waitForExistence(timeout: 15))
    }
    // Duo can put navigation controls in a vertical toolbar outside the navigation bar.
    private func selectTab(_ name: String) {
        if app.segmentedControls["sidebar-tabs"].exists {
            app.segmentedControls["sidebar-tabs"].buttons[name].tap()
            return
        }
        let button = app.tabBars.buttons[name]
        if button.exists { button.tap(); return }
        let target = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        if !target.exists {
            print(app.debugDescription)
        }
        target.tap()
    }
    private func returnToMatches() {
        if app.buttons["今天"].exists && app.buttons["今天"].isHittable { return }
        let systemBack = app.buttons.matching(NSPredicate(
            format: "identifier == 'BackButton' OR label IN %@", ["返回", "Back", "比分"]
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
        XCTAssertFalse(refresh.exists)
        XCTAssertTrue(liveMatch.exists)
        XCTAssertFalse(skeleton.exists)
        capture("score-03-foreground-refresh")
        XCTAssertFalse(refresh.exists)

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
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "score-refresh-in-place").firstMatch.exists)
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
        selectTab("关注球队")
        XCTAssertTrue(app.staticTexts["近 7 天及未来 7 天"].waitForExistence(timeout: 10))
        selectTab("比分")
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
        XCTAssertEqual(filter.value as? String, "已关闭")
        filter.tap()
        capture("live-filter-after-enable")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "已开启"), object: filter)
        wait(for: [enabled], timeout: 6)
        XCTAssertTrue(live.waitForExistence(timeout: 6))
        XCTAssertTrue(upcoming.waitForNonExistence(timeout: 6))
        app.buttons["昨天"].tap()
        XCTAssertTrue(app.staticTexts["暂无进行中的比赛"].waitForExistence(timeout: 10))
        filter.tap()
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "已关闭"), object: filter)
        wait(for: [disabled], timeout: 6)
        XCTAssertTrue(app.buttons["match-1010"].waitForExistence(timeout: 10))
    }

    func testBlankSpaceSwipesChangeDaysInBothDirections() {
        launch()
        let start = app.buttons["今天"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        let competition = app.buttons["match-competition-filter"]
        let live = app.buttons["match-live-filter"]
        XCTAssertTrue(competition.waitForExistence(timeout: 12) && live.waitForExistence(timeout: 12))
        let left = competition.frame
        let right = live.frame
        XCTAssertGreaterThan(right.minX - left.maxX, 8, "保留筛选按钮之间真正可滑动的空白")
        let origin = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: (left.maxX + right.minX) / 2 - app.frame.minX, dy: left.midY - app.frame.minY)
        )
        origin.press(forDuration: 0.03, thenDragTo: origin.withOffset(CGVector(dx: -95, dy: 0)))
        XCTAssertTrue(app.buttons["明天"].isSelected)
        origin.press(forDuration: 0.03, thenDragTo: origin.withOffset(CGVector(dx: 95, dy: 0)))
        XCTAssertTrue(start.isSelected)
    }

    func testMatchCalendarReturnsToTodayFromYesterday() {
        launch()
        app.buttons["昨天"].tap()
        XCTAssertTrue(app.buttons["match-1010"].waitForExistence(timeout: 10))
        let calendar = app.buttons["昨天"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        calendar.press(forDuration: 0.8)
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
        XCTAssertFalse(app.buttons["英超积分榜"].exists)
        selectTab("积分榜")
        XCTAssertTrue(app.staticTexts["总排名 · 示例节选"].waitForExistence(timeout: 10))
        let scroll = app.scrollViews["standings-scroll"]
        let arsenal = scroll.descendants(matching: .any).matching(identifier: "standings-team-101").firstMatch
        XCTAssertTrue(arsenal.waitForExistence(timeout: 10))
        let record = arsenal.value as? String
        XCTAssertEqual(record, "6场，5胜，1平，0负，净胜+10，16分")
        for title in ["#", "球队", "场", "胜", "平", "负", "进失", "净", "分"] {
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
        app.segmentedControls.buttons["精简"].tap()
        XCTAssertTrue(scroll.staticTexts["进失"].exists)
        app.segmentedControls.buttons["完整"].tap()
        XCTAssertTrue(scroll.staticTexts["进失"].exists)
        let digits = app.scrollViews["standings-details"]
        XCTAssertTrue(digits.waitForExistence(timeout: 5))
        digits.swipeRight()
        XCTAssertTrue(scroll.staticTexts["黄牌"].firstMatch.isHittable)
        XCTAssertTrue(scroll.staticTexts["红牌"].firstMatch.isHittable)
        XCTAssertEqual(arsenal.frame.minX, initial.minX, accuracy: 1)
        digits.swipeLeft()
        XCTAssertTrue(scroll.staticTexts["进失"].firstMatch.isHittable)
    }

    // Render small original shield marks in memory so AsyncImage can be exercised offline.
    private func diagnosticSample(visual: Bool = false, english: Bool = false) throws -> String {
        var clubs = [(86, "Real Madrid", "皇家马德里", UIColor.systemIndigo),
                     (81, "Barcelona", "巴塞罗那", UIColor.systemRed),
                     (78, "Atlético Madrid", "马德里竞技", UIColor.systemGreen)]
        if visual {
            clubs = [clubs[1], clubs[0], clubs[2]] +
                [(95, "Valencia", "瓦伦西亚", .systemOrange),
                 (92, "Real Sociedad", "皇家社会", .systemBlue),
                 (90, "Real Betis", "皇家贝蒂斯", .systemGreen),
                 (77, "Athletic Club", "毕尔巴鄂竞技", .systemRed),
                 (559, "Sevilla", "塞维利亚", .systemPink),
                 (94, "Villarreal", "比利亚雷亚尔", .systemYellow),
                 (558, "Celta de Vigo", "塞尔塔", .systemCyan),
                 (299, "Getafe", "赫塔费", .systemBlue),
                 (87, "Rayo Vallecano", "巴列卡诺", .systemRed)]
        }
        if english {
            clubs = [(57, "Arsenal", "阿森纳", .systemRed),
                     (65, "Manchester City", "曼城", .systemCyan),
                     (64, "Liverpool", "利物浦", .systemRed),
                     (61, "Chelsea", "切尔西", .systemBlue),
                     (67, "Newcastle United", "纽卡斯尔联", .systemGray),
                     (58, "Aston Villa", "阿斯顿维拉", .systemPurple),
                     (66, "Manchester United", "曼联", .systemRed),
                     (73, "Tottenham Hotspur", "托特纳姆热刺", .systemIndigo),
                     (397, "Brighton", "布莱顿", .systemBlue),
                     (351, "Crystal Palace", "水晶宫", .systemBlue),
                     (62, "Everton", "埃弗顿", .systemBlue),
                     (402, "Brentford", "布伦特福德", .systemRed),
                     (1044, "Bournemouth", "伯恩茅斯", .systemRed),
                     (63, "Fulham", "富勒姆", .systemGray),
                     (354, "Nottingham Forest", "诺丁汉森林", .systemRed),
                     (563, "West Ham United", "西汉姆联", .systemPurple),
                     (76, "Wolverhampton", "狼队", .systemOrange),
                     (341, "Leeds United", "利兹联", .systemYellow),
                     (71, "Sunderland", "桑德兰", .systemRed),
                     (328, "Burnley", "伯恩利", .systemPurple)]
        }
        let fixtureLeague = english ? 1 : 2
        let teams: [[String: Any]] = try clubs.map { id, english, chinese, color in
            let image = UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { _ in
                let shield = UIBezierPath()
                shield.move(to: CGPoint(x: 2, y: 2))
                for point in [CGPoint(x: 20, y: 2), CGPoint(x: 19, y: 14),
                              CGPoint(x: 11, y: 21), CGPoint(x: 3, y: 14)] { shield.addLine(to: point) }
                shield.close()
                color.setFill()
                shield.fill()
                UIColor.white.setFill()
                UIBezierPath(rect: CGRect(x: 9, y: 5, width: 4, height: 9)).fill()
            }
            let png = try XCTUnwrap(image.pngData())
            return ["id": id, "leagueID": fixtureLeague, "crestURL": "data:image/png;base64," + png.base64EncodedString(),
                    "name": ["id": id, "officialName": english, "zhHansName": chinese]]
        }
        let table: [[String: Any]] = teams.enumerated().map { index, team in
            if visual || english {
                let wins = english ? max(1, 16 - index) : 15 - index
                let draws = english ? max(0, min(4, 19 - index)) : 4
                let forGoals = 49 - index * 2
                let againstGoals = 19 + index
                var row: [String: Any] = ["rank": index + 1, "team": team, "played": 20,
                    "won": wins, "drawn": draws, "lost": 20 - wins - draws,
                    "points": wins * 3 + draws, "goalsFor": forGoals, "goalsAgainst": againstGoals,
                    "goalDifference": forGoals - againstGoals, "seasonLabel": "2026/27"]
                row["competitionEmblem"] = teams.first?["crestURL"]
                return row
            }
            return ["rank": 10 + index, "team": team, "played": 20, "won": 8, "drawn": 4, "lost": 8,
                    "points": 28, "goalsFor": 32 - index, "goalsAgainst": 29, "goalDifference": 3 - index]
        }
        let now = Date().timeIntervalSinceReferenceDate
        let match: [String: Any] = ["id": 900057, "leagueID": fixtureLeague, "home": teams[0], "away": teams[1],
                                    "kickoff": now, "status": "finished", "score": ["home": 2, "away": 1],
                                    "updatedAt": now]
        let payload: [String: Any] = ["standings": table, "detail": ["match": match, "statistics": [],
                                                                     "lineups": [], "events": []]]
        return String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
    }

    func testPremierLeagueStandingsPortraitCompositionAndBaselineZones() throws {
        launch(diagnosticSample: try diagnosticSample(english: true), standingsVisual: true)
        selectTab("积分榜")
        let scroll = app.scrollViews["standings-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 8))
        func row(_ id: Int) -> XCUIElement {
            scroll.descendants(matching: .any).matching(identifier: "standings-team-\(id)").firstMatch
        }
        let first = row(57)
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["界面验收样例 · 非真实积分"].exists)
        XCTAssertTrue((first.value as? String)?.contains("欧洲冠军联赛区") == true)
        XCTAssertTrue((row(67).value as? String)?.contains("欧洲联赛区") == true)
        XCTAssertFalse((row(58).value as? String)?.contains("区") == true)
        // A portrait tablet standings page must own the width instead of leaving a permanent split.
        if app.frame.height > app.frame.width && app.segmentedControls["sidebar-tabs"].exists {
            XCTAssertGreaterThan(scroll.frame.width, app.frame.width * 0.88)
            XCTAssertTrue(row(351).isHittable)
        }
        capture("standings-v3-premier-top")
        XCTAssertTrue(row(328).exists)
        for _ in 0..<5 {
            if app.staticTexts["共 20 支球队"].isHittable { break }
            scroll.swipeUp()
        }
        XCTAssertTrue(row(341).isHittable && row(328).isHittable)
        XCTAssertTrue((row(341).value as? String)?.contains("降级区") == true)
        XCTAssertTrue((row(328).value as? String)?.contains("降级区") == true)
        XCTAssertTrue(app.staticTexts["欧洲冠军联赛"].isHittable)
        XCTAssertTrue(app.staticTexts["欧洲联赛"].isHittable)
        XCTAssertTrue(app.staticTexts["降级"].isHittable)
        XCTAssertTrue(app.staticTexts["欧战区按基础名额示意，实际资格以官方为准"].isHittable)
        capture("standings-v3-premier-legend")
    }

    func testStandingsVisualReviewShowsFullAndCompactFirstFold() throws {
        launch(diagnosticSample: try diagnosticSample(visual: true), standingsVisual: true)
        selectTab("积分榜")
        let picker = app.buttons["standings-league-picker"]
        if picker.exists { picker.tap() }
        let laLiga = app.descendants(matching: .any).matching(identifier: "standings-league-2").firstMatch
        XCTAssertTrue(laLiga.waitForExistence(timeout: 6))
        laLiga.tap()
        let scroll = app.scrollViews["standings-scroll"]
        let first = scroll.descendants(matching: .any).matching(identifier: "standings-team-81").firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["西班牙 · 2026/27 赛季"].exists)
        XCTAssertTrue(app.staticTexts["界面验收样例 · 非真实积分"].exists)
        let ninth = scroll.descendants(matching: .any).matching(identifier: "standings-team-94").firstMatch
        XCTAssertTrue(ninth.isHittable)
        XCTAssertEqual(first.value as? String, "20场，15胜，4平，1负，进49球，失19球，净胜+30，49分")
        capture("standings-redesign-laliga-full")
        app.segmentedControls.buttons["精简"].tap()
        XCTAssertEqual(first.value as? String, "20场，15胜，4平，1负，进49球，失19球，净胜+30，49分")
        XCTAssertTrue(ninth.isHittable)
        capture("standings-redesign-laliga-compact")
        XCTAssertFalse((first.value as? String)?.contains("欧洲冠军联赛区") == true)
        for _ in 0..<3 {
            if app.staticTexts["共 12 支球队"].isHittable { break }
            scroll.swipeUp()
        }
        XCTAssertTrue(app.staticTexts["共 12 支球队"].isHittable)
        XCTAssertFalse(app.staticTexts["欧战区按基础名额示意，实际资格以官方为准"].exists)
        capture("standings-v3-short-league-end")
    }

    func testLaLigaDoubleDigitRanksStayInViewDuringHorizontalDrag() throws {
        launch(diagnosticSample: try diagnosticSample())
        XCTAssertFalse(app.buttons["西甲积分榜"].exists)
        selectTab("积分榜")
        let picker = app.buttons["standings-league-picker"]
        if picker.exists { picker.tap() }
        let laLigaID = app.descendants(matching: .any).matching(identifier: "standings-league-2").firstMatch
        let laLigaTitle = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "西甲")).firstMatch
        let laLiga = laLigaID.exists ? laLigaID : laLigaTitle
        XCTAssertTrue(laLiga.waitForExistence(timeout: 5))
        laLiga.tap()
        let scroll = app.scrollViews["standings-scroll"]
        XCTAssertTrue(scroll.staticTexts["总排名"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["演示数据 · 非真实赛况 · 北京时间"].exists)
        let rows = [86, 81, 78].map { id in
            scroll.descendants(matching: .any).matching(identifier: "standings-team-\(id)").firstMatch
        }
        let names = ["皇家马德里", "巴塞罗那", "马德里竞技"]
        let bounds = rows.map(\.frame)
        func checkRows() {
            for (index, row) in rows.enumerated() {
                XCTAssertTrue(row.isHittable)
                XCTAssertEqual(row.label, "第\(10 + index)名，\(names[index])")
                XCTAssertEqual(row.value as? String, "20场，8胜，4平，8负，进\(32-index)球，失29球，净胜+\(3-index)，28分")
                XCTAssertEqual(row.frame.minX, bounds[index].minX, accuracy: 1)
                XCTAssertGreaterThanOrEqual(row.frame.minX, scroll.frame.minX - 1)
                XCTAssertLessThanOrEqual(row.frame.maxX, scroll.frame.maxX + 1)
            }
        }
        checkRows()
        capture("standings-laliga-before")
        rows[1].swipeLeft()
        checkRows()
        capture("standings-laliga-after")
    }

    func testColdFollowingAndDirectoryOfferRetryAndRestoreClickableDiskCache() throws {
        let sample = try diagnosticSample()
        launch(followingOffline: true, diagnosticSample: sample)
        selectTab("关注球队")
        let manage = app.buttons["following-manage-local"]
        let fixtureID = "following-match-900057"
        let teamID = "favorite-team-86"
        func recover(_ name: String, absent element: XCUIElement) {
            XCTAssertTrue(app.staticTexts["等待数据源超时，请重试"].waitForExistence(timeout: 20))
            XCTAssertFalse(element.exists)
            capture(name + "-timeout")
            app.buttons["重试"].tap()
            XCTAssertTrue(app.staticTexts["暂时无法加载，请重试"].waitForExistence(timeout: 5))
            XCTAssertFalse(element.exists)
            capture(name + "-failure")
            app.buttons["重试"].tap()
            XCTAssertTrue(element.waitForExistence(timeout: 5))
            capture(name + "-recovered")
        }
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["演示数据 · 非真实赛况 · 北京时间"].exists)
        recover("following-cold", absent: app.buttons[fixtureID])
        manage.tap()
        XCTAssertTrue(app.navigationBars["管理球队"].waitForExistence(timeout: 5))
        recover("directory-cold", absent: app.buttons[teamID])
        app.terminate()

        launch(reset: false, followingOffline: true, diagnosticSample: sample)
        selectTab("关注球队")
        let fixture = app.buttons[fixtureID]
        XCTAssertTrue(fixture.waitForExistence(timeout: 5))
        XCTAssertTrue(fixture.isHittable)
        capture("following-warm-relaunch")
        app.buttons["following-manage-local"].tap()
        let team = app.buttons[teamID]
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
        selectTab("关注球队")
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
        selectTab("关注球队")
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
        XCTAssertFalse(app.buttons["roster-player-56001"].exists)
        open("pitch-player-56001", name: "帕雷尼奥")
        open("roster-player-56013", name: "埃尔顿·莱特")
    }

    func testTeamSearchFindsClubByLocalInitials() {
        launch()
        selectTab("关注球队")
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

    func testTabsKeepSelectedDate() {
        launch()
        app.buttons["昨天"].tap()
        XCTAssertTrue(app.buttons["match-1010"].waitForExistence(timeout: 10))
        for tab in ["关注球队", "积分榜", "更多", "比分"] {
            selectTab(tab)
            capture("page-" + tab)
        }
        XCTAssertTrue(app.buttons["昨天"].isSelected)
        XCTAssertTrue(app.buttons["match-1010"].waitForExistence(timeout: 10))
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
