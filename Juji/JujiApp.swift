import SwiftUI

@main
struct JujiApp: App {
    @StateObject private var store = NoteStore()
    @AppStorage("app.appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(appearance == "dark" ? .dark
                                      : appearance == "light" ? .light : nil)
        }
    }
}
