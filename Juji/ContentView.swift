import SwiftUI

/// 橘记底栏：笔记 / 私密 / 设置 + 搜索圆圈（照橘读 ContentView 形态）。
/// M1：笔记与搜索为真实功能，私密仍占位（M2 面容解锁），设置页保留 M0 探针。
struct ContentView: View {
    @EnvironmentObject private var store: NoteStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            Tab("笔记", systemImage: "note.text") {
                NotesView()
            }
            Tab("私密", systemImage: "lock") {
                PrivatePlaceholderView()
            }
            Tab("设置", systemImage: "gearshape") {
                SettingsView()
            }
            Tab(role: .search) {
                SearchView()
            }
        }
        .tint(.blue)
        .onChange(of: scenePhase) { _, phase in
            // 退后台立即落盘，防抖窗口里杀后台也不丢
            if phase != .active {
                store.flush()
            }
        }
    }
}

/// 私密占位页（M2 做 Face ID 解锁与加密存储，M1 不提前做）。
struct PrivatePlaceholderView: View {
    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                VStack(spacing: 14) {
                    Image(systemName: "lock")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.blue.opacity(0.55))
                    Text("私密笔记在 M2 到来\n面容解锁、加密存储，账号类信息放这里")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            }
            .navigationTitle("私密")
            .tabTitleDisplayMode()
        }
    }
}
