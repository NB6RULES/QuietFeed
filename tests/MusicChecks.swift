import XCTest
final class MusicChecks: XCTestCase {
    @MainActor func testButtons() throws {
        let app = XCUIApplication(bundleIdentifier:"com.nb6rules.quietfeed")
        app.launchArguments = ["-open","ytmusic","-hasSeenSiteMenuTip","YES"]
        app.launch()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout:30))
        let button = web.buttons["Test song"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout:55))
        button.tap()
        XCTAssertTrue(web.buttons["Test pause"].firstMatch.waitForExistence(timeout:6))
        sleep(1)
        print("MUSIC buttons after first tap",web.buttons.allElementsBoundByIndex.prefix(8).map{$0.label})
        web.buttons["Test pause"].firstMatch.tap()
        XCTAssertTrue(web.buttons["Test song"].firstMatch.waitForExistence(timeout:6))
        print("MUSIC Play and Pause succeeded while the page consumed touchend")
        let next = web.buttons["Next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout:40))
        web.coordinate(withNormalizedOffset:CGVector(dx:0.57,dy:0.04)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:6) || web.textFields.count > 0)
        print("MUSIC live search with cancelled touchend",app.keyboards.count,web.textFields.count)
        app.terminate()
    }
}
