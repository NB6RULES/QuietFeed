import XCTest

final class MusicChecks: XCTestCase {
    @MainActor func testOffline() throws {
        let app = XCUIApplication(bundleIdentifier:"com.nb6rules.quietfeed")
        app.launchArguments = ["-testClip","YES","-hasSeenSiteMenuTip","YES"]
        app.launch()
        let offline = app.buttons["Offline downloads"].firstMatch
        XCTAssertTrue(offline.waitForExistence(timeout:20))
        offline.tap()
        let clip = app.buttons["Sample clip"].firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout:8))
        clip.tap()
        sleep(6)
        print("MUSIC VIDEO hidden controls",app.buttons.allElementsBoundByIndex.map { $0.label })
        XCTAssertFalse(app.buttons["Done"].exists)
        XCTAssertFalse(app.buttons["Pause"].exists)
        app.coordinate(withNormalizedOffset:CGVector(dx:0.25,dy:0.35)).tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout:3))
        print("MUSIC VIDEO revealed controls",app.buttons.allElementsBoundByIndex.map { $0.label })
        app.terminate()
    }

    @MainActor func testSearch() throws {
        let app = XCUIApplication(bundleIdentifier:"com.nb6rules.quietfeed")
        app.launchArguments = ["-open","ytmusic","-hasSeenSiteMenuTip","YES","-showSiteMenuButton","YES"]
        app.launch()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout:30))
        // Check for the site's controls instead of assuming a load time.
        let next = web.buttons["Next"].firstMatch
        print("MUSIC regular page loaded", next.waitForExistence(timeout:45))
        app.buttons["Quiet Feed menu"].firstMatch.tap()
        let fresh = app.buttons["Try a fresh Music session"]
        XCTAssertTrue(fresh.waitForExistence(timeout:10))
        fresh.tap()
        sleep(4)
        print("MUSIC fresh session loaded", next.waitForExistence(timeout:45))
        web.coordinate(withNormalizedOffset:CGVector(dx:0.57,dy:0.04)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:6) || web.textFields.count > 0)
        print("MUSIC fresh search keyboard",app.keyboards.count,web.textFields.count)
        app.buttons["Quiet Feed menu"].firstMatch.tap()
        let restore = app.buttons["Return to saved session"]
        XCTAssertTrue(restore.waitForExistence(timeout:10))
        restore.tap()
        sleep(4)
        print("MUSIC restored session loaded",next.waitForExistence(timeout:45))
        web.coordinate(withNormalizedOffset:CGVector(dx:0.57,dy:0.04)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:6) || web.textFields.count > 0)
        print("MUSIC restored search keyboard",app.keyboards.count,web.textFields.count)
        app.terminate()
    }
}
