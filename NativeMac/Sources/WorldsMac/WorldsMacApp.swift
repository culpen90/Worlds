import AppKit
import SwiftUI

@main
struct WorldsMacApp: App {
    @State private var store = GameStore()

    var body: some Scene {
        WindowGroup("Worlds") {
            RootView(store: store)
                .frame(minWidth: 960, minHeight: 640)
                .focusedSceneValue(\.gameStore, store)
        }
        .defaultSize(width: 1_280, height: 800)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            WorldsCommands()
        }

        Settings {
            SettingsView(store: store)
                .frame(width: 560, height: 520)
        }
    }
}

private struct GameStoreFocusedKey: FocusedValueKey {
    typealias Value = GameStore
}

extension FocusedValues {
    var gameStore: GameStore? {
        get { self[GameStoreFocusedKey.self] }
        set { self[GameStoreFocusedKey.self] = newValue }
    }
}
