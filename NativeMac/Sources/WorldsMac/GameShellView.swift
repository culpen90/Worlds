import SwiftUI

struct GameShellView: View {
    let store: GameStore

    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            MapControlsSidebar(store: store)
                .navigationSplitViewColumnWidth(min: 210, ideal: 250, max: 310)
        } content: {
            WorldViewport(store: store)
                .navigationSplitViewColumnWidth(min: 540, ideal: 800)
        } detail: {
            GameInspectorSidebar(store: store)
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 360)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            GameToolbar(store: store)
        }
    }
}

private struct GameToolbar: ToolbarContent {
    let store: GameStore

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button {
                store.returnToStart()
            } label: {
                Label("Main Menu", systemImage: "house")
            }
            .help("Return to the main menu")

            Button {
                store.present(.newWorld)
            } label: {
                Label("New World", systemImage: "plus")
            }
            .help("Generate a new world (⌘N)")
        }

        ToolbarItemGroup {
            Picker("Mode", selection: modeBinding) {
                ForEach(GameMode.allCases) { mode in
                    Label(mode.rawValue, systemImage: mode.symbol)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)
            .accessibilityLabel("Game mode")

            Button {
                store.saveWorld()
            } label: {
                Label("Save", systemImage: store.hasUnsavedChanges ? "square.and.arrow.down.badge.clock" : "square.and.arrow.down")
            }
            .help("Save world (⌘S)")
            .disabled(!store.canSave)
        }
    }

    private var modeBinding: Binding<GameMode> {
        Binding(
            get: { store.mode },
            set: { store.setMode($0) }
        )
    }
}

private struct MapControlsSidebar: View {
    let store: GameStore

