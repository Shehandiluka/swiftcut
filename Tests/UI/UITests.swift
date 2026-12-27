import XCTest

final class UITests: XCTestCase {
    var app: XCUIApplication!
    func shot(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    func start(_ a: String...) { continueAfterFailure = false; app = XCUIApplication(); app.launchArguments = a; app.launch() }
    func tap(_ label: String) {
        let b = app.buttons[label].firstMatch
        for _ in 0..<6 where !(b.exists && b.frame.midX > 20 && b.frame.midX < app.frame.width - 20) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.94)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.94))) }
        XCTAssertTrue(b.waitForExistence(timeout: 5), label); b.tap()
    }
    func testEditorJourney() {
        start("-demo", "-sinhala")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 60)); sleep(4); shot("1-editor")
        app.buttons["play"].tap(); sleep(3); shot("2-playing"); app.buttons["play"].tap()
        app.otherElements["preview"].firstMatch.tap(); sleep(1); shot("3-clip")
        tap("Filters"); sleep(6); shot("4-filters"); app.buttons["දීප්ත"].firstMatch.tap(); app.buttons["done"].tap()
        XCTAssertTrue(app.buttons["undo"].isEnabled); app.buttons["undo"].tap()
        app.buttons["export"].tap(); sleep(1); shot("5-export"); app.buttons["runExport"].tap()
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 240)); sleep(2); shot("6-ready")
    }
    func testCaptionPanelAndText() {
        start("-demo", "-sinhala")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 60)); sleep(3)
        tap("Captions"); sleep(1); shot("7-captions"); app.buttons["done"].tap()
        tap("Canvas"); sleep(1); shot("8-canvas"); app.buttons["done"].tap()
        app.buttons["close"].tap(); sleep(2); shot("9-home")
        app.tabBars.buttons["Templates"].tap(); sleep(1); shot("10-templates")
        app.swipeUp(); sleep(1); shot("10b-templates"); app.swipeDown()
        app.buttons["learn"].tap(); sleep(1); shot("11-learn")
    }
    func testEmptyEnglish() {
        start("-english")
        app.buttons["new"].tap(); sleep(2); shot("12-empty")
    }
}
