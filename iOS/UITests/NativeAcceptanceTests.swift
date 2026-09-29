import XCTest

// These are native simulator journeys, not tests of the web prototype.
@MainActor
final class NativeAcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private func launch(dark: Bool = false, reset: Bool = true) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing", dark ? "--ui-dark" : "--ui-light",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        if reset { app.launchArguments.append("--reset-ui-favorites") }
        app.launch()
        XCTAssertTrue(app.segmentedControls.buttons["今天"].waitForExistence(timeout: 15))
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
    func testMatchDatesDetailAndStandings() {
        launch()
        XCTAssertTrue(app.segmentedControls.buttons["今天"].isSelected)
        XCTAssertTrue(app.buttons["match-2010"].waitForExistence(timeout: 10))
        capture("01-today-light")
        app.segmentedControls.buttons["昨天"].tap()
        XCTAssertTrue(app.buttons["match-1010"].waitForExistence(timeout: 10))
        capture("02-yesterday")
        app.segmentedControls.buttons["明天"].tap()
        XCTAssertTrue(app.buttons["match-3010"].waitForExistence(timeout: 10))
        capture("03-tomorrow")
        app.buttons["match-3010"].tap()
        XCTAssertTrue(app.navigationBars["比赛详情"].waitForExistence(timeout: 10))
        revealText("首发阵容暂未公布")
        capture("04-pregame-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.segmentedControls.buttons["今天"].tap()
        XCTAssertTrue(app.buttons["match-2010"].waitForExistence(timeout: 10))
        app.buttons["match-2010"].tap()
        XCTAssertTrue(app.navigationBars["比赛详情"].waitForExistence(timeout: 10))
        revealText("比赛事件")
        capture("05-live-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["英超积分榜"].tap()
        XCTAssertTrue(app.staticTexts["积分榜 · 示例节选"].waitForExistence(timeout: 10))
        capture("06-standings")
    }
    func testFavoritesPersistAcrossRelaunchAndRemove() {
        launch()
        app.tabBars.buttons["关注"].tap()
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
        app.tabBars.buttons["关注"].tap()
        XCTAssertTrue(app.staticTexts["近 7 天及未来 7 天"].waitForExistence(timeout: 10))
        app.buttons["管理球队"].tap()
        XCTAssertTrue(app.buttons["favorite-team-101"].waitForExistence(timeout: 10))
        app.buttons["favorite-team-101"].tap()
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["选择球队"].waitForExistence(timeout: 10))
    }
    func testDarkAppearanceAndMoreScope() {
        launch(dark: true)
        XCTAssertTrue(app.buttons["match-2010"].waitForExistence(timeout: 10))
        capture("10-today-dark")
        app.tabBars.buttons["更多"].tap()
        for title in ["数据来源", "关于我们", "语言", "隐私政策"] {
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 10))
        }
        capture("11-more-dark")
    }
}
