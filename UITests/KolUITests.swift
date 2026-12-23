import XCTest

final class KolUITests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    private func sample() throws -> String {
        // שניית שקט ב-WAV; שרת הדמה מחזיר טקסט קבוע
        var data = Data()
        func text(_ v: String) { data.append(contentsOf: v.utf8) }
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        text("RIFF"); u32(36 + 32000); text("WAVE"); text("fmt "); u32(16); u16(1); u16(1)
        u32(16000); u32(32000); u16(2); u16(16); text("data"); u32(32000)
        data.append(Data(count: 32000))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("s.wav")
        try data.write(to: url)
        return url.path
    }

    private func launch(api: String = "http://127.0.0.1:8765/ok", file: Bool = true) throws {
        app.launchEnvironment = ["KOL_RESET": "1", "KOL_API": api]
        if file { app.launchEnvironment["KOL_SAMPLE"] = try sample() }
        app.launch()
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func audit(_ name: String) {
        shot(name)
        do {
            try app.performAccessibilityAudit { issue in
                print("AUDIT \(name): \(issue.compactDescription) | \(issue.element?.label ?? "-")")
                return true // מדווחים, לא מפילים
            }
        } catch { print("AUDIT \(name): failed to run \(error)") }
    }

    private func has(_ part: String, _ wait: TimeInterval = 20) -> Bool {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", part)).firstMatch.waitForExistence(timeout: wait)
    }

    private func tap(_ label: String) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "missing button \(label)")
        for _ in 0..<5 where !button.isHittable { app.swipeUp() }
        button.tap()
    }

    func testDeclineSendsNothing() throws {
        try launch()
        XCTAssertTrue(has("נשלחת לתמלול בענן"))
        audit("1-consent")
        tap("לא עכשיו")
        XCTAssertTrue(has("ההקלטה לא נשלחה"))
    }

    func testAgreeTranscribeCopyRevoke() throws {
        try launch()
        tap("מסכימים, לתמלל")
        XCTAssertTrue(has("בדיקת תמלול"))
        audit("2-result")
        tap("להעתיק")
        XCTAssertTrue(app.buttons["לשתף"].exists, "no share button")
        tap("לבטל את האישור לתמלול בענן")
        XCTAssertFalse(app.buttons["לבטל את האישור לתמלול בענן"].waitForExistence(timeout: 2))
    }

    func testDailyLimitMessage() throws {
        try launch(api: "http://127.0.0.1:8765/limit")
        tap("מסכימים, לתמלל")
        XCTAssertTrue(has("תקרה היומית"))
    }

    func testNoNetworkMessage() throws {
        try launch(api: "http://127.0.0.1:1/x")
        tap("מסכימים, לתמלל")
        XCTAssertTrue(has("בדקו את החיבור", 60))
    }

    func testFilePickerOpens() throws {
        try launch(file: false)
        audit("3-home")
        tap("לבחור הקלטה")
        sleep(3)
        shot("4-picker")
    }

    func testSpeak() throws {
        try launch(file: false)
        app.tabBars.buttons["הקראה"].tap()
        let box = app.textViews.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["להקריא"].isEnabled)
        box.tap()
        box.typeText("shalom 123")
        audit("5-speak")
        XCTAssertTrue(app.buttons["להקריא"].isHittable, "speak button hidden by keyboard")
        tap("להקריא")
        tap("לעצור")
    }
}
