import XCTest
final class MusicChecks: XCTestCase {
    @MainActor func testButtons() throws {
        let app = XCUIApplication(bundleIdentifier:"com.nb6rules.quietfeed")
        var results = [String]()
        for mode in ["page","isolated","page-simple","isolated-simple"] {
            app.launchArguments = ["-open","ytmusic","-hasSeenSiteMenuTip","YES","-musicFixture","YES","-checkMode",mode]
            app.launch()
            let web = app.webViews.firstMatch
            let button = web.buttons["Test song"].firstMatch
            guard button.waitForExistence(timeout:25) else { print("MUSIC missing",mode); app.terminate(); continue }
            button.tap()
            sleep(1)
            print("MUSIC received",mode,web.staticTexts.allElementsBoundByIndex.map{$0.label})
            let pause = web.buttons["Test pause"].firstMatch
            if pause.exists {
                pause.tap()
                let restored = button.waitForExistence(timeout:4)
                web.buttons["Search"].firstMatch.tap()
                let search = app.keyboards.firstMatch.waitForExistence(timeout:4) || web.textFields.count > 0
                print("MUSIC Play/Pause/Search",mode,restored,search)
                if restored && search { results.append(mode) }
            }
            app.terminate()
        }
        print("MUSIC completed",results)
        XCTAssertFalse(results.isEmpty)
    }
}
