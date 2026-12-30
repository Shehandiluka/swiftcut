import XCTest

final class UITests: XCTestCase {
    var app: XCUIApplication!
    func shot(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    /// Whether the middle of the screen holds a picture and not just black.
    func lit(_ why: String) {
        for _ in 0..<30 { if light() > 90 { return }; sleep(1) }
        XCTFail(why)
    }
    private func light() -> Int {
        guard let i = XCUIScreen.main.screenshot().image.cgImage, let g = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        let w = CGFloat(i.width), h = CGFloat(i.height), r = CGRect(x: w * 0.42, y: h * 0.2, width: w * 0.16, height: h * 0.05); guard let c = i.cropping(to: r) else { return 0 }
        g.interpolationQuality = .medium; g.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1)); let p = g.data!.assumingMemoryBound(to: UInt8.self); return Int(p[0]) + Int(p[1]) + Int(p[2])
    }
    func start(_ a: String...) { continueAfterFailure = false; app = XCUIApplication(); app.launchArguments = a; app.launch() }
    func tap(_ label: String) {
        let b = app.buttons[label].firstMatch
        for _ in 0..<6 where !(b.exists && b.frame.midX > 50 && b.frame.midX < app.frame.width - 20) {
            let left = b.exists && b.frame.midX <= 50
            app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.3 : 0.85, dy: 0.925)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.9 : 0.25, dy: 0.925))); usleep(700_000)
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
        app.buttons["back"].tap(); (app.buttons.matching(identifier: "joint").allElementsBoundByIndex.first { $0.frame.midX > 40 && $0.frame.midX < app.frame.width - 90 } ?? app.buttons["joint"].firstMatch).tap(); sleep(8); shot("10-transition"); app.buttons["done"].tap()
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
        app.tabBars.buttons["Templates"].tap(); sleep(12); shot("19-templates"); app.buttons["Festive"].firstMatch.tap(); sleep(2)
        for _ in 0..<4 where !app.buttons["උපන්දින සුබපැතුම්"].firstMatch.isHittable { app.swipeUp() }
        app.buttons["උපන්දින සුබපැතුම්"].firstMatch.tap(); sleep(9); shot("20-template")
    }
    func testNewTools() {
        start("-demo", "-sinhala")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 60)); sleep(4)
        tap("Stickers"); sleep(3); shot("30-stickers"); app.buttons["tab-Shapes"].tap(); sleep(2); shot("31-shapes"); app.buttons["tab-Party"].tap(); sleep(1); shot("32-emoji")
        app.buttons["tab-Sinhala"].tap(); app.buttons["එළකිරි!"].firstMatch.tap(); sleep(3); shot("33-sticker-added"); app.buttons["done"].tap()
        tap("Track"); sleep(2); shot("34-track"); app.buttons["done"].tap(); app.buttons["back"].tap()
        sleep(1); shot("34b-back"); tap("Captions"); sleep(2); if !app.buttons["editCaptions"].exists, app.buttons["done"].exists { app.buttons["done"].tap(); sleep(1); tap("Captions"); sleep(2) }; shot("34c-captions"); app.buttons["editCaptions"].tap(); sleep(2); shot("35-caption-list"); app.buttons["captionsDone"].tap(); sleep(1); app.buttons["done"].tap()
        tap("Canvas"); sleep(1); shot("36-canvas"); app.buttons["done"].tap()
        tap("Audio"); tap("Auto duck"); sleep(2); shot("37-duck")
    }
    func testSmart() {
        start("-demo", "-sinhala")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 60)); sleep(4); shot("40-tools")
        tap("One-tap"); sleep(1); shot("41-auto"); app.buttons["done"].tap()
        tap("Ask"); sleep(1); shot("42-ask"); app.buttons["කළු සුදු කරන්න"].firstMatch.tap(); sleep(2); shot("43-asked"); app.buttons["done"].tap()
        tap("Words"); sleep(2); app.buttons["කඳුකරේ"].firstMatch.tap(); app.buttons["බලන්න"].firstMatch.tap(); sleep(1); shot("44-words"); app.buttons["cutWords"].tap(); sleep(2); shot("45-words-cut"); app.buttons["wordsDone"].tap(); sleep(1)
        tap("Text"); tap("Translate"); sleep(1); shot("46-translate"); app.buttons["done"].tap(); tap("AI voice"); sleep(1); shot("47-ai-voice"); app.buttons["done"].tap(); app.buttons["back"].tap()
        tap("Edit"); tap("Retouch"); sleep(1); app.buttons["Natural"].tap(); sleep(1); shot("48-retouch"); app.buttons["done"].tap()
        tap("Remove"); sleep(1); shot("49-remove"); app.buttons["runErase"].tap(); sleep(3); let stop = app.buttons["නවත්තන්න"].firstMatch; for _ in 0..<60 where stop.exists { sleep(4) }; sleep(3); shot("50-removed"); app.buttons["back"].tap()
        tap("Audio"); tap("Music"); sleep(12); shot("51-music")
    }
    func testNewScreens() {
        start("-sinhala", "-nopicker")
        XCTAssertTrue(app.buttons["Ad maker"].waitForExistence(timeout: 30)); sleep(8); shot("52-home"); app.swipeUp(); sleep(4); shot("52b-home"); app.swipeDown(); app.swipeDown(); sleep(1)
        app.buttons["Ad maker"].tap(); sleep(2); shot("53-ad"); app.buttons["closeAd"].tap(); sleep(1)
        app.tabBars.buttons["Create"].tap(); sleep(1); shot("52c-create"); app.swipeUp(); app.buttons["Teleprompter"].tap(); sleep(3); if app.buttons["writeScript"].exists { app.buttons["writeScript"].tap(); sleep(1); app.textViews["script"].typeText("Welcome back. Today I will show you three easy ways to grow your little shop."); app.buttons["scriptDone"].tap(); sleep(1) }; shot("54-teleprompter"); app.buttons["closeCamera"].tap(); sleep(1)
        app.tabBars.buttons["Projects"].tap(); sleep(1); shot("55a-projects"); app.tabBars.buttons["Profile"].tap(); sleep(2); shot("55b-profile")
        app.buttons["privacy"].firstMatch.tap(); sleep(1); shot("55c-privacy"); app.navigationBars.buttons.firstMatch.tap(); sleep(1); app.buttons["settings"].firstMatch.tap(); sleep(1); shot("55-settings"); app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        app.tabBars.buttons["Templates"].tap(); sleep(15); shot("56-online-templates")
    }
    func testNewProjectEnglish() {
        start("-english", "-nopicker")
        app.buttons["new"].tap(); sleep(2); shot("21-empty"); app.buttons["close"].tap(); sleep(1); shot("22-home-english")
    }
    /// The vlog from the first question to a change.
    func testVlog() {
        start("-vlog", "-sinhala"); app.tabBars.buttons["Create"].tap(); app.buttons["createVlog"].tap()
        let next = app.buttons["vlogNext"]; XCTAssertTrue(next.waitForExistence(timeout: 90)); sleep(1); shot("60-vlog-length")
        for i in 1...4 { next.tap(); sleep(1); if i == 1 { app.buttons["දෙකම"].tap(); sleep(1) }; if i == 4 { sleep(1) }; shot("6\(i)-vlog-question") }
        next.tap(); sleep(1); app.textFields["vlogTitle"].tap(); app.textFields["vlogTitle"].typeText("Upcountry"); shot("65-vlog-words"); next.tap(); sleep(2); shot("66-vlog-making")
        XCTAssertTrue(app.buttons["vlogExport"].waitForExistence(timeout: 300)); lit("the vlog plays"); shot("67-vlog-review")
        app.buttons["16:9"].firstMatch.tap(); sleep(8); shot("68-vlog-wide"); app.buttons["9:16"].firstMatch.tap(); sleep(1)
        app.textFields["vlogAsk"].tap(); app.textFields["vlogAsk"].typeText("remove clip 2\n"); sleep(5); shot("69-vlog-changed"); XCTAssertTrue(app.buttons["vlogUndo"].exists)
        app.buttons["vlogEdit"].tap(); XCTAssertTrue(app.buttons["Export"].waitForExistence(timeout: 30)); sleep(10); shot("69b-vlog-editor"); if light() <= 90 { app.buttons["frameOn"].tap(); sleep(4); shot("69c-one-frame-on"); app.buttons["play"].firstMatch.tap(); sleep(6); shot("69d-playing"); XCTFail("the editor doesn't show the vlog") }
    }
    /// The feed, a motion template's own page, and a template made from a song.
    func testMotion() {
        start("-song", "-sinhala"); app.tabBars.buttons["Templates"].tap(); sleep(3); shot("70-motion-templates")
        app.buttons["feed"].tap(); XCTAssertTrue(app.buttons["feedClose"].waitForExistence(timeout: 10)); sleep(4); shot("71-feed"); app.swipeUp(); sleep(4); shot("72-feed-next")
        app.buttons["feedUse"].firstMatch.tap(); XCTAssertTrue(app.buttons["useTemplate"].waitForExistence(timeout: 15)); sleep(3); shot("73-motion-template")
    }
    func testSongTemplate() {
        start("-song", "-sinhala"); app.buttons["සින්දුවෙන්"].firstMatch.tap(); XCTAssertTrue(app.buttons["beatShuffle"].waitForExistence(timeout: 180)); sleep(12); shot("74-song-template")
        app.buttons["fit-0"].tap(); sleep(12); shot("76-song-fit")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap(); sleep(3)       // stands still, so a simulator without a graphics chip can answer
        app.buttons["beatMake"].tap(); XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 60)); sleep(8); shot("75-song-editor")
    }
}
