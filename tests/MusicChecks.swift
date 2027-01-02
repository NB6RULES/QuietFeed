import XCTest
final class MusicChecks: XCTestCase {
    @MainActor func testButtons() throws {
        let app = XCUIApplication(bundleIdentifier:"com.nb6rules.quietfeed")
        app.launchArguments = ["-open","ytmusic","-hasSeenSiteMenuTip","YES","-musicFixture","YES"]
        app.launch()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout:30))
        let button = web.buttons["Test song"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout:55))
        print("MUSIC initial",web.debugDescription.prefix(2400))
        button.tap()
        sleep(1)
        print("MUSIC tapped",web.debugDescription.prefix(2400))
        print("MUSIC received",web.staticTexts.allElementsBoundByIndex.map{$0.label})
        XCTAssertTrue(web.buttons["Test pause"].firstMatch.waitForExistence(timeout:6))
        sleep(1)
        print("MUSIC buttons after first tap",web.buttons.allElementsBoundByIndex.prefix(8).map{$0.label})
        web.buttons["Test pause"].firstMatch.tap()
        XCTAssertTrue(web.buttons["Test song"].firstMatch.waitForExistence(timeout:6))
        print("MUSIC Play and Pause succeeded while the page consumed touchend")
        web.buttons["Search"].firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:6) || web.textFields.count > 0)
        print("MUSIC Search with cancelled touchend",app.keyboards.count,web.textFields.count)
        app.terminate()
    }
}
