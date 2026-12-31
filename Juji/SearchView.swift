import SwiftUI

/// 搜索页：搜标题/正文/标签名（私密 M2 前不存在，未解锁不搜的口径届时落实）。
struct SearchView: View {
    @EnvironmentObject private var store: NoteStore
    @State private var query = ""
    @State private var path: [UUID] = []

    private var results: [Note] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return store.sortedNotes.filter { note in
            if note.isEmptyContent { return false }
            if note.displayTitle.lowercased().contains(q) { return true }
            if note.body.lowercased().contains(q) { return true }
            if note.todos.contains(where: { $0.text.lowercased().contains(q) }) { return true }
            return note.tagIDs.contains { tagID in
                store.tag(id: tagID)?.name.lowercased().contains(q) == true
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    placeholder(icon: "magnifyingglass",
                                message: "搜标题、正文或标签")
                } else if results.isEmpty {
                    placeholder(icon: "doc.text.magnifyingglass",
                                message: "没有找到「\(query)」相关的笔记")
                } else {
                    List {
                        ForEach(results) { note in
                            NoteCardView(note: note)
                                .contentShape(Rectangle())
                                .onTapGesture { path.append(note.id) }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("搜索")
            .tabTitleDisplayMode()
            .searchable(text: $query, prompt: "搜索笔记")
            .navigationDestination(for: UUID.self) { id in
                NoteEditorView(noteID: id)
            }
        }
    }

    private func placeholder(icon: String, message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.blue.opacity(0.55))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
}
