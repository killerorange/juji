import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 分享

struct ShareFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - ZIP（stored 无压缩，零第三方依赖）
// 备份/全量导出共用。图片本身已是 JPEG，stored 几乎不亏体积，
// 且格式简单可控；恢复只认本 App 写出的 stored 包，校验不过不替换数据。

enum ZipArchive {
    struct Entry {
        let path: String
        let data: Data
    }

    enum ZipError: LocalizedError {
        case notZip, unsupportedCompression(String), corrupt(String), unsafePath(String)
        var errorDescription: String? {
            switch self {
            case .notZip: return "这不是橘记的备份文件（找不到 zip 目录）。"
            case .unsupportedCompression(let p): return "备份里的 \(p) 用了橘记不支持的压缩方式，无法恢复。"
            case .corrupt(let p): return "备份文件损坏（\(p) 校验不过），没有恢复，现有数据未动。"
            case .unsafePath(let p): return "备份里有不安全的路径（\(p)），已拒绝恢复。"
            }
        }
    }

    static func write(entries: [Entry]) -> Data {
        var out = Data()
        var central = Data()
        for entry in entries {
            let name = Data(entry.path.utf8)
            let crc = crc32(entry.data)
            let offset = UInt32(out.count)
            out.appendLE(UInt32(0x04034b50))       // local file header
            out.appendLE(UInt16(20))               // version needed
            out.appendLE(UInt16(0x0800))           // UTF-8 文件名标志
            out.appendLE(UInt16(0))                // stored
            out.appendLE(UInt16(0)); out.appendLE(UInt16(0)) // 时间/日期
            out.appendLE(crc)
            out.appendLE(UInt32(entry.data.count))
            out.appendLE(UInt32(entry.data.count))
            out.appendLE(UInt16(name.count))
            out.appendLE(UInt16(0))                // extra 长度
            out.append(name)
            out.append(entry.data)

            central.appendLE(UInt32(0x02014b50))   // central directory
            central.appendLE(UInt16(20)); central.appendLE(UInt16(20))
            central.appendLE(UInt16(0x0800))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0)); central.appendLE(UInt16(0))
            central.appendLE(crc)
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt32(entry.data.count))
            central.appendLE(UInt16(name.count))
            central.appendLE(UInt16(0)); central.appendLE(UInt16(0)); central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt32(0))
            central.appendLE(offset)
            central.append(name)
        }
        let centralOffset = UInt32(out.count)
        out.append(central)
        out.appendLE(UInt32(0x06054b50))           // end of central directory
        out.appendLE(UInt16(0)); out.appendLE(UInt16(0))
        out.appendLE(UInt16(entries.count)); out.appendLE(UInt16(entries.count))
        out.appendLE(UInt32(central.count))
        out.appendLE(centralOffset)
        out.appendLE(UInt16(0))
        return out
    }

    static func read(_ data: Data) throws -> [Entry] {
        let bytes = [UInt8](data)
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        func u32(_ i: Int) -> Int {
            Int(bytes[i]) | Int(bytes[i + 1]) << 8 | Int(bytes[i + 2]) << 16 | Int(bytes[i + 3]) << 24
        }
        // 从尾部找 EOCD
        guard bytes.count >= 22 else { throw ZipError.notZip }
        var eocd = -1
        var i = bytes.count - 22
        while i >= 0 {
            if u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }
        let count = u16(eocd + 10)
        var cursor = u32(eocd + 16)
        var entries: [Entry] = []
        for _ in 0..<count {
            guard cursor + 46 <= bytes.count, u32(cursor) == 0x02014b50 else {
                throw ZipError.corrupt("目录")
            }
            let method = u16(cursor + 10)
            let crc = u32(cursor + 16)
            let size = u32(cursor + 24)
            let nameLen = u16(cursor + 28)
            let extraLen = u16(cursor + 30)
            let commentLen = u16(cursor + 32)
            let localOffset = u32(cursor + 42)
            guard cursor + 46 + nameLen <= bytes.count else { throw ZipError.corrupt("目录") }
            let name = String(decoding: bytes[(cursor + 46)..<(cursor + 46 + nameLen)], as: UTF8.self)
            guard !name.contains(".."), !name.hasPrefix("/") else { throw ZipError.unsafePath(name) }
            guard method == 0 else { throw ZipError.unsupportedCompression(name) }
            // local header
            guard localOffset + 30 <= bytes.count, u32(localOffset) == 0x04034b50 else {
                throw ZipError.corrupt(name)
            }
            let localNameLen = u16(localOffset + 26)
            let localExtraLen = u16(localOffset + 28)
            let dataStart = localOffset + 30 + localNameLen + localExtraLen
            guard dataStart + size <= bytes.count else { throw ZipError.corrupt(name) }
            let payload = Data(bytes[dataStart..<(dataStart + size)])
            guard Int(crc32(payload)) == crc else { throw ZipError.corrupt(name) }
            entries.append(Entry(path: name, data: payload))
            cursor += 46 + nameLen + extraLen + commentLen
        }
        return entries
    }

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF)); append(UInt8(value >> 8))
    }
    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF)); append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF)); append(UInt8(value >> 24))
    }
}

