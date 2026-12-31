import Foundation
import UIKit
import ImageIO

/// 本地数据层：Documents/notes.json + Documents/images/<noteID>/。
/// 自动保存防抖 0.5 秒；退后台由 ContentView 调 flush() 立即落盘，杀后台不丢。
@MainActor
final class NoteStore: ObservableObject {
    @Published var notes: [Note] = []
    @Published var tags: [Tag] = []

    private var saveTask: Task<Void, Never>?

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var libraryURL: URL { documentsURL.appendingPathComponent("notes.json") }
    private var imagesRootURL: URL { documentsURL.appendingPathComponent("images", isDirectory: true) }

    init() {
        load()
    }

    // MARK: - 读写

    private func load() {
        guard let data = try? Data(contentsOf: libraryURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let lib = try? decoder.decode(NoteLibrary.self, from: data) else { return }
        // 顺手清掉历史空笔记
        notes = lib.notes.filter { !$0.isEmptyContent }
        tags = lib.tags
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func flush() {
        saveTask?.cancel()
        saveNow()
    }

    private func saveNow() {
        let lib = NoteLibrary(notes: notes.filter { !$0.isEmptyContent }, tags: tags)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(lib) else { return }
        try? data.write(to: libraryURL, options: [.atomic])
    }

    // MARK: - 笔记操作

    /// 列表排序：置顶优先，其余按更新时间倒序。
    var sortedNotes: [Note] {
        notes.sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            return $0.updatedAt > $1.updatedAt
        }
    }

    func note(id: UUID) -> Note? { notes.first { $0.id == id } }

    @discardableResult
    func createNote() -> Note {
        let note = Note()
        notes.insert(note, at: 0)
        return note
    }

    /// 编辑页回写：内容变化才刷新 updatedAt，并防抖保存。
    func update(_ note: Note) {
        guard let idx = notes.firstIndex(where: { $0.id == note.id }) else { return }
        var new = note
        let old = notes[idx]
        if new.body != old.body || new.todos != old.todos
            || new.imageNames != old.imageNames || new.tagIDs != old.tagIDs
            || new.isDiary != old.isDiary {
            new.updatedAt = Date()
        }
        notes[idx] = new
        scheduleSave()
    }

    func togglePin(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isPinned.toggle()
        scheduleSave()
    }

    func delete(id: UUID) {
        notes.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: imageDir(noteID: id))
        scheduleSave()
    }

    /// 编辑页退出时清理空笔记。
    func cleanupIfEmpty(id: UUID) {
        guard let note = note(id: id), note.isEmptyContent else { return }
        delete(id: id)
    }

    // MARK: - 标签操作

    func tag(id: UUID) -> Tag? { tags.first { $0.id == id } }

    @discardableResult
    func createTag(name: String) -> Tag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = tags.first(where: { $0.name == trimmed }) { return existing }
        let tag = Tag(name: trimmed)
        tags.append(tag)
        scheduleSave()
        return tag
    }

    func renameTag(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = tags.firstIndex(where: { $0.id == id }) else { return }
        tags[idx].name = trimmed
        scheduleSave()
    }

    /// 删标签不删笔记，只摘掉引用。
    func deleteTag(id: UUID) {
        tags.removeAll { $0.id == id }
        for i in notes.indices {
            notes[i].tagIDs.removeAll { $0 == id }
        }
        scheduleSave()
    }

    // MARK: - 图片

    func imageDir(noteID: UUID) -> URL {
        imagesRootURL.appendingPathComponent(noteID.uuidString, isDirectory: true)
    }

    func imageURL(noteID: UUID, name: String) -> URL {
        imageDir(noteID: noteID).appendingPathComponent(name)
    }

    /// 入库即压缩：长边 ≤2048、JPEG 0.8（规格 §7）。返回文件名。
    func saveImage(data: Data, noteID: UUID) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let resized = Self.resized(image, maxLongEdge: 2048)
        guard let jpeg = resized.jpegData(compressionQuality: 0.8) else { return nil }
        let dir = imageDir(noteID: noteID)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".jpg"
        do {
            try jpeg.write(to: dir.appendingPathComponent(name), options: [.atomic])
            return name
        } catch {
            return nil
        }
    }

    func deleteImage(noteID: UUID, name: String) {
        try? FileManager.default.removeItem(at: imageURL(noteID: noteID, name: name))
        ThumbnailCache.shared.remove(key: "\(noteID.uuidString)/\(name)")
    }

    private static func resized(_ image: UIImage, maxLongEdge: CGFloat) -> UIImage {
        let size = image.size
        let longEdge = max(size.width, size.height)
        guard longEdge > maxLongEdge, longEdge > 0 else { return image }
        let scale = maxLongEdge / longEdge
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: newSize)) }
    }
}

/// 缩略图降采样缓存：列表滚动不反复解码原图。
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()

    func remove(key: String) { cache.removeObject(forKey: key as NSString) }

    func thumbnail(url: URL, key: String, maxPixel: CGFloat) -> UIImage? {
        if let cached = cache.object(forKey: key as NSString) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: key as NSString)
        return image
    }
}
