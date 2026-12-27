import SwiftUI

@main
struct DeepSeekBalanceApp: App {
    @StateObject private var store = BalanceStore()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}
