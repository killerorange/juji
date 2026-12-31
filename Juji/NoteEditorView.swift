import SwiftUI
import PhotosUI

/// 编辑页：打开就能写、自动保存无保存键。
/// 链接识别方式（稳妥实现）：正文保持纯文字 TextEditor，下方用 NSDataDetector
/// 检出链接单独列出可点开——不做富文本编辑器，避免光标/选区问题。
struct NoteEditorView: View {
    @EnvironmentObject private var store: NoteStore
    let noteID: UUID

    @FocusState private var bodyFocused: Bool
    @FocusState private var newTodoFocused: Bool
    @FocusState private var focusedTodoID: UUID?

    /// 收起键盘：正文、待办输入框焦点一并清掉。
    private func dismissKeyboard() {
        bodyFocused = false
        newTodoFocused = false
        focusedTodoID = nil
    }
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showTagSheet = false
    @State private var showPrivatePlaceholder = false
    @State private var fullscreenImage: FullscreenImageItem?
    @State private var newTodoText = ""

    private var note: Note? { store.note(id: noteID) }

    private var bodyBinding: Binding<String> {
        Binding(
            get: { note?.body ?? "" },
            set: { newValue in
                guard var n = note else { return }
                n.body = newValue
                store.update(n)
            })
    }

    var body: some View {
        Group {
            if let note {
                editor(note: note)
            } else {
                Color(.systemGroupedBackground).ignoresSafeArea()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("\(note?.wordCount ?? 0) 字")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            if note?.body.isEmpty == true {
                bodyFocused = true
            }
        }
        .onDisappear {
            store.cleanupIfEmpty(id: noteID)
            store.flush()
        }
        .alert("私密笔记 M2 到来", isPresented: $showPrivatePlaceholder) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("转私密会在 M2 随面容解锁一起做好。")
        }
        .sheet(isPresented: $showTagSheet) {
            TagPickerSheet(noteID: noteID)
                .environmentObject(store)
        }
        .fullScreenCover(item: $fullscreenImage) { item in
            FullscreenImageView(noteID: noteID, name: item.name)
                .environmentObject(store)
        }
    }

    private func editor(note: Note) -> some View {
        ZStack(alignment: .bottom) {
            Color(.systemGroupedBackground).ignoresSafeArea()
                .onTapGesture { dismissKeyboard() }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextEditor(text: bodyBinding)
                        .focused($bodyFocused)
                        .font(.body)
                        .frame(minHeight: 220)
                        .scrollContentBackground(.hidden)
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            if note.body.isEmpty {
                                Text("随手记点什么…")
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 17)
                                    .padding(.vertical, 20)
                                    .allowsHitTesting(false)
                            }
                        }

                    let links = Self.detectLinks(in: note.body)
                    if !links.isEmpty {
                        linksSection(links)
                    }

                    if !note.imageNames.isEmpty {
                        imagesSection(note: note)
                    }

                    todosSection(note: note)

                    if !note.tagIDs.isEmpty {
                        tagsRow(note: note)
                    }