// MARK: - Markdown 导出

enum MarkdownExporter {
    /// 单篇 Markdown。图片用相对路径 images/<noteID>/<文件名> 引用：
    /// 全量导出 zip 里图片按此路径打包，解压后引用有效；
    /// 单篇 .md 不带图片文件，文末会注明。
    static func markdown(for note: Note, tags: [Tag]) -> String {
        var lines: [String] = []
        lines.append("# \(note.displayTitle)")
        lines.append("")
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        var meta = "创建于 \(f.string(from: note.createdAt)) · 更新于 \(f.string(from: note.updatedAt))"
        if note.isDiary {
            let d = DateFormatter(); d.locale = Locale(identifier: "zh_CN"); d.dateFormat = "yyyy-MM-dd"
            meta += " · 日记 \(d.string(from: note.diaryDate ?? note.createdAt))"
        }
        let tagNames = note.tagIDs.compactMap { id in tags.first { $0.id == id }?.name }
        if !tagNames.isEmpty { meta += " · 标签：\(tagNames.joined(separator: "、"))" }
        lines.append("> \(meta)")
        lines.append("")
        if !note.body.isEmpty {
            lines.append(note.body)
            lines.append("")
        }
        if !note.todos.isEmpty {
            lines.append("## 待办")
            lines.append("")
            for todo in note.todos {
                lines.append("- [\(todo.isDone ? "x" : " ")] \(todo.text)")
            }
            lines.append("")
        }
        if !note.imageNames.isEmpty {
            lines.append("## 图片")
            lines.append("")
            for name in note.imageNames {
                lines.append("![](images/\(note.id.uuidString)/\(name))")
                lines.append("")
            }
            lines.append("<!-- 图片为相对路径引用；全量导出 zip 内含 images 文件夹，单篇 .md 不带图片文件 -->")
        }
        return lines.joined(separator: "\n")
    }

    static func fileName(for note: Note) -> String {
        let raw = note.displayTitle
        let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = raw.components(separatedBy: illegal).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        return (cleaned.isEmpty ? "无标题笔记" : String(cleaned.prefix(40))) + ".md"
    }
}

// MARK: - 备份包

struct BackupManifest: Codable {
    var app: String = "juji"
    var formatVersion: Int = 1
    var createdAt: Date
    var includesPrivate: Bool
    var noteCount: Int
    var imageCount: Int
}

// MARK: - NoteStore 导出 / 备份 / 恢复

extension NoteStore {
    private func tempFileURL(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("juji-export", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name)
    }