    var body: some View {
        @Bindable var store = store

        List {
            Section("Projection") {
                Picker("Projection", selection: $store.mapPresentation) {
                    ForEach(MapPresentation.allCases) { projection in
                        Label(projection.rawValue, systemImage: projection.symbol)
                            .tag(projection)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .accessibilityLabel("Map projection")
            }

            Section("Map View") {
                ForEach(BaseMapView.allCases) { view in
                    SelectionRow(
                        title: view.rawValue,
                        symbol: view.symbol,
                        isSelected: store.baseMapView == view
                    ) {
                        store.baseMapView = view
                    }
                }
            }

            Section("Overlay") {
                ForEach(OverlayGroup.allCases) { group in
                    DisclosureGroup(group.rawValue, isExpanded: expansionBinding(for: group)) {
                        ForEach(MapOverlay.allCases.filter { $0.group == group }) { overlay in
                            SelectionRow(
                                title: overlay.rawValue,
                                symbol: overlay.symbol,
                                isSelected: store.overlay == overlay
                            ) {
                                store.overlay = overlay
                            }
                        }
                    }
                }
            }

            if store.mode == .editor {
                Section("Editor Tools") {
                    ForEach(EditorTool.allCases) { tool in
                        SelectionRow(
                            title: tool.rawValue,
                            symbol: tool.symbol,
                            isSelected: store.editorTool == tool
                        ) {
                            store.editorTool = tool
                        }
                    }

                    if store.editorTool == .seaLevel {
                        VStack(alignment: .leading, spacing: 7) {
                            LabeledContent("Global sea level") {
                                Text(store.seaLevelLabel)
                                    .monospacedDigit()
                            }
                            HStack {
                                Button {
                                    store.adjustSeaLevel(by: -100)
                                } label: {
                                    Label("Lower 100 meters", systemImage: "minus")
                                }
                                Button {
                                    store.adjustSeaLevel(by: 100)
                                } label: {
                                    Label("Raise 100 meters", systemImage: "plus")
                                }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.bordered)
                        }
                        .accessibilityElement(children: .contain)
                    }

                    HStack {
                        Button {
                            store.undoEditorAction()
                        } label: {
                            Label("Undo", systemImage: "arrow.uturn.backward")
                        }
                        .disabled(!store.canUndo)

                        Button {
                            store.redoEditorAction()
                        } label: {
                            Label("Redo", systemImage: "arrow.uturn.forward")
                        }
                        .disabled(!store.canRedo)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Map")
    }

    private func expansionBinding(for group: OverlayGroup) -> Binding<Bool> {
        Binding(
            get: { store.expandedOverlayGroups.contains(group) },
            set: { expanded in
                if expanded {
                    store.expandedOverlayGroups.insert(group)
                } else {
                    store.expandedOverlayGroups.remove(group)
                }
            }
        )
    }
}

private struct SelectionRow: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 18)
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct WorldViewport: View {
    let store: GameStore

    var body: some View {
        ZStack {
            InteractiveMapHost(store: store)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                WorldHUD(store: store)
                    .padding(14)

                Spacer()

                if store.needsInitialPopulationPlacement {
                    PlacementPrompt(store: store)
                        .padding(.bottom, 12)
                }

                SimulationControls(store: store)
                    .padding(14)
            }
        }
        .background(Color(nsColor: .black))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Interactive world map")
        .accessibilityHint("Use the inspector to read details for the selected location")
    }
}

private struct WorldHUD: View {
    let store: GameStore

    var body: some View {
        HStack(spacing: 10) {
            HUDPill(symbol: store.mode.symbol, text: store.mode.rawValue)
            HUDPill(symbol: store.baseMapView.symbol, text: store.baseMapView.rawValue)

            if store.overlay != .none {
                HUDPill(symbol: store.overlay.symbol, text: store.overlay.rawValue)
            }

            Spacer()

            if store.hasUnsavedChanges {
                HUDPill(symbol: "circle.fill", text: "Edited", tint: .orange)
                    .accessibilityLabel("World has unsaved changes")
            }
        }
    }
}

private struct HUDPill: View {
    let symbol: String
    let text: String
    var tint: Color = .accentColor

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: Capsule())
            .overlay(alignment: .leading) {
                Circle()
                    .fill(tint)
                    .frame(width: 5, height: 5)
                    .padding(.leading, 4)
            }
    }
}

private struct SimulationControls: View {
    let store: GameStore

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(store.formattedDate)
                    .font(.headline.monospacedDigit())
                Text(store.isPaused ? "Simulation paused" : store.speed.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 150, alignment: .leading)

            Divider()
                .frame(height: 30)

            Button {
                store.togglePause()
            } label: {
                Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!store.canRunSimulation)
            .accessibilityLabel(store.isPaused ? "Resume simulation" : "Pause simulation")
            .keyboardShortcut(.space, modifiers: [])

            HStack(spacing: 2) {
                ForEach(GameSpeed.allCases) { speed in
                    Button(speed.compactTitle) {
                        store.setSpeed(speed)
                    }
                    .buttonStyle(SpeedButtonStyle(isSelected: store.speed == speed && !store.isPaused))
                    .help(speed.title)
                    .accessibilityLabel("Set speed to \(speed.title)")
                    .disabled(!store.canRunSimulation)
                }
            }

            Spacer()

            Button {
                store.showEvents.toggle()
            } label: {
                Label("Events", systemImage: "bell")
            }
            .overlay(alignment: .topTrailing) {
                if store.unreadEventCount > 0 {
                    Text("\(store.unreadEventCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(.red, in: Circle())
                        .offset(x: 8, y: -7)
                        .accessibilityHidden(true)
                }
            }
            .popover(isPresented: eventsBinding, arrowEdge: .top) {
                EventsPopover(store: store)
            }
            .accessibilityLabel("Events, \(store.unreadEventCount) unread")
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 16, y: 7)
    }

    private var eventsBinding: Binding<Bool> {
        Binding(
            get: { store.showEvents },
            set: { store.showEvents = $0 }
        )
    }
}

private struct SpeedButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(isSelected ? Color.white : .primary)
            .frame(minWidth: 28, minHeight: 25)
            .background(
                isSelected ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.quaternary.opacity(configuration.isPressed ? 0.8 : 0.45)),
                in: RoundedRectangle(cornerRadius: 6)
            )
    }
}

private struct PlacementPrompt: View {
    let store: GameStore

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.title2)
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("Place the first population")
                    .font(.headline)
                Text("Click any non-ocean location to begin the simulation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button("Place Randomly") {
                store.placeInitialPopulationRandomly()
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
        .accessibilityElement(children: .contain)
    }
}

private struct GameInspectorSidebar: View {
    let store: GameStore

