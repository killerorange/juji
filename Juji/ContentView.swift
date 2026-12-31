import SwiftUI

/// 橘记底栏：笔记 / 私密 / 设置 + 搜索圆圈（照橘读 ContentView 形态）。
/// M0 空壳：各页为占位，探针在设置页。
struct ContentView: View {
    var body: some View {
        TabView {
            Tab("笔记", systemImage: "note.text") {
                NotesPlaceholderView()
            }
            Tab("私密", systemImage: "lock") {
                PrivatePlaceholderView()
            }
            Tab("设置", systemImage: "gearshape") {
                SettingsView()
            }
            Tab(role: .search) {
                SearchPlaceholderView()
            }
        }
        .tint(.blue)
    }
}

/// 占位页统一形态：大标题 + 居中空状态（白蓝基调，浅灰底）。
struct PlaceholderPage: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                VStack(spacing: 14) {
                    Image(systemName: systemImage)
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.blue.opacity(0.55))
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            }
            .navigationTitle(title)
            .tabTitleDisplayMode()
        }
    }
}

struct NotesPlaceholderView: View {
    var body: some View {
        PlaceholderPage(
            title: "笔记",
            systemImage: "note.text",
            message: "M0 空壳：笔记功能在 M1 到来\n打开就能记，卡片、标签、待办都在路上")
    }
}

struct PrivatePlaceholderView: View {
    var body: some View {
        PlaceholderPage(
            title: "私密",
            systemImage: "lock",
            message: "M0 空壳：私密笔记在 M2 到来\n先去设置页测一下面容探针能不能弹")
    }
}

struct SearchPlaceholderView: View {
    var body: some View {
        PlaceholderPage(
            title: "搜索",
            systemImage: "magnifyingglass",
            message: "M0 空壳：搜索在 M1 到来")
    }
}