    private static func dateStamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// 单篇导出 .md（图片相对路径引用，见 MarkdownExporter 说明）。
    func exportSingleMarkdown(note: Note) -> URL? {
        let url = tempFileURL(MarkdownExporter.fileName(for: note))
        do {
            try MarkdownExporter.markdown(for: note, tags: tags)
                .write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch { return nil }
    }

    /// 全量导出 zip：每篇一个 .md + images/ 图片文件夹。
    /// scope=.normal 默认不含私密；scope=.privateNote 调用方必须已面容解锁并警告过。
    func exportAllMarkdownZip(scope: NoteScope) -> URL? {
        let source = (scope == .privateNote ? sortedPrivateNotes : sortedNotes)
            .filter { !$0.isEmptyContent }
        var entries: [ZipArchive.Entry] = []
        var usedNames: Set<String> = []
        for note in source {
            var name = MarkdownExporter.fileName(for: note)
            if usedNames.contains(name) {
                name = String(name.dropLast(3)) + "-\(note.id.uuidString.prefix(6)).md"
            }
            usedNames.insert(name)
            entries.append(.init(path: name,
                                 data: Data(MarkdownExporter.markdown(for: note, tags: tags).utf8)))
            for imageName in note.imageNames {
                if let data = try? Data(contentsOf: imageURL(noteID: note.id, name: imageName)) {
                    entries.append(.init(path: "images/\(note.id.uuidString)/\(imageName)", data: data))
                }
            }
        }
        let label = scope == .privateNote ? "橘记私密导出" : "橘记导出"
        let url = tempFileURL("\(label)-\(Self.dateStamp()).zip")
        do {
            try ZipArchive.write(entries: entries).write(to: url, options: [.atomic])
            return url
        } catch { return nil }
    }

    /// 数据备份包（zip，stored）：
    /// manifest.json + notes.json + stats.json + images/ + avatar.jpg(有则带)
    /// + private.json.enc（仅当 includesPrivate 且文件存在，原样打包密文）。
    /// 私密处理二选一结论：密文原样打包、密钥不入备份。
    /// 理由：备份文件丢了也打不开私密；代价是换机/密钥丢失后备份里的私密解不开
    /// （同机覆盖安装恢复不受影响）。界面与恢复结果都会明说这条风险。
    func makeBackup(includesPrivate: Bool) -> URL? {
        flush()
        let fm = FileManager.default
        var entries: [ZipArchive.Entry] = []
        var imageCount = 0
        if let data = try? Data(contentsOf: libraryURL) {
            entries.append(.init(path: "notes.json", data: data))
        }
        if let data = try? Data(contentsOf: statsURL) {
            entries.append(.init(path: "stats.json", data: data))
        }
        let avatarURL = documentsURL.appendingPathComponent("avatar.jpg")
        if let data = try? Data(contentsOf: avatarURL) {
            entries.append(.init(path: "avatar.jpg", data: data))
        }
        if let dirs = try? fm.contentsOfDirectory(at: imagesRootURL, includingPropertiesForKeys: nil) {
            for dir in dirs {
                guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                else { continue }
                for file in files {
                    if let data = try? Data(contentsOf: file) {
                        entries.append(.init(
                            path: "images/\(dir.lastPathComponent)/\(file.lastPathComponent)",
                            data: data))
                        imageCount += 1
                    }
                }
            }
        }
        var hasPrivate = false
        if includesPrivate, let data = try? Data(contentsOf: privateURL) {
            entries.append(.init(path: "private.json.enc", data: data))
            hasPrivate = true
        }
        let manifest = BackupManifest(createdAt: Date(), includesPrivate: hasPrivate,
                                      noteCount: visibleNoteCount, imageCount: imageCount)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let manifestData = try? encoder.encode(manifest) else { return nil }
        entries.insert(.init(path: "manifest.json", data: manifestData), at: 0)
        let url = tempFileURL("橘记备份-\(Self.dateStamp()).zip")
        do {
            try ZipArchive.write(entries: entries).write(to: url, options: [.atomic])
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "backup.lastAt")
            return url
        } catch { return nil }
    }