                    // 内容下方空白区：点按收起键盘，不与图片/待办按钮冲突
                    Color.clear
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .contentShape(Rectangle())
                        .onTapGesture { dismissKeyboard() }
                }
                .padding(16)
                .padding(.bottom, 76)
            }
            .scrollDismissesKeyboard(.interactively)

            toolBar(note: note)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
        }
    }

    // MARK: - 链接

    static func detectLinks(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(
            types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        var urls: [URL] = []
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url, !seen.contains(url.absoluteString) else { continue }
            seen.insert(url.absoluteString)
            urls.append(url)
        }
        return urls
    }

    private func linksSection(_ links: [URL]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(links, id: \.absoluteString) { url in
                Link(destination: url) {
                    HStack(spacing: 8) {
                        Image(systemName: "link")
                            .foregroundStyle(.blue)
                        Text(url.absoluteString)
                            .font(.subheadline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    // MARK: - 图片

    private func imagesSection(note: Note) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
            ForEach(note.imageNames, id: \.self) { name in
                NoteThumbnail(noteID: note.id, name: name, size: 100)
                    .onTapGesture { fullscreenImage = FullscreenImageItem(name: name) }
                    .overlay(alignment: .topTrailing) {
                        Button {
                            removeImage(name: name)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.white, .black.opacity(0.45))
                        }
                        .padding(4)
                        .accessibilityLabel("删除图片")
                    }
            }
        }
    }

    private func removeImage(name: String) {
        guard var n = note else { return }
        n.imageNames.removeAll { $0 == name }
        store.update(n)
        store.deleteImage(noteID: noteID, name: name)
    }

    private func importImages(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task {
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let name = store.saveImage(data: data, noteID: noteID),
                   var n = note {
                    n.imageNames.append(name)
                    store.update(n)
                }
            }
            pickerItems = []
        }
    }

    // MARK: - 待办（未完成在上，已完成划线沉底）

    private func todosSection(note: Note) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            let ordered = note.todos.filter { !$0.isDone } + note.todos.filter { $0.isDone }
            ForEach(ordered) { todo in
                HStack(spacing: 10) {
                    Button {
                        toggleTodo(id: todo.id)
                    } label: {
                        Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(todo.isDone ? .blue : .secondary)
                    }
                    .buttonStyle(.plain)

                    TextField("待办事项", text: todoTextBinding(id: todo.id))
                        .focused($focusedTodoID, equals: todo.id)
                        .strikethrough(todo.isDone)
                        .foregroundStyle(todo.isDone ? .secondary : .primary)
                        .submitLabel(.done)

                    Button {
                        removeTodo(id: todo.id)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.red.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("删除待办")
                }
                .padding(.vertical, 6)
            }

            HStack(spacing: 10) {
                Image(systemName: "plus.circle")
                    .font(.title3)
                    .foregroundStyle(.blue)
                TextField("添加待办，回车确认", text: $newTodoText)
                    .focused($newTodoFocused)
                    .submitLabel(.done)
                    .onSubmit { addTodo() }
            }
            .padding(.vertical, 6)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func todoTextBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { note?.todos.first { $0.id == id }?.text ?? "" },
            set: { newValue in
                guard var n = note,
                      let idx = n.todos.firstIndex(where: { $0.id == id }) else { return }
                n.todos[idx].text = newValue
                store.update(n)
            })
    }

    private func addTodo() {
        let text = newTodoText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, var n = note else { return }
        n.todos.append(TodoItem(text: text))
        store.update(n)
        newTodoText = ""
    }

    private func toggleTodo(id: UUID) {
        guard var n = note,
              let idx = n.todos.firstIndex(where: { $0.id == id }) else { return }
        n.todos[idx].isDone.toggle()
        n.todos[idx].doneAt = n.todos[idx].isDone ? Date() : nil
        store.update(n)
    }

    private func removeTodo(id: UUID) {
        guard var n = note else { return }
        n.todos.removeAll { $0.id == id }
        store.update(n)
    }

    // MARK: - 标签行

    private func tagsRow(note: Note) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(note.tagIDs, id: \.self) { tagID in
                    if let tag = store.tag(id: tagID) {
                        Text(tag.name)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.blue.opacity(0.12), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                }
            }
        }
    }

    // MARK: - 工具条（液态玻璃控件层）

    private func toolBar(note: Note) -> some View {
        HStack(spacing: 4) {
            PhotosPicker(selection: $pickerItems, maxSelectionCount: 9, matching: .images) {
                toolIcon("photo", label: "插图片")
            }
            .onChange(of: pickerItems) { _, items in
                importImages(items)
            }

            Button {
                newTodoFocused = true
            } label: {
                toolIcon("checklist", label: "待办")
            }

            Button {
                showTagSheet = true
            } label: {
                toolIcon("tag", label: "标签")
            }

            Button {
                toggleDiary()
            } label: {
                toolIcon(note.isDiary ? "calendar.badge.checkmark" : "calendar",
                         label: "日记",
                         active: note.isDiary)
            }

            Button {
                store.togglePin(id: noteID)
            } label: {
                toolIcon(note.isPinned ? "pin.fill" : "pin",
                         label: "置顶",
                         active: note.isPinned)
            }

            Button {
                showPrivatePlaceholder = true
            } label: {
                toolIcon("lock", label: "转私密")
            }

            Button {
                dismissKeyboard()
            } label: {
                toolIcon("chevron.down", label: "收起")
            }
            .accessibilityLabel("收起键盘")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassCapsule()
    }

    private func toolIcon(_ systemName: String, label: String, active: Bool = false) -> some View {
        VStack(spacing: 2) {
            Image(systemName: systemName)
                .font(.system(size: 18))
            Text(label)
                .font(.caption2)
        }
        .foregroundStyle(active ? .blue : .primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func toggleDiary() {
        guard var n = note else { return }
        n.isDiary.toggle()
        if n.isDiary && n.diaryDate == nil {
            n.diaryDate = n.createdAt
        }
        store.update(n)
    }
}

struct FullscreenImageItem: Identifiable {
    let name: String
    var id: String { name }
}

/// 点图全屏查看，点任意处关闭。
struct FullscreenImageView: View {
    @EnvironmentObject private var store: NoteStore
    @Environment(\.dismiss) private var dismiss
    let noteID: UUID
    let name: String

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image = UIImage(contentsOfFile: store.imageURL(noteID: noteID, name: name).path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            }
        }
        .onTapGesture { dismiss() }
    }
}

// MARK: - 标签选择 / 新建 / 改名 / 删除

struct TagPickerSheet: View {
    @EnvironmentObject private var store: NoteStore
    @Environment(\.dismiss) private var dismiss
    let noteID: UUID

    @State private var newTagName = ""
    @State private var renamingTag: Tag?
    @State private var renameText = ""

    private var note: Note? { store.note(id: noteID) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("新建标签", text: $newTagName)
                            .submitLabel(.done)
                            .onSubmit { addTag() }
                        Button("添加") { addTag() }
                            .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("全部标签") {
                    if store.tags.isEmpty {
                        Text("还没有标签，在上面新建一个")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.tags) { tag in
                        Button {
                            toggle(tag: tag)
                        } label: {
                            HStack {
                                Text(tag.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if note?.tagIDs.contains(tag.id) == true {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.deleteTag(id: tag.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .tint(.red)
                            Button {
                                renamingTag = tag
                                renameText = tag.name
                            } label: {
                                Label("改名", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                }
            }
            .navigationTitle("标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("改名", isPresented: Binding(
                get: { renamingTag != nil },
                set: { if !$0 { renamingTag = nil } })) {
                TextField("标签名", text: $renameText)
                Button("取消", role: .cancel) { renamingTag = nil }
                Button("保存") {
                    if let tag = renamingTag {
                        store.renameTag(id: tag.id, name: renameText)
                    }
                    renamingTag = nil
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func addTag() {
        guard let tag = store.createTag(name: newTagName) else { return }
        newTagName = ""
        if note?.tagIDs.contains(tag.id) != true {
            toggle(tag: tag)
        }
    }

    private func toggle(tag: Tag) {
        guard var n = note else { return }
        if n.tagIDs.contains(tag.id) {
            n.tagIDs.removeAll { $0 == tag.id }
        } else {
            n.tagIDs.append(tag.id)
        }
        store.update(n)
    }
}
