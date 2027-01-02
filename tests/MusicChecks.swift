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
        app.coordinate(withNormalizedOffset:CGVector(dx:0.25,dy:0.35)).tap()
        print("MUSIC VIDEO revealed controls",app.buttons.allElementsBoundByIndex.map { $0.label })
        app.terminate()
    }

    @MainActor func testSearch() throws {
        let app = XCUIApplication(bundleIdentifier:"com.nb6rules.quietfeed")
        for mode in ["normal","normal"] {
            app.launchArguments = ["-open","ytmusic","-musicCheck",mode,"-hasSeenSiteMenuTip","YES"]
            app.launch()
            let web = app.webViews.firstMatch
            guard web.waitForExistence(timeout:30) else { XCTFail("Web view missing"); return }
            sleep(17)
            print("MUSIC",mode,web.frame,web.buttons.allElementsBoundByIndex.prefix(10).map { ($0.label.prefix(24),$0.frame) })
            let first = web.coordinate(withNormalizedOffset:CGVector(dx:0.57,dy:0.04))
            first.tap()
            sleep(3)
            print("MUSIC",mode,"Search keyboard",app.keyboards.count,web.textFields.count,web.searchFields.count)
            XCTAssertTrue(app.keyboards.count > 0 || app.textFields.count > 0)
            if app.keyboards.count == 0 {
                first.tap()
                sleep(3)
                print("MUSIC",mode,"second tap",app.keyboards.count,web.textFields.count)
            }
            app.terminate()
        }
    }
}
