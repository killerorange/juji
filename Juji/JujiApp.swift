import SwiftUI

@main
struct JujiApp: App {
    @StateObject private var store = NoteStore()
    @AppStorage("app.appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .onOpenURL { url in
                    // c 路恢复：外部分享进来的文件先存 Inbox，再到设置页扫描恢复。
                    // 容器内分享目标可能是 LiveContainer 本身，此路不保证通。
                    store.stageIncomingBackup(from: url)
                }
                .preferredColorScheme(appearance == "dark" ? .dark
                                      : appearance == "light" ? .light : nil)
        }
    }
}
