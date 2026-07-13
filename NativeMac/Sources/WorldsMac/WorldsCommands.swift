import AppKit
import SwiftUI

struct WorldsCommands: Commands {
    @FocusedValue(\.gameStore) private var store

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New World…") {
                store?.present(.newWorld)
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("Load World…") {
                store?.loadWorld()
            }
            .keyboardShortcut("o", modifiers: .command)
        }

        CommandGroup(after: .saveItem) {
            Button("Save World") {
                store?.saveWorld()
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(store?.canSave != true)

            Button("Save World As…") {
                store?.saveWorldAs()
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(store?.canSave != true)

            Divider()

            Button("Export Map Image…") {
                store?.exportMapImage()
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(store?.screen != .game)
        }

        CommandMenu("Simulation") {
            Button(store?.isPaused == true ? "Resume" : "Pause") {
                store?.togglePause()
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(store?.canRunSimulation != true)

            Divider()

            ForEach(GameSpeed.allCases) { speed in
                Button {
                    store?.setSpeed(speed)
                } label: {
                    if store?.speed == speed {
                        Label(speed.title, systemImage: "checkmark")
                    } else {
                        Text(speed.title)
                    }
                }
                .keyboardShortcut(KeyEquivalent(Character(String(speed.rawValue + 1))), modifiers: [])
                .disabled(store?.canRunSimulation != true)
            }
        }

        CommandMenu("Map") {
            Picker("Projection", selection: projectionBinding) {
                ForEach(MapPresentation.allCases) { projection in
                    Label(projection.rawValue, systemImage: projection.symbol)
                        .tag(projection)
                }
            }
            .disabled(store?.screen != .game)

            Divider()

            Picker("View", selection: viewBinding) {
                ForEach(BaseMapView.allCases) { view in
                    Label(view.rawValue, systemImage: view.symbol)
                        .tag(view)
                }
            }
            .disabled(store?.screen != .game)

            Menu("Overlay") {
                Picker("Overlay", selection: overlayBinding) {
                    ForEach(MapOverlay.allCases) { overlay in
                        Label(overlay.rawValue, systemImage: overlay.symbol)
                            .tag(overlay)
                    }
                }
            }
            .disabled(store?.screen != .game)

            Divider()

            Button("Toggle Globe") {
                store?.toggleProjection()
            }
            .keyboardShortcut("g", modifiers: .shift)
            .disabled(store?.screen != .game)

            Button("Next View") {
                store?.selectNextView()
            }
            .keyboardShortcut("v", modifiers: [])
            .disabled(store?.screen != .game)

            Button("Clear Overlay") {
                store?.overlay = .none
            }
            .keyboardShortcut("n", modifiers: [])
            .disabled(store?.screen != .game)
        }

        CommandGroup(replacing: .appSettings) {
            SettingsLink {
                Text("Settings…")
            }
            .keyboardShortcut(",", modifiers: .command)
        }

        CommandGroup(replacing: .help) {
            Button("Worlds Help") {
                store?.showHelp()
            }
            .keyboardShortcut("?", modifiers: .command)

            Button("Credits") {
                store?.present(.credits)
            }
        }
    }

    private var projectionBinding: Binding<MapPresentation> {
        Binding(
            get: { store?.mapPresentation ?? .flat },
            set: { store?.mapPresentation = $0 }
        )
    }

    private var viewBinding: Binding<BaseMapView> {
        Binding(
            get: { store?.baseMapView ?? .biomes },
            set: { store?.baseMapView = $0 }
        )
    }

    private var overlayBinding: Binding<MapOverlay> {
        Binding(
            get: { store?.overlay ?? .general },
            set: { store?.overlay = $0 }
        )
    }
}
