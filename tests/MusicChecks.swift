import XCTest

final class MusicChecks: XCTestCase {
    @MainActor func testSearch() throws {
        let app = XCUIApplication(bundleIdentifier:"com.nb6rules.quietfeed")
        for mode in ["normal","plain"] {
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
            if app.keyboards.count == 0 {
                first.tap()
                sleep(3)
                print("MUSIC",mode,"second tap",app.keyboards.count,web.textFields.count)
            }
            app.terminate()
        }
    }
}