    /// 从备份恢复。先全量校验（zip CRC、manifest、notes/stats 可解码），
    /// 再暂存图片、把现有数据挪到回滚目录，最后替换；任一步失败回滚，
    /// 现有数据不被破坏。返回给用户看的结果文案，抛错为可直接显示的错误。
    func restoreBackup(from fileURL: URL) throws -> String {
        let fm = FileManager.default
        let accessing = fileURL.startAccessingSecurityScopedResource()
        defer { if accessing { fileURL.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: fileURL)
        let entries = try ZipArchive.read(data)
        let byPath = Dictionary(entries.map { ($0.path, $0.data) },
                                uniquingKeysWith: { a, _ in a })

        // 1) 校验，全部通过才动现有数据
        guard let manifestData = byPath["manifest.json"] else {
            throw ZipArchive.ZipError.corrupt("manifest.json 缺失")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(BackupManifest.self, from: manifestData),
              manifest.app == "juji", manifest.formatVersion == 1 else {
            throw ZipArchive.ZipError.corrupt("manifest.json 不是橘记备份")
        }
        guard let notesData = byPath["notes.json"],
              (try? decoder.decode(NoteLibrary.self, from: notesData)) != nil else {
            throw ZipArchive.ZipError.corrupt("notes.json")
        }
        if let statsData = byPath["stats.json"],
           (try? decoder.decode(StatsFile.self, from: statsData)) == nil {
            throw ZipArchive.ZipError.corrupt("stats.json")
        }

        // 2) 暂存图片到临时目录
        let staging = fm.temporaryDirectory
            .appendingPathComponent("juji-restore-\(UUID().uuidString)", isDirectory: true)
        let stagedImages = staging.appendingPathComponent("images", isDirectory: true)
        try fm.createDirectory(at: stagedImages, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        for entry in entries where entry.path.hasPrefix("images/") {
            let dest = staging.appendingPathComponent(entry.path)
            try fm.createDirectory(at: dest.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            try entry.data.write(to: dest, options: [.atomic])
        }

        // 3) 现有数据挪到回滚目录，再替换；失败回滚
        flush()
        lockPrivate()
        let rollback = documentsURL.appendingPathComponent(".rollback", isDirectory: true)
        try? fm.removeItem(at: rollback)
        try fm.createDirectory(at: rollback, withIntermediateDirectories: true)
        func stash(_ url: URL, _ name: String) {
            if fm.fileExists(atPath: url.path) {
                try? fm.moveItem(at: url, to: rollback.appendingPathComponent(name))
            }
        }
        stash(libraryURL, "notes.json")
        stash(statsURL, "stats.json")
        stash(imagesRootURL, "images")
        stash(privateURL, "private.json.enc")
        let avatarURL = documentsURL.appendingPathComponent("avatar.jpg")
        stash(avatarURL, "avatar.jpg")

        do {
            try notesData.write(to: libraryURL, options: [.atomic])
            if let statsData = byPath["stats.json"] {
                try statsData.write(to: statsURL, options: [.atomic])
            }
            try fm.moveItem(at: stagedImages, to: imagesRootURL)
            if let avatar = byPath["avatar.jpg"] {
                try avatar.write(to: avatarURL, options: [.atomic])
            }
            if manifest.includesPrivate, let enc = byPath["private.json.enc"] {
                try enc.write(to: privateURL, options: [.atomic])
            } else if fm.fileExists(atPath: rollback.appendingPathComponent("private.json.enc").path) {
                // 备份不含私密：保留现有私密文件，不误删
                try fm.moveItem(at: rollback.appendingPathComponent("private.json.enc"),
                                to: privateURL)
            }
        } catch {
            // 回滚：清掉半成品，挪回原数据
            for url in [libraryURL, statsURL, imagesRootURL, privateURL, avatarURL] {
                try? fm.removeItem(at: url)
            }
            for name in ["notes.json", "stats.json", "images", "private.json.enc", "avatar.jpg"] {
                let src = rollback.appendingPathComponent(name)
                if fm.fileExists(atPath: src.path) {
                    try? fm.moveItem(at: src, to: documentsURL.appendingPathComponent(name))
                }
            }
            reloadAfterRestore()
            throw error
        }
        try? fm.removeItem(at: rollback)
        reloadAfterRestore()

        var result = "恢复完成：普通笔记 \(manifest.noteCount) 篇、图片 \(manifest.imageCount) 张。"
        if manifest.includesPrivate {
            result += "私密笔记已按加密文件恢复，需本机原密钥才能打开（同机恢复没问题，换机可能打不开）。"
        } else {
            result += "这份备份不含私密，现有私密笔记已保留。"
        }
        return result
    }
}

// MARK: - 恢复入口（0.4.4：选择文件直达，扫描入口已去除）
// 实测：容器内 SwiftUI fileImporter 单选无小圆圈、点文件选不中
// （文件未置灰，用户已纠正）；改多选后能选，0.4.3 原生模态呈现后
// 点「打开」恢复已通，用户要求去掉扫描入口与恢复选项弹窗。
// 现两路：a) UIDocumentPicker 原生模态选文件（设置页直达）；
// c) onOpenURL 接收外部分享文件进 Inbox，再到设置页选择该文件恢复。
// 两路最终都走 restoreBackup 校验。

/// UIDocumentPickerViewController 原生模态呈现。
/// 0.4.2 实测：能选 zip（多选小圆圈有了），但点「打开」无反应。
/// 推测根因：此前把 picker 塞进 SwiftUI .sheet 里当子控制器，
/// UIDocumentPicker 必须由系统模态呈现，嵌入 sheet 时「打开」动作
/// 与 delegate 回调可能不触发；且选中回调里同时关 sheet + 弹确认
/// alert，alert 会在 sheet 关闭动画中被吞。改法：
/// 1) 从最顶层 VC 直接 present picker（原生模态）；
/// 2) 回调先等 picker 关闭完成，再延迟回调上层弹确认/错误，
///    保证选中后必有可见反馈。
final class BackupPickerPresenter: NSObject, UIDocumentPickerDelegate {
    /// 呈现期间自留引用，回调后释放（delegate 是 weak，不留会丢回调）。
    private static var current: BackupPickerPresenter?

    private var onPick: ((URL, String) -> Void)?
    private var onFail: ((String) -> Void)?

    static func present(onPick: @escaping (URL, String) -> Void,
                        onFail: @escaping (String) -> Void) {
        let presenter = BackupPickerPresenter()
        presenter.onPick = onPick
        presenter.onFail = onFail
        current = presenter
        // 0.4.4 起由设置页按钮直达（无前置弹窗），立即原生模态呈现。
        guard let top = topViewController() else {
            presenter.finish { onFail("打不开文件选择器（找不到可呈现的窗口），请重试。") }
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item],
                                                    asCopy: false)
        picker.delegate = presenter
        // 多选模式：文件上出现小圆圈点选（与微信选文件一致），
        // 用户实测单选模式在容器内无圆圈、点不中；回调只取第一个文件恢复。
        picker.allowsMultipleSelection = true
        top.present(picker, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
            ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    /// 关闭 picker 后再回调上层：等关闭动画结束 + 少量延迟，
    /// 避免上层 alert 在关闭时序中被 SwiftUI 吞掉（无反应假象）。
    private func finish(_ action: @escaping () -> Void) {
        onPick = nil
        onFail = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            action()
            Self.current = nil
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        let pick = onPick
        let fail = onFail
        guard let url = urls.first else {
            controller.dismiss(animated: true)
            finish { fail?("没选到备份文件，请重试。") }
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("juji-restore-pick-\(UUID().uuidString).zip")
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            controller.dismiss(animated: true)
            finish { pick?(dest, url.lastPathComponent) }
        } catch {
            controller.dismiss(animated: true)
            finish {
                fail?("读取所选文件失败：\(error.localizedDescription)，请重试。")
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        // 取消静默关闭，不弹任何提示；picker 由系统自行关闭
        finish {}
    }
}

/// UIKit 原生弹窗（0.4.5）：恢复覆盖确认与结果/错误提示走这里，
/// 不再用 SwiftUI .alert。实测 0.4.4 选 zip 点「打开」后软件无反应：
/// SettingsView 同一视图链上挂了三个 .alert（编辑资料/覆盖确认/提示）
/// 加一个 confirmationDialog，SwiftUI 多 alert 同挂一处时呈现互相吞
/// 是已知坑，覆盖确认排在提示 alert 之前，最可能被吞（推测，
/// 本机无工具链无法复现确诊）。UIKit UIAlertController 从最顶层
/// VC 原生呈现，绕开 SwiftUI 呈现时序，选中/失败必有可见反馈。
enum NativeAlert {
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
            ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    /// 呈现弹窗；顶层 VC 正忙（picker/alert 关闭动画中）时延迟重试，
    /// 最多约 3 秒，避免 present 被系统吞掉又变无反应。
    private static func present(_ alert: UIAlertController, retries: Int = 10) {
        DispatchQueue.main.async {
            guard let top = topViewController(),
                  !top.isBeingDismissed, !top.isBeingPresented else {
                if retries > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        present(alert, retries: retries - 1)
                    }
                }
                return
            }
            top.present(alert, animated: true)
        }
    }

    static func message(title: String = "提示", _ text: String) {
        let alert = UIAlertController(title: title, message: text,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "知道了", style: .cancel))
        present(alert)
    }

    static func confirmRestore(fileName: String,
                               onConfirm: @escaping () -> Void) {
        let alert = UIAlertController(
            title: "从备份恢复？",
            message: "将用「\(fileName)」覆盖现在的普通笔记、图片和统计。"
                + "校验不过不会动现有数据；备份不含私密时，现有私密会保留。",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "覆盖恢复", style: .destructive) { _ in
            onConfirm()
        })
        present(alert)
    }
}

extension NoteStore {
    var inboxURL: URL { documentsURL.appendingPathComponent("Inbox", isDirectory: true) }

    /// onOpenURL 收到的外部分享文件，拷贝进 Documents/Inbox，
    /// 之后到设置页点「从备份恢复」选择该文件恢复。
    /// 返回给用户看的提示文案。容器内分享目标可能是 LiveContainer 本身，
    /// 此路不保证通，文案不承诺。
    @discardableResult
    func stageIncomingBackup(from url: URL) -> String {
        let fm = FileManager.default
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            try fm.createDirectory(at: inboxURL, withIntermediateDirectories: true)
            var dest = inboxURL.appendingPathComponent(url.lastPathComponent)
            if fm.fileExists(atPath: dest.path) {
                let stamp = Int(Date().timeIntervalSince1970)
                dest = inboxURL.appendingPathComponent(
                    "\(url.deletingPathExtension().lastPathComponent)-\(stamp).\(url.pathExtension)")
            }
            try fm.copyItem(at: url, to: dest)
            let message = "已收到文件「\(dest.lastPathComponent)」，到设置页点「从备份恢复」选择该文件即可恢复。"
            incomingBackupNotice = message
            return message
        } catch {
            let message = "收到文件但保存失败：\(error.localizedDescription)。请改用设置页的恢复入口。"
            incomingBackupNotice = message
            return message
        }
    }
}
