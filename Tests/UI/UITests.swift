import XCTest

final class UITests: XCTestCase {
    var app: XCUIApplication!
    func shot(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    func start(_ a: String...) { continueAfterFailure = false; app = XCUIApplication(); app.launchArguments = a; app.launch() }
    func tap(_ label: String) {
        let b = app.buttons[label].firstMatch
        for _ in 0..<6 where !(b.exists && b.frame.midX > 50 && b.frame.midX < app.frame.width - 20) {
            let left = b.exists && b.frame.midX <= 50
            app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.3 : 0.85, dy: 0.925)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.9 : 0.25, dy: 0.925)))
        }
        XCTAssertTrue(b.waitForExistence(timeout: 5), label); b.tap()
    }
    func testEditorJourney() {
        start("-demo", "-sinhala")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 60)); sleep(5); shot("01-editor")
        app.buttons["play"].tap(); sleep(3); shot("02-playing"); app.buttons["play"].tap()
        tap("Effects"); sleep(9); shot("03-effects"); app.buttons["done"].tap()
        tap("Edit"); sleep(1); shot("04-clip")
        tap("Filters"); sleep(5); shot("05-filters"); app.buttons["Moody"].firstMatch.tap(); sleep(1); app.buttons["done"].tap()
        XCTAssertTrue(app.buttons["undo"].isEnabled)
        tap("Adjust"); sleep(1); shot("06-adjust"); app.buttons["tab-HSL"].tap(); sleep(1); shot("07-hsl"); app.buttons["tab-Curves"].tap(); sleep(1); shot("08-curves"); app.buttons["done"].tap()
        tap("Mask"); app.buttons["Circle"].firstMatch.tap(); sleep(2); shot("09-mask"); app.buttons["done"].tap(); app.buttons["undo"].tap()
        app.buttons["back"].tap(); app.buttons["joint"].firstMatch.tap(); sleep(8); shot("10-transition"); app.buttons["done"].tap()
        app.buttons["export"].tap(); sleep(1); shot("11-export"); app.buttons["runExport"].tap()
        XCTAssertTrue(app.buttons["save"].waitForExistence(timeout: 400)); sleep(2); shot("12-ready")
    }
    func testPanels() {
        start("-demo", "-sinhala")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 60)); sleep(4)
        tap("Captions"); sleep(7); shot("13-captions"); app.buttons["done"].tap()
        tap("Text"); sleep(1); shot("14-text-group"); tap("Add text"); sleep(7); shot("15-text")
        app.buttons["done"].tap(); sleep(3); shot("15b-text")
        app.buttons["done"].tap(); tap("Style"); sleep(8); shot("16-style"); app.buttons["done"].tap(); app.buttons["back"].tap()
        if app.buttons["back"].exists { app.buttons["back"].tap() }
        tap("Audio"); tap("Sound FX"); sleep(1); shot("17-sfx"); app.buttons["done"].tap(); app.buttons["back"].tap()
        app.buttons["close"].tap(); sleep(3); shot("18-home")
        app.tabBars.buttons["Templates"].tap(); sleep(20); shot("19-templates")
        app.buttons["උපන්දින සුබපැතුම්"].firstMatch.tap(); sleep(9); shot("20-template")
    }
    func testNewTools() {
        start("-demo", "-sinhala")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 60)); sleep(4)
        tap("Stickers"); sleep(3); shot("30-stickers"); app.buttons["tab-Shapes"].tap(); sleep(2); shot("31-shapes"); app.buttons["tab-Party"].tap(); sleep(1); shot("32-emoji")
        app.buttons["tab-Sinhala"].tap(); app.buttons["එළකිරි!"].firstMatch.tap(); sleep(3); shot("33-sticker-added"); app.buttons["done"].tap()
        tap("Track"); sleep(2); shot("34-track"); app.buttons["done"].tap(); app.buttons["back"].tap()
        tap("Captions"); sleep(2); app.buttons["editCaptions"].tap(); sleep(2); shot("35-caption-list"); app.buttons["captionsDone"].tap(); sleep(1); app.buttons["done"].tap()
        tap("Canvas"); sleep(1); shot("36-canvas"); app.buttons["done"].tap()
        tap("Audio"); tap("Auto duck"); sleep(2); shot("37-duck")
    }
    func testNewProjectEnglish() {
        start("-english", "-nopicker")
        app.buttons["new"].tap(); sleep(2); shot("21-empty"); app.buttons["close"].tap(); sleep(1); shot("22-home-english")
    }
}
