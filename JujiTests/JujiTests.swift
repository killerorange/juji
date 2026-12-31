import XCTest
@testable import Juji

/// 橘记逻辑单元测试（0.4.5 自动测试试点）。
/// 全部用临时目录注入，不碰真实数据；测试目标不进 Release IPA。
@MainActor
final class JujiTests: XCTestCase {
    private var tempDir: URL!
    private var store: NoteStore!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("juji-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir,
                                                withIntermediateDirectories: true)
        store = NoteStore(documentsURL: tempDir)
    }

    override func tearDown() async throws {
        store = nil
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: Date())!
    }

    private func stat(on date: Date) -> DailyStat? {
        store.effectiveStatsDays.first { $0.day == StatsMath.dayKey(for: date) }
    }

    private var totalWords: Int {
        store.effectiveStatsDays.reduce(0) { $0 + $1.wordDelta }
    }
    private var totalCreated: Int {
        store.effectiveStatsDays.reduce(0) { $0 + $1.createdCount }
    }

    /// 建一篇有内容的普通笔记并返回其 ID。
    private func makeNote(body: String) -> UUID {
        var note = store.createNote()
        note.body = body
        store.update(note)
        return note.id
    }

    // MARK: - 统计按日记日期计入

    func testDiaryStatsBucketByDiaryDate() {
        let id = makeNote(body: "补记的日记内容") // 7 字，今天编辑
        XCTAssertEqual(stat(on: Date())?.wordDelta, 7)
        XCTAssertEqual(totalWords, 7)
        XCTAssertEqual(totalCreated, 1)

        // 改到 3 天前：柱子移到那天，今天归零，总量不变（防双计）
        store.setDiaryDate(id: id, date: day(-3), scope: .normal)
        XCTAssertEqual(stat(on: day(-3))?.wordDelta, 7)
        XCTAssertEqual(stat(on: day(-3))?.createdCount, 1)
        XCTAssertEqual(stat(on: Date())?.wordDelta ?? 0, 0)
        XCTAssertEqual(totalWords, 7)
        XCTAssertEqual(totalCreated, 1)

        // 再改到 10 天前：柱子跟着移动
        store.setDiaryDate(id: id, date: day(-10), scope: .normal)
        XCTAssertEqual(stat(on: day(-10))?.wordDelta, 7)
        XCTAssertEqual(stat(on: day(-3))?.wordDelta ?? 0, 0)
        XCTAssertEqual(totalWords, 7)
    }

    func testCancelDiaryFallsBackToEditDay() {
        let id = makeNote(body: "日记五字正文") // 6 字
        store.setDiaryDate(id: id, date: day(-5), scope: .normal)
        XCTAssertEqual(stat(on: day(-5))?.wordDelta, 6)

        // 取消日记标记：回到编辑日（今天）口径，总量不变
        var note = store.note(id: id)!
        note.isDiary = false
        note.diaryDate = nil
        store.update(note)
        XCTAssertEqual(stat(on: Date())?.wordDelta, 6)
        XCTAssertEqual(stat(on: Date())?.createdCount, 1)
        XCTAssertEqual(stat(on: day(-5))?.wordDelta ?? 0, 0)
        XCTAssertEqual(totalWords, 6)
        XCTAssertEqual(totalCreated, 1)
    }

    func testNormalNoteStatsStayOnEditDay() {
        _ = makeNote(body: "普通笔记")
        XCTAssertEqual(stat(on: Date())?.wordDelta, 4)
        XCTAssertEqual(stat(on: Date())?.createdCount, 1)
    }

    // MARK: - 备份包校验

    func testBackupRestoreRoundTripAndBadPackageRejected() throws {
        _ = makeNote(body: "备份测试笔记")
        store.flush()
        let backupURL = try XCTUnwrap(store.makeBackup(includesPrivate: false))

        // 删掉笔记后恢复，笔记回来
        let id = store.notes[0].id
        store.delete(id: id)
        store.flush()
        XCTAssertTrue(store.notes.isEmpty)
        _ = try store.restoreBackup(from: backupURL)
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertEqual(store.notes.first?.body, "备份测试笔记")

        // 坏包（不是 zip）拒绝，现有数据不动
        let badURL = tempDir.appendingPathComponent("bad.zip")
        try Data("not a zip".utf8).write(to: badURL)
        XCTAssertThrowsError(try store.restoreBackup(from: badURL))
        XCTAssertEqual(store.notes.count, 1)

        // 篡改包（改一个字节破坏 CRC）拒绝，现有数据不动
        var tampered = try Data(contentsOf: backupURL)
        tampered[tampered.count / 2] ^= 0xFF
        let tamperedURL = tempDir.appendingPathComponent("tampered.zip")
        try tampered.write(to: tamperedURL)
        XCTAssertThrowsError(try store.restoreBackup(from: tamperedURL))
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertEqual(store.notes.first?.body, "备份测试笔记")
    }

    // MARK: - 私密加密往返

    func testPrivateVaultRoundTrip() throws {
        var note = Note()
        note.body = "私密账号内容"
        let url = tempDir.appendingPathComponent("private.json.enc")
        try PrivateVault.saveNotes([note], to: url)

        // 落盘是密文，不含明文
        let raw = try Data(contentsOf: url)
        XCTAssertNil(raw.range(of: Data("私密账号内容".utf8)))

        let loaded = try PrivateVault.loadNotes(from: url)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.body, "私密账号内容")

        // 文件不存在 = 空数组，不抛错
        let missing = tempDir.appendingPathComponent("missing.enc")
        XCTAssertEqual(try PrivateVault.loadNotes(from: missing).count, 0)

        // 损坏文件抛错，不返回空冒充
        let corrupt = tempDir.appendingPathComponent("corrupt.enc")
        try Data("JUJIgarbage".utf8).write(to: corrupt)
        XCTAssertThrowsError(try PrivateVault.loadNotes(from: corrupt))
    }

    // MARK: - 搜索不露私密

    func testSearchExcludesPrivateNotes() throws {
        _ = makeNote(body: "普通笔记含关键词苹果")
        // 私密笔记只存加密文件、不进 store.notes，搜索不应命中
        var secret = Note()
        secret.body = "私密笔记含关键词苹果"
        try PrivateVault.saveNotes(
            [secret], to: tempDir.appendingPathComponent("private.json.enc"))

        let results = store.searchNotes(query: "苹果")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.body, "普通笔记含关键词苹果")
        XCTAssertTrue(store.searchNotes(query: "不存在的词").isEmpty)
        XCTAssertTrue(store.searchNotes(query: "  ").isEmpty)
    }
}
