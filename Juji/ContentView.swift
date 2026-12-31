import SwiftUI

/// 橘记底栏：笔记 / 私密 / 设置 + 搜索圆圈。
/// M4：底栏构造与橘读 ContentView 逐字对齐（无 selection/value、
/// 无外层 ZStack、Tab(role:.search) 无 value），排查切 tab 闪动；
/// 隐私遮罩只在非 active 时以 overlay 出现。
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
        // 底栏闪动缓解（员工研判）：禁止底栏滚动缩起形变，
        // 切 tab 时少一层形变动画。容器因素仍可能导致闪，见回报。
        .tabBarMinimizeBehavior(.never)
        .overlay {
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
                .allowsHitTesting(false)
                .transaction { $0.animation = nil }
            }
        }
        .alert("收到文件", isPresented: Binding(
            get: { store.incomingBackupNotice != nil },
            set: { if !$0 { store.incomingBackupNotice = nil } })) {
            Button("知道了", role: .cancel) { store.incomingBackupNotice = nil }
        } message: {
            Text(store.incomingBackupNotice ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                store.flush()
                store.lockPrivate()
            } else if phase == .inactive {
                store.flush()
            }
        }
    }
}
