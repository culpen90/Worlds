import SwiftUI
import WorldsRenderer

struct InteractiveMapHost: View {
    let store: GameStore

    var body: some View {
        @Bindable var store = store

        WorldMapView(
            mapFrame: store.mapFrame,
            camera: $store.camera,
            onSelect: { coordinate in
                store.handleMapSelection(coordinate)
            },
            onHover: { coordinate in
                store.handleMapHover(coordinate)
            }
        )
        .accessibilityLabel("World map")
        .accessibilityHint("Click a location to select it. Drag to pan and pinch or scroll to zoom.")
    }
}