    var body: some View {
        List {
            Section("Location") {
                LocationInspector(snapshot: store.inspector)
            }

            Section("Guided Faction") {
                if let polity = store.guidedPolity {
                    PolityCard(polity: polity, showsPopulation: true)
                    Button("Stop Guiding", role: .destructive) {
                        store.stopGuidingFaction()
                    }
                } else if let selected = store.inspector.polity {
                    Button {
                        store.guideFaction(in: selected)
                    } label: {
                        Label("Guide \(selected.name)", systemImage: "hand.point.up.left.fill")
                    }
                } else {
                    ContentUnavailableView(
                        "No Guided Faction",
                        systemImage: "hand.raised",
                        description: Text("Select a polity on the map to guide its decisions.")
                    )
                }
            }

            Section("Focused Polities") {
                if store.focusedPolities.isEmpty {
                    Text("Focus polities to keep their events and status close at hand.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.focusedPolities) { polity in
                        HStack {
                            PolityCard(polity: polity, showsPopulation: false)
                            Spacer()
                            Button {
                                store.unfocus(polity)
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Stop focusing \(polity.name)")
                        }
                    }
                }

                if let selected = store.inspector.polity,
                   !store.focusedPolities.contains(where: { $0.id == selected.id }) {
                    Button {
                        store.focus(selected)
                    } label: {
                        Label("Focus \(selected.name)", systemImage: "scope")
                    }
                }
            }

            if store.guidedPolity != nil {
                Section("Actions") {
                    ForEach(store.availableActions) { action in
                        Button {
                            store.performAction(action.id)
                        } label: {
                            Label(action.title, systemImage: actionSymbol(action.title))
                        }
                        .disabled(!action.isAvailable)
                        .help(action.unavailableReason ?? action.title)
                    }
                }
            }
        }
        .listStyle(.inset)
        .navigationTitle("Inspector")
    }

    private func actionSymbol(_ action: String) -> String {
        if action.localizedCaseInsensitiveContains("region") { return "map.fill" }
        if action.localizedCaseInsensitiveContains("relationship") { return "heart.fill" }
        if action.localizedCaseInsensitiveContains("invite") { return "person.badge.plus" }
        if action.localizedCaseInsensitiveContains("influence") { return "megaphone.fill" }
        return "sparkles"
    }
}

private struct LocationInspector: View {
    let snapshot: InspectorSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(snapshot.coordinate)
                .font(.headline)

            InspectorRow(label: "Biome", value: snapshot.biome, symbol: "leaf")
            InspectorRow(label: "Region", value: snapshot.region, symbol: "square.3.layers.3d")
            InspectorRow(label: "Region Population", value: snapshot.regionPopulation, symbol: "person.3")
            InspectorRow(label: "Language", value: snapshot.language, symbol: "character.bubble")
            InspectorRow(label: "Vocabulary", value: snapshot.vocabulary, symbol: "textformat.abc")
            InspectorRow(label: "Elevation", value: snapshot.elevation, symbol: "mountain.2")
            InspectorRow(label: "Temperature", value: snapshot.temperature, symbol: "thermometer.medium")
            InspectorRow(label: "Rainfall", value: snapshot.rainfall, symbol: "cloud.rain")
            InspectorRow(label: "Population", value: snapshot.population, symbol: "person.3")

            if let polity = snapshot.polity {
                Divider()
                PolityCard(polity: polity, showsPopulation: false)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct InspectorRow: View {
    let label: String
    let value: String
    let symbol: String

    var body: some View {
        HStack {
            Label(label, systemImage: symbol)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

private struct PolityCard: View {
    let polity: PolitySummary
    let showsPopulation: Bool

    var body: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(polity.color)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(polity.name)
                    .font(.subheadline.weight(.semibold))
                Text(showsPopulation ? "\(polity.kind) · \(polity.population.formatted()) people" : polity.kind)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct EventsPopover: View {
    let store: GameStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("World Events")
                    .font(.headline)
                Spacer()
                Button("Mark All Read") {
                    store.markEventsRead()
                }
                .buttonStyle(.borderless)
            }
            .padding(14)

            Divider()

            if store.events.isEmpty {
                ContentUnavailableView(
                    "No Events Yet",
                    systemImage: "bell.slash",
                    description: Text("Important discoveries and polity changes appear here.")
                )
                .frame(width: 380, height: 250)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.events) { event in
                            Button {
                                store.goTo(event)
                            } label: {
                                HStack(alignment: .top, spacing: 11) {
                                    Image(systemName: event.symbol)
                                        .foregroundStyle(event.isImportant ? Color.orange : Color.accentColor)
                                        .frame(width: 24)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(event.title)
                                                .font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Text(event.date)
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.tertiary)
                                        }
                                        Text(event.message)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.leading)
                                            .lineLimit(3)
                                    }
                                }
                                .contentShape(Rectangle())
                                .padding(12)
                            }
                            .buttonStyle(.plain)

                            Divider()
                        }
                    }
                }
                .frame(width: 400, height: 330)
            }
        }
    }
}
