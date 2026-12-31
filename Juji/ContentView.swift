import SwiftUI

/// 橘记底栏：笔记 / 私密 / 设置 + 搜索圆圈（照橘读 ContentView 形态）。
/// M2：私密面容解锁+加密存储；切后台立即锁定，非 active 盖隐私遮罩。
struct ContentView: View {
    @EnvironmentObject private var store: NoteStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            Tab("笔记", systemImage: "note.text") {
                NotesView()
            }
            Tab("私密", systemImage: "lock") {
                PrivateView()
            }
            Tab("设置", systemImage: "gearshape") {
                SettingsView()
            }
            Tab(role: .search) {
                SearchView()
            }
        }
        .tint(.blue)
        .overlay {
            // 多任务预览/非 active 时盖遮罩，私密内容不进系统快照
            if scenePhase != .active {
                ZStack {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    VStack(spacing: 10) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(.blue.opacity(0.55))
                        Text("橘记")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                // 切后台：落盘 + 私密立即锁定（inactive 只落盘，
                // 面容弹窗/下拉通知中心都会 inactive，不能误锁解锁流程）
                store.flush()
                store.lockPrivate()
            } else if phase == .inactive {
                store.flush()
            }
        }
    }
}
