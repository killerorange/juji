import XCTest

/// 橘记模拟器 UI 测试（0.4.5 自动测试试点）。
/// 打开 App → 点「+」建笔记 → 输入 → 返回 → 切私密/设置 → 进统计页，
/// 每步截图以 XCTAttachment 附带（keepAlways），CI 里随 xcresult 上传，
/// 供 Muse 下载亲眼检查白屏/重叠/错位。
/// 真 Face ID、容器选文件、底栏玻璃闪动属真机/容器特有项，不在此测。
final class JujiUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testMainFlowWithScreenshots() {
        // 1) 笔记页首屏
        let addButton = app.buttons["newNoteButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10), "笔记页「+」按钮未出现")
        screenshot("01-notes-home")

        // 2) 点「+」建笔记并输入
        addButton.tap()
        let editor = app.textViews["noteBodyEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "编辑页正文框未出现")
        editor.tap()
        editor.typeText("自动测试笔记")
        screenshot("02-editor-typed")

        // 3) 返回列表，卡片应出现
        let back = app.navigationBars.buttons["笔记"]
        (back.exists ? back : app.navigationBars.buttons.firstMatch).tap()
        XCTAssertTrue(app.staticTexts["自动测试笔记"].waitForExistence(timeout: 10),
                      "返回后列表未出现新笔记卡片")
        screenshot("03-notes-after-create")

        // 4) 切私密页（未解锁锁屏，不做真 Face ID）
        app.tabBars.buttons["私密"].tap()
        screenshot("04-private-locked")

        // 5) 切设置页
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.staticTexts["数据备份"].waitForExistence(timeout: 10),
                      "设置页未出现")
        screenshot("05-settings")

        // 6) 进统计页
        app.swipeUp()
        let statsEntry = app.buttons.containing(
            NSPredicate(format: "label CONTAINS %@", "记录统计")).firstMatch
        XCTAssertTrue(statsEntry.waitForExistence(timeout: 10), "统计入口未出现")
        statsEntry.tap()
        XCTAssertTrue(app.staticTexts["记录统计"].waitForExistence(timeout: 10),
                      "统计页未出现")
        screenshot("06-stats")
    }
}
