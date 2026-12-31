import SwiftUI
import UIKit

/// 私密页（M2）：未解锁只露锁屏（不露标题/预览/数量），
/// 面容解锁后才解密显示卡片（无正文预览、无缩略图）。
struct PrivateView: View {
    @EnvironmentObject private var store: NoteStore
    @State private var path: [UUID] = []
    @State private var pendingTransferOutID: UUID?
    @State private var transferError: String?
    @State private var copiedToast = false

    private var visibleNotes: [Note] {
        store.sortedPrivateNotes.filter { !$0.isEmptyContent }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                if !store.isPrivateUnlocked {
                    lockScreen
                } else if !store.privateLoaded {
                    loadErrorScreen
                } else if visibleNotes.isEmpty {
                    emptyState
                } else {
                    noteList
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if store.isPrivateUnlocked && store.privateLoaded {
                    addButton
                        .padding(.trailing, 20)
                        .padding(.bottom, 16)
                }
            }
            .overlay(alignment: .top) {
                if copiedToast {
                    Text("已复制")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .glassCapsule()
                        .padding(.top, 8)
                        .transition(.opacity)
                }
            }
            .navigationTitle("私密")
            .tabTitleDisplayMode()
            .toolbar {
                if store.isPrivateUnlocked {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            path = []
                            store.lockPrivate()
                        } label: {
                            Label("锁定", systemImage: "lock.fill")
                        }
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                NoteEditorView(noteID: id, scope: .privateNote)
            }
            .onChange(of: path) { _, newPath in
                if newPath.isEmpty {
                    store.cleanupEmptyNotes(scope: .privateNote)
                }
            }
            .alert("转回普通笔记？", isPresented: Binding(
                get: { pendingTransferOutID != nil },
                set: { if !$0 { pendingTransferOutID = nil } })) {
                Button("取消", role: .cancel) { pendingTransferOutID = nil }
                Button("转回普通") {
                    if let id = pendingTransferOutID {
                        transferError = store.transferToNormal(id: id)
                    }
                    pendingTransferOutID = nil
                }
            } message: {
                Text("转回后这篇会出现在普通笔记列表，不再加密存储。")
            }
            .alert("操作未完成", isPresented: Binding(
                get: { transferError != nil },
                set: { if !$0 { transferError = nil } })) {
                Button("知道了", role: .cancel) { transferError = nil }
            } message: {
                Text(transferError ?? "")
            }
            .onDisappear {
                // 切走私密栏即重新上锁（在编辑页里切栏时 path 非空，
                // 由切后台锁定兜底，避免编辑中被清掉）
                if path.isEmpty {
                    store.lockPrivate()
                }
            }
        }
    }

    // MARK: - 锁屏 / 错误 / 空状态

    private var lockScreen: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.blue.opacity(0.55))
            Text("私密笔记")
                .font(.title3.weight(.semibold))
            Text("面容解锁后查看\n内容加密存储在本机")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                store.requestUnlockPrivate()
            } label: {
                Label("面容解锁", systemImage: "faceid")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
            }
            .glassCapsule(interactive: true)
            if let error = store.privateUnlockError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var loadErrorScreen: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "exclamationmark.lock")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.red.opacity(0.7))
            Text("私密笔记打不开")
                .font(.title3.weight(.semibold))
            Text(store.privateLoadError ?? "解密失败，原文件没有被覆盖。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            HStack(spacing: 12) {
                Button {
                    store.attemptLoadPrivate()
                } label: {
                    Text("重试读取")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                }
                .glassCapsule(interactive: true)
                Button {
                    store.lockPrivate()
                } label: {
                    Text("锁定")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                }
                .glassCapsule(interactive: true)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "lock.open")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.blue.opacity(0.55))
            Text("还没有私密笔记\n点右下角 + 新建，或在普通笔记长按转入")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 列表

    private var noteList: some View {
        List {
            ForEach(visibleNotes) { note in
                NoteCardView(note: note, showPreview: false)
                    .contentShape(Rectangle())
                    .onTapGesture { path.append(note.id) }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.deletePrivate(id: note.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                    .contextMenu {
                        Button {
                            copyBody(of: note)
                        } label: {
                            Label("复制正文", systemImage: "doc.on.doc")
                        }
                        Button {
                            store.togglePrivatePin(id: note.id)
                        } label: {
                            Label(note.isPinned ? "取消置顶" : "置顶",
                                  systemImage: note.isPinned ? "pin.slash" : "pin")
                        }
                        Button {
                            pendingTransferOutID = note.id
                        } label: {
                            Label("转回普通", systemImage: "lock.open")
                        }
                        Button(role: .destructive) {
                            store.deletePrivate(id: note.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 88, for: .scrollContent)
    }

    private var addButton: some View {
        Button {
            guard path.isEmpty, let note = store.createPrivateNote() else { return }
            path.append(note.id)
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.blue)
                .frame(width: 56, height: 56)
                .glassSurface(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("新建私密笔记")
    }

    private func copyBody(of note: Note) {
        UIPasteboard.general.string = note.body
        withAnimation { copiedToast = true }
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation { copiedToast = false }
        }
    }
}
