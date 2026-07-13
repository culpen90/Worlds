import AppKit
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers
import WorldsCore
import WorldsRenderer

@MainActor
@Observable
final class GameStore {
    var screen: AppScreen = .start
    var presentedSheet: SheetDestination?
    var alert: AppAlert?

    var isGenerating = false
    var generationProgress = 0.0
    var generationStage = "Preparing terrain…"

    var mode: GameMode = .simulator
    var speed: GameSpeed = .year
    var isPaused = true
    var mapPresentation: MapPresentation = .flat {
        didSet {
            camera.projection = mapPresentation == .flat ? .flat : .globe
            camera.clampInPlace()
        }
    }
    var baseMapView: BaseMapView = .biomes {
        didSet { refreshMapFrame() }
    }
    var overlay: MapOverlay = .general {
        didSet { refreshMapFrame() }
    }
    var editorTool: EditorTool = .altitude
    var expandedOverlayGroups: Set<OverlayGroup> = [.general, .population, .polities]

    var camera = MapCameraState.flatOverview
    var mapFrame: MapFrame?
    var inspector = InspectorSnapshot.empty
    var focusedPolities: [PolitySummary] = []
    var guidedPolity: PolitySummary?
    var events: [WorldEventItem] = []
    var toasts: [ToastItem] = []
    var unreadEventCount = 0
    var showEvents = false
    var guidedActionSelection: GuidedActionSelectionPresentation?
    var pendingDecision: DecisionPresentation?

    var settings = AppSettings()
    var hasUnsavedChanges = false
    var needsInitialPopulationPlacement = false

    private(set) var worldState: WorldState?
    private var selectedCellID: Int?
    private var focusedPolityIDs: Set<String> = []
    private var guidedFactionID: String?
    private var pendingInitialPopulation = 1_000
    private var saveURL: URL?
    private var lastAutosaveDate = Date.distantPast
    private var lastAutosaveDay: Int64 = 0
    private var undoStack: [EditorChangeRecord] = []
    private var redoStack: [EditorChangeRecord] = []
    private var simulationFrameCounter = 0
    private var interactionResumeState: (wasPaused: Bool, speed: GameSpeed)?
    private var baseModCatalog: BaseModCatalog?

    @ObservationIgnored private var generationTask: Task<Void, Never>?
    @ObservationIgnored private var simulationTask: Task<Void, Never>?
    @ObservationIgnored private var autosaveTask: Task<Void, Never>?
    @ObservationIgnored private var mapFrameTask: Task<Void, Never>?

    init() {
        settings = Self.loadSettings()
        baseModCatalog = try? BaseModCatalog.loadBundled()
        startAutosaveMonitor()
    }

    deinit {
        generationTask?.cancel()
        simulationTask?.cancel()
        autosaveTask?.cancel()
        mapFrameTask?.cancel()
    }

    var canSave: Bool { worldState != nil && !isGenerating }

    var canRunSimulation: Bool {
        mode == .simulator && !needsInitialPopulationPlacement && worldState?.populationGroups.isEmpty == false
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var seaLevelLabel: String {
        "\(Int(worldState?.configuration.seaLevel ?? 0).formatted()) m"
    }

    var formattedDate: String {
        guard let currentDay = worldState?.currentDay else { return "Year 0 · Day 1" }
        let year = currentDay / 365
        let day = currentDay % 365 + 1
        return "Year \(year.formatted()) · Day \(day)"
    }

    var availableActions: [GuidedActionItem] {
        guard let state = worldState, let guidedFactionID else { return [] }
        return GuidedFactionAction.allCases.map { action in
            let availability = GuidedFactionActionEngine.availability(
                of: action,
                for: guidedFactionID,
                in: state
            )
            return GuidedActionItem(
                id: action.rawValue,
                title: actionTitle(action),
                isAvailable: availability.isAvailable,
                unavailableReason: availability.reasons.isEmpty
                    ? nil
                    : availability.reasons.joined(separator: " ")
            )
        }
    }

    func present(_ sheet: SheetDestination) {
        presentedSheet = sheet
    }

    func generateWorld(_ configuration: NewWorldConfiguration) {
        generationTask?.cancel()
        stopSimulation()

        isGenerating = true
        generationProgress = 0.02
        generationStage = "Reading Base world content…"
        alert = nil

        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                baseModCatalog = try BaseModCatalog.loadBundled()
                try Task.checkCancellation()
                generationProgress = 0.12
                generationStage = "Raising continents and mountain ranges…"

                let coreConfiguration = WorldConfiguration(
                    seed: UInt64(configuration.seed),
                    initialPopulation: configuration.placePopulationManually || configuration.mode == .editor || configuration.heightmapURL != nil
                        ? 0
                        : configuration.initialPopulation
                )

                let importedHeightmap: Heightmap?
                if let heightmapURL = configuration.heightmapURL {
                    generationStage = "Reading heightmap…"
                    importedHeightmap = try await Task.detached(priority: .userInitiated) {
                        try HeightmapImporter.load(heightmapURL)
                    }.value
                } else {
                    importedHeightmap = nil
                }

                var state = try await Task.detached(priority: .userInitiated) {
                    if let importedHeightmap {
                        return try WorldGenerator.generate(
                            configuration: coreConfiguration,
                            heightmap: importedHeightmap
                        )
                    }
                    return try WorldGenerator.generate(configuration: coreConfiguration)
                }.value

                if importedHeightmap != nil,
                   configuration.mode == .simulator,
                   !configuration.placePopulationManually {
                    try WorldGenerator.placeInitialPopulation(
                        in: &state,
                        population: configuration.initialPopulation
                    )
                }

                try Task.checkCancellation()
                generationProgress = 0.82
                generationStage = "Coloring biomes and waterways…"

                let frame = try await Task.detached(priority: .userInitiated) {
                    try MapFrameFactory.make(
                        state: state,
                        view: .biomes,
                        overlay: .general,
                        selectedCellID: nil
                    )
                }.value

                try Task.checkCancellation()
                generationProgress = 1
                generationStage = "Opening the world…"

                worldState = state
                mapFrame = frame
                mode = configuration.mode
                speed = configuration.startingSpeed
                isPaused = configuration.mode == .editor
                needsInitialPopulationPlacement = configuration.placePopulationManually
                pendingInitialPopulation = configuration.initialPopulation
                saveURL = nil
                selectedCellID = nil
                inspector = .empty
                focusedPolityIDs.removeAll()
                focusedPolities.removeAll()
                guidedFactionID = nil
                guidedPolity = nil
                undoStack.removeAll()
                redoStack.removeAll()
                camera = mapPresentation == .flat ? .flatOverview : .rotatingGlobe
                hasUnsavedChanges = true
                updateEvents(from: state, markUnread: false)

                try await Task.sleep(for: .milliseconds(180))
                isGenerating = false
                screen = .game
                presentPendingDecisionIfNeeded()

                if configuration.mode == .simulator && !needsInitialPopulationPlacement {
                    startSimulationIfNeeded()
                }
            } catch is CancellationError {
                isGenerating = false
            } catch {
                isGenerating = false
                alert = AppAlert(
                    title: "World Generation Failed",
                    message: error.localizedDescription
                )
            }
        }
    }

    func cancelGeneration() {
        generationTask?.cancel()
        generationTask = nil
        isGenerating = false
    }

    func setMode(_ newMode: GameMode) {
        guard mode != newMode else { return }
        mode = newMode
        if newMode == .editor {
            isPaused = true
            stopSimulation()
        } else {
            needsInitialPopulationPlacement = worldState?.populationGroups.isEmpty == true
            startSimulationIfNeeded()
        }
    }

    func setSpeed(_ newSpeed: GameSpeed) {
        speed = newSpeed
        isPaused = false
        startSimulationIfNeeded()
    }

    func togglePause() {
        guard canRunSimulation else { return }
        isPaused.toggle()
        if isPaused {
            stopSimulation()
        } else {
            startSimulationIfNeeded()
        }
    }

    func toggleProjection() {
        mapPresentation = mapPresentation == .flat ? .globe : .flat
    }

    func selectNextView() {
        let all = BaseMapView.allCases
        guard let index = all.firstIndex(of: baseMapView) else { return }
        baseMapView = all[(index + 1) % all.count]
    }

    func handleMapSelection(_ coordinate: NormalizedMapCoordinate) {
        guard var state = worldState else { return }
        let point = gridPoint(for: coordinate, in: state)

        if needsInitialPopulationPlacement {
            guard state.cell(at: point)?.isLand == true else {
                alert = AppAlert(
                    title: "Choose a Land Location",
                    message: "The first population cannot settle in the ocean. Choose a land biome to begin."
                )
                return
            }
            do {
                try WorldGenerator.placeInitialPopulation(
                    in: &state,
                    population: pendingInitialPopulation,
                    preferredPoint: point
                )
                worldState = state
                needsInitialPopulationPlacement = false
                hasUnsavedChanges = true
                updateEvents(from: state, markUnread: true)
                showToast(
                    title: "The first people have settled",
                    message: "The simulation is ready to begin.",
                    symbol: "person.3.fill"
                )
                refreshMapFrame()
                startSimulationIfNeeded()
            } catch {
                alert = AppAlert(title: "Choose a Land Location", message: "The first population cannot settle in the ocean.")
            }
            return
        }

        guard let cellID = state.cellID(at: point) else { return }
        selectedCellID = cellID
        updateInspector(cellID: cellID, state: state)

        if mode == .editor {
            applyEditorStroke(at: point)
        } else {
            refreshMapFrame()
        }
    }

    func handleMapHover(_ coordinate: NormalizedMapCoordinate?) {
        guard let coordinate, let state = worldState else {
            if selectedCellID == nil { inspector = .empty }
            return
        }
        let point = gridPoint(for: coordinate, in: state)
        if let cellID = state.cellID(at: point) {
            updateInspector(cellID: cellID, state: state)
        }
    }

    func placeInitialPopulationRandomly() {
        guard var state = worldState else { return }
        do {
            try WorldGenerator.placeInitialPopulation(
                in: &state,
                population: pendingInitialPopulation
            )
            worldState = state
            needsInitialPopulationPlacement = false
            hasUnsavedChanges = true
            updateEvents(from: state, markUnread: true)
            refreshMapFrame()
            startSimulationIfNeeded()
        } catch {
            alert = AppAlert(title: "Population Placement Failed", message: error.localizedDescription)
        }
    }

    func focus(_ polity: PolitySummary) {
        focusedPolityIDs.insert(polity.id)
        updatePolityProjections()
    }

    func unfocus(_ polity: PolitySummary) {
        focusedPolityIDs.remove(polity.id)
        updatePolityProjections()
    }

    func guideFaction(in polity: PolitySummary) {
        guard let corePolity = worldState?.polities.first(where: { $0.id == polity.id }) else { return }
        guidedFactionID = corePolity.dominantFactionID
        updatePolityProjections()
        showToast(
            title: "Guiding \(polity.name)",
            message: "Its decisions and available actions now appear in the inspector.",
            symbol: "hand.point.up.left.fill"
        )
    }

    func stopGuidingFaction() {
        guidedFactionID = nil
        guidedPolity = nil
    }

    func performAction(_ actionID: String) {
        guard let state = worldState,
              let guidedFactionID,
              let action = GuidedFactionAction(rawValue: actionID)
        else { return }

        let availability = GuidedFactionActionEngine.availability(
            of: action,
            for: guidedFactionID,
            in: state
        )
        guard availability.isAvailable else {
            alert = AppAlert(
                title: "Action Unavailable",
                message: availability.reasons.joined(separator: "\n")
            )
            return
        }

        if availability.validCellIDs.count > 1 {
            let request = GuidedActionSelectionPresentation(
                actionID: actionID,
                actionTitle: actionTitle(action),
                targetKind: .cell,
                targets: availability.validCellIDs.compactMap { cellTarget($0, in: state) }
            )
            guidedActionSelection = request
            beginInteractionPause()
            presentedSheet = .guidedActionTarget(request)
            return
        }

        if availability.validFactionIDs.count > 1 {
            let request = GuidedActionSelectionPresentation(
                actionID: actionID,
                actionTitle: actionTitle(action),
                targetKind: .faction,
                targets: availability.validFactionIDs.compactMap { factionTarget($0, in: state) }
            )
            guidedActionSelection = request
            beginInteractionPause()
            presentedSheet = .guidedActionTarget(request)
            return
        }

        let selection = GuidedActionSelection(
            cellID: availability.validCellIDs.first,
            factionID: availability.validFactionIDs.first
        )
        resolveGuidedAction(action, selection: selection)
        presentPendingDecisionIfNeeded()
    }

    func chooseGuidedActionTarget(_ targetID: String) {
        guard let request = guidedActionSelection,
              let action = GuidedFactionAction(rawValue: request.actionID)
        else { return }

        let selection: GuidedActionSelection
        switch request.targetKind {
        case .cell:
            selection = GuidedActionSelection(cellID: Int(targetID), factionID: nil)
        case .faction:
            selection = GuidedActionSelection(cellID: nil, factionID: targetID)
        }
        guidedActionSelection = nil
        presentedSheet = nil
        resolveGuidedAction(action, selection: selection)
        if worldState?.pendingDecisions.isEmpty == false {
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                self?.presentPendingDecisionIfNeeded()
            }
        } else {
            finishInteractionPause()
        }
    }

    func cancelGuidedActionSelection() {
        guidedActionSelection = nil
        finishInteractionPause()
    }

    @discardableResult
    func resolveDecision(_ optionID: String) -> Bool {
        guard var state = worldState, let decision = pendingDecision else { return false }
        do {
            let resolution = try ScriptedContentRuntime.resolve(
                decisionID: decision.id,
                optionID: optionID,
                in: &state
            )
            worldState = state
            pendingDecision = nil
            hasUnsavedChanges = true
            updateEvents(from: state, markUnread: true)
            updatePolityProjections()
            refreshMapFrame()
            showToast(
                title: "Decision resolved",
                message: resolution.summary,
                symbol: "checkmark.bubble.fill"
            )
            continueAfterDecision(using: state)
            return true
        } catch let ScriptedContentError.optionUnavailable(reasons) {
            alert = AppAlert(title: "Option Unavailable", message: reasons.joined(separator: "\n"))
        } catch {
            alert = AppAlert(title: "Decision Failed", message: String(describing: error))
        }
        return false
    }

    @discardableResult
    func cancelDecision() -> Bool {
        guard var state = worldState, let decision = pendingDecision else { return false }
        do {
            try ScriptedContentRuntime.cancel(decisionID: decision.id, in: &state)
            worldState = state
            pendingDecision = nil
            hasUnsavedChanges = true
            continueAfterDecision(using: state)
            return true
        } catch {
            alert = AppAlert(title: "Decision Cannot Be Canceled", message: String(describing: error))
        }
        return false
    }

    private func resolveGuidedAction(_ action: GuidedFactionAction, selection: GuidedActionSelection) {
        guard var state = worldState, let guidedFactionID else { return }
        do {
            let outcome = try GuidedFactionActionEngine.perform(
                action,
                for: guidedFactionID,
                selection: selection,
                in: &state
            )
            worldState = state
            hasUnsavedChanges = true
            updateEvents(from: state, markUnread: true)
            updatePolityProjections()
            refreshMapFrame()
            showToast(
                title: actionTitle(action),
                message: outcome.summary,
                symbol: outcome.accepted ? "checkmark.circle.fill" : "info.circle.fill"
            )
        } catch let GuidedActionError.unavailable(reasons) {
            alert = AppAlert(title: "Action Unavailable", message: reasons.joined(separator: "\n"))
        } catch {
            alert = AppAlert(title: "Action Failed", message: String(describing: error))
        }
    }

    private func cellTarget(_ cellID: Int, in state: WorldState) -> GuidedTargetItem? {
        guard state.cells.indices.contains(cellID) else { return nil }
        let cell = state.cells[cellID]
        let region = state.regions.first { $0.cellIDs.contains(cellID) }
        return GuidedTargetItem(
            id: String(cellID),
            title: region?.name ?? "Region near \(cell.point.x), \(cell.point.y)",
            subtitle: "Cell \(cell.point.x), \(cell.point.y) · \(readableBiome(cell.biome))",
            detail: "Population \(Int(region?.population ?? 0).formatted()) · Fertility \(cell.fertility.formatted(.percent.precision(.fractionLength(0)))) · Accessibility \(cell.accessibility.formatted(.percent.precision(.fractionLength(0))))",
            symbol: "map.fill"
        )
    }

    private func factionTarget(_ factionID: String, in state: WorldState) -> GuidedTargetItem? {
        guard let faction = state.factions.first(where: { $0.id == factionID }) else { return nil }
        let polityName = faction.polityID.flatMap { polityID in
            state.polities.first(where: { $0.id == polityID })?.name
        } ?? "Independent clan"
        return GuidedTargetItem(
            id: factionID,
            title: faction.name,
            subtitle: polityName,
            detail: "Influence \(faction.influence.formatted(.number.precision(.fractionLength(2))))",
            symbol: "person.2.fill"
        )
    }

    private func beginInteractionPause() {
        guard interactionResumeState == nil else { return }
        interactionResumeState = (isPaused, speed)
        isPaused = true
        stopSimulation()
    }

    private func finishInteractionPause() {
        guard let resumeState = interactionResumeState else { return }
        interactionResumeState = nil
        speed = resumeState.speed
        isPaused = resumeState.wasPaused
        if !resumeState.wasPaused {
            startSimulationIfNeeded()
        }
    }

    private func continueAfterDecision(using state: WorldState) {
        if state.pendingDecisions.isEmpty {
            finishInteractionPause()
        } else {
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                self?.presentPendingDecisionIfNeeded()
            }
        }
    }

    private func presentPendingDecisionIfNeeded() {
        guard pendingDecision == nil,
              guidedActionSelection == nil,
              presentedSheet == nil,
              let request = worldState?.pendingDecisions.first
        else { return }

        let presentation = decisionPresentation(request)
        pendingDecision = presentation
        beginInteractionPause()
        presentedSheet = .decision(presentation)
    }

    private func decisionPresentation(_ request: PendingDecisionRequest) -> DecisionPresentation {
        if baseModCatalog == nil {
            baseModCatalog = try? BaseModCatalog.loadBundled()
        }
        let definition = baseModCatalog?.decisions.first { $0.id == request.definitionID }
        let options = request.options.map { option in
            let definitionOption = definition?.options.first { $0.id == option.id }
            let effects = definitionOption?.effects?.map { effect in
                DecisionEffectPresentation(
                    id: effect.id,
                    summary: readableContentText(effect.text)
                )
            } ?? []
            return DecisionOptionPresentation(
                id: option.id,
                title: readableContentText(option.title),
                effects: effects,
                isAvailable: option.isAvailable,
                unavailableReason: option.unavailabilityReasons.isEmpty
                    ? nil
                    : option.unavailabilityReasons.joined(separator: " ")
            )
        }
        return DecisionPresentation(
            id: request.id,
            title: readableContentText(request.title),
            description: readableContentText(request.body),
            options: options,
            allowsCancellation: request.allowsCancellation
        )
    }

    private func readableContentText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "<<", with: "")
            .replacingOccurrences(of: ">>", with: "")
            .replacingOccurrences(of: "\\n", with: "\n")
    }

    func goTo(_ event: WorldEventItem) {
        guard let state = worldState,
              let coreEvent = state.events.first(where: { $0.id == event.id }),
              let cellID = coreEvent.cellID,
              state.cells.indices.contains(cellID)
        else {
            showEvents = false
            return
        }

        let point = state.cells[cellID].point
        camera.centerU = (Double(point.x) + 0.5) / Double(state.configuration.width)
        camera.centerV = (Double(point.y) + 0.5) / Double(state.configuration.height)
        camera.zoom = max(camera.zoom, 2)
        camera.clampInPlace()
        selectedCellID = cellID
        updateInspector(cellID: cellID, state: state)
        showEvents = false
        refreshMapFrame()
    }

    func markEventsRead() {
        unreadEventCount = 0
    }

    func undoEditorAction() {
        guard var state = worldState, let record = undoStack.popLast() else { return }
        record.revert(on: &state)
        redoStack.append(record)
        worldState = state
        hasUnsavedChanges = true
        refreshMapFrame()
    }

    func redoEditorAction() {
        guard var state = worldState, let record = redoStack.popLast() else { return }
        record.apply(to: &state)
        undoStack.append(record)
        worldState = state
        hasUnsavedChanges = true
        refreshMapFrame()
    }

    func adjustSeaLevel(by amount: Double) {
        guard var state = worldState else { return }
        let record = WorldEditor.setSeaLevel(
            state.configuration.seaLevel + amount,
            in: &state
        )
        guard record.seaLevelBefore != record.seaLevelAfter else { return }
        undoStack.append(record)
        redoStack.removeAll()
        worldState = state
        hasUnsavedChanges = true
        updateEvents(from: state, markUnread: false)
        refreshMapFrame()
    }

    func loadWorld() {
        let panel = NSOpenPanel()
        panel.title = "Load World"
        panel.prompt = "Load"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [
            UTType(filenameExtension: "worlds") ?? .data,
            UTType(filenameExtension: "plnt") ?? .data,
            .json
        ]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadWorld(from: url)
    }

    func saveWorld() {
        guard saveURL != nil else {
            saveWorldAs()
            return
        }
        writeWorld(to: saveURL!)
    }

    func saveWorldAs() {
        guard worldState != nil else { return }
        let panel = NSSavePanel()
        panel.title = "Save World"
        panel.prompt = "Save"
        panel.nameFieldStringValue = suggestedSaveName
        panel.allowedContentTypes = [UTType(filenameExtension: "worlds") ?? .json]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        writeWorld(to: url)
    }

    func exportMapImage() {
        guard let frame = mapFrame else { return }
        let panel = NSSavePanel()
        panel.title = "Export Map Image"
        panel.prompt = "Export"
        panel.nameFieldStringValue = "\(suggestedSaveName.replacingOccurrences(of: ".worlds", with: ""))_\(mapPresentation.rawValue.lowercased().replacingOccurrences(of: " ", with: "_"))_\(baseMapView.rawValue.lowercased()).png"
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try frame.writePNG(
                camera: camera,
                outputSize: CGSize(width: 1_600, height: 1_000),
                to: url
            )
            showToast(title: "Map exported", message: url.lastPathComponent, symbol: "photo.badge.checkmark")
        } catch {
            alert = AppAlert(title: "Export Failed", message: error.localizedDescription)
        }
    }

    func returnToStart() {
        if hasUnsavedChanges {
            performAutosave(force: true)
        }
        stopSimulation()
        screen = .start
    }

    func showHelp() {
        alert = AppAlert(
            title: "Worlds Help",
            message: "Generate a world, choose Simulator or Map Editor, and inspect any location. In Simulator mode, use Space to pause and 1–8 to change speed. Select a polity to focus it or guide its faction. Use the sidebar to explore map views and overlays."
        )
    }

    func persistSettings(_ settings: AppSettings) {
        self.settings = settings
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
    }

    func applicationWillClose() {
        performAutosave(force: true)
        stopSimulation()
    }

    func dismissToast(_ id: UUID) {
        toasts.removeAll { $0.id == id }
    }

    private func startSimulationIfNeeded() {
        guard canRunSimulation, !isPaused, simulationTask == nil else { return }

        simulationTask = Task { [weak self] in
            let clock = ContinuousClock()
            var lastTick = clock.now
            var dayRemainder = 0.0
            var previousSpeed = self?.speed
            while !Task.isCancelled {
                guard let self else { return }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }

                let tickStart = clock.now
                let elapsed = lastTick.duration(to: tickStart)
                lastTick = tickStart
                guard var state = worldState else { return }
                let coreSpeed = coreSimulationSpeed
                if previousSpeed != speed {
                    previousSpeed = speed
                    dayRemainder = 0
                }

                let days: Int
                if coreSpeed == .unlimited {
                    days = coreSpeed.daysPerStep
                } else {
                    dayRemainder += Double(coreSpeed.maximumDaysPerSecond) * elapsed.secondsValue
                    let dueDays = Int(dayRemainder.rounded(.down))
                    days = min(dueDays, coreSpeed.daysPerStep)
                    dayRemainder -= Double(days)
                }

                guard days > 0 else { continue }

                let result = await Task.detached(priority: .userInitiated) {
                    let report = SimulationEngine.advance(&state, by: days)
                    return (state, report)
                }.value

                guard !Task.isCancelled else { return }
                worldState = result.0
                hasUnsavedChanges = true
                simulationFrameCounter += 1
                updateEvents(from: result.0, markUnread: !result.1.newEvents.isEmpty)
                updatePolityProjections()
                presentPendingDecisionIfNeeded()

                if simulationFrameCounter.isMultiple(of: 4) || overlay == .population || overlay == .migration || overlay == .territory {
                    refreshMapFrame()
                }

            }
        }
    }

    private func stopSimulation() {
        simulationTask?.cancel()
        simulationTask = nil
    }

    private func applyEditorStroke(at point: GridPoint) {
        guard editorTool != .seaLevel else { return }
        guard var state = worldState else { return }
        let specification = editorStrokeSpecification
        let record = WorldEditor.apply(
            BrushStroke(
                tool: specification.tool,
                center: point,
                radius: specification.radius,
                strength: specification.strength
            ),
            to: &state
        )

        guard !record.changes.isEmpty else { return }
        undoStack.append(record)
        redoStack.removeAll()
        worldState = state
        hasUnsavedChanges = true
        updateEvents(from: state, markUnread: false)
        refreshMapFrame()
    }

    private var editorStrokeSpecification: (tool: WorldsCore.EditorTool, radius: Double, strength: Double) {
        switch editorTool {
        case .altitude:
            (.altitude, 9, 550)
        case .seaLevel:
            (.seaLevel, 0.5, 0)
        case .temperature:
            (.temperature, 14, 1.5)
        case .rainfall:
            (.rainfall, 14, 120)
        case .altitudeBrush:
            (.altitude, 5, 300)
        case .temperatureBrush:
            (.temperature, 6, 0.8)
        case .rainfallBrush:
            (.rainfall, 6, 75)
        }
    }

    private func refreshMapFrame() {
        guard let state = worldState else { return }
        let view = baseMapView
        let selectedOverlay = overlay
        let selected = selectedCellID

        mapFrameTask?.cancel()
        mapFrameTask = Task { [weak self] in
            do {
                let frame = try await Task.detached(priority: .userInitiated) {
                    try MapFrameFactory.make(
                        state: state,
                        view: view,
                        overlay: selectedOverlay,
                        selectedCellID: selected
                    )
                }.value
                guard !Task.isCancelled else { return }
                self?.mapFrame = frame
            } catch is CancellationError {
                return
            } catch {
                self?.alert = AppAlert(title: "Map Rendering Failed", message: error.localizedDescription)
            }
        }
    }

    private func gridPoint(for coordinate: NormalizedMapCoordinate, in state: WorldState) -> GridPoint {
        let x = min(state.configuration.width - 1, max(0, Int(coordinate.u * Double(state.configuration.width))))
        let y = min(state.configuration.height - 1, max(0, Int(coordinate.v * Double(state.configuration.height))))
        return GridPoint(x: x, y: y)
    }

    private func updateInspector(cellID: Int, state: WorldState) {
        guard state.cells.indices.contains(cellID) else { return }
        let cell = state.cells[cellID]
        let population = state.populationGroups
            .filter { $0.cellID == cellID }
            .reduce(0) { $0 + $1.population }
        let polity = state.polities.first { $0.territoryCellIDs.contains(cellID) }
        let region = state.regions.first { $0.cellIDs.contains(cellID) }
        let languages = state.languages.filter { $0.cellIDs.contains(cellID) }
        let languageText: String
        let vocabularyText: String
        if let firstLanguage = languages.first {
            languageText = languages.count > 1
                ? "\(firstLanguage.name) +\(languages.count - 1)"
                : firstLanguage.name
            vocabularyText = firstLanguage.vocabulary
                .sorted(by: { $0.key < $1.key })
                .prefix(3)
                .map { "\($0.key): \($0.value)" }
                .joined(separator: " · ")
        } else {
            languageText = "No recorded language"
            vocabularyText = "—"
        }

        inspector = InspectorSnapshot(
            coordinate: "Cell \(cell.point.x), \(cell.point.y)",
            biome: readableBiome(cell.biome),
            region: region?.name ?? "Unassigned",
            regionPopulation: region.map { Int($0.population).formatted() } ?? "—",
            language: languageText,
            vocabulary: vocabularyText,
            elevation: "\(Int(cell.altitude).formatted()) m",
            temperature: "\(cell.temperature.formatted(.number.precision(.fractionLength(1)))) °C",
            rainfall: "\(Int(cell.rainfall).formatted()) mm",
            population: population > 0 ? Int(population).formatted() : "Uninhabited",
            polity: polity.map { politySummary($0, in: state) }
        )
    }

    private func updatePolityProjections() {
        guard let state = worldState else {
            focusedPolities = []
            guidedPolity = nil
            return
        }

        focusedPolities = state.polities
            .filter { focusedPolityIDs.contains($0.id) }
            .map { politySummary($0, in: state) }

        if let guidedFactionID,
           let faction = state.factions.first(where: { $0.id == guidedFactionID }),
           let polityID = faction.polityID,
           let polity = state.polities.first(where: { $0.id == polityID }) {
            guidedPolity = politySummary(polity, in: state)
        } else {
            guidedPolity = nil
        }
    }

    private func politySummary(_ polity: Polity, in state: WorldState) -> PolitySummary {
        let population = state.populationGroups
            .filter { group in
                guard let factionID = group.factionID else { return false }
                return polity.factionIDs.contains(factionID)
            }
            .reduce(0) { $0 + $1.population }

        return PolitySummary(
            id: polity.id,
            name: polity.name,
            kind: polity.kind.rawValue.capitalized,
            population: Int(population),
            color: polityColor(polity.id)
        )
    }

    private func updateEvents(from state: WorldState, markUnread: Bool) {
        let previousCount = events.count
        events = state.events.suffix(120).reversed().map { event in
            WorldEventItem(
                id: event.id,
                title: eventTitle(event.kind),
                message: event.summary,
                symbol: eventSymbol(event.kind),
                date: format(day: event.day),
                isImportant: event.kind == .discovery || event.kind == .tribeFormed || event.kind == .populationFounded
            )
        }

        if markUnread, events.count > previousCount {
            unreadEventCount += events.count - previousCount
        }

        if let message = state.messages.last,
           !toasts.contains(where: { $0.message == message.body }) {
            showToast(
                title: message.title,
                message: message.body,
                symbol: message.severity == .warning ? "exclamationmark.triangle.fill" : "bell.badge.fill"
            )
        }
    }

    private func loadWorld(from url: URL) {
        do {
            let isLegacy = url.pathExtension.lowercased() == "plnt"
            let state: WorldState
            let legacyWarnings: [LegacyImportWarning]
            if isLegacy {
                let result = try LegacyPlntImporter.import(from: url)
                state = result.state
                legacyWarnings = result.warnings
            } else {
                state = try WorldSaveCodec.read(from: url)
                legacyWarnings = []
            }
            worldState = state
            saveURL = isLegacy ? nil : url
            screen = .game
            mode = .simulator
            speed = .year
            isPaused = true
            needsInitialPopulationPlacement = state.populationGroups.isEmpty
            pendingInitialPopulation = state.configuration.initialPopulation
            selectedCellID = nil
            inspector = .empty
            undoStack.removeAll()
            redoStack.removeAll()
            hasUnsavedChanges = isLegacy
            updateEvents(from: state, markUnread: false)
            updatePolityProjections()
            refreshMapFrame()
            presentPendingDecisionIfNeeded()
            if isLegacy {
                showToast(
                    title: "Legacy world imported",
                    message: "Save this world to convert it to the native format.",
                    symbol: "arrow.triangle.2.circlepath"
                )
                if !legacyWarnings.isEmpty {
                    alert = AppAlert(
                        title: "Imported with Compatibility Warnings",
                        message: legacyWarnings.map(\.message).joined(separator: "\n\n")
                    )
                }
            } else {
                showToast(title: "World loaded", message: url.lastPathComponent, symbol: "folder.badge.checkmark")
            }
        } catch {
            alert = AppAlert(
                title: "Could Not Load World",
                message: error.localizedDescription
            )
        }
    }

    private func writeWorld(to url: URL) {
        guard let state = worldState else { return }
        do {
            try WorldSaveCodec.write(state, to: url)
            saveURL = url
            hasUnsavedChanges = false
            showToast(title: "World saved", message: url.lastPathComponent, symbol: "checkmark.circle.fill")
        } catch {
            alert = AppAlert(title: "Could Not Save World", message: error.localizedDescription)
        }
    }

    private func startAutosaveMonitor() {
        autosaveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self else { return }
                performAutosave(force: false)
            }
        }
    }

    private func performAutosave(force: Bool) {
        guard let state = worldState, hasUnsavedChanges, settings.autosaveMode != .off else { return }

        let realTimeDue = Date().timeIntervalSince(lastAutosaveDate) >= settings.autosaveMinutes * 60
        let gameTimeDue = Double(state.currentDay - lastAutosaveDay) >= settings.autosaveYears * 365
        let shouldSave: Bool
        switch settings.autosaveMode {
        case .off: shouldSave = false
        case .realTime: shouldSave = realTimeDue
        case .gameTime: shouldSave = gameTimeDue
        case .either: shouldSave = realTimeDue || gameTimeDue
        }

        guard force || shouldSave else { return }
        do {
            try WorldSaveCodec.write(state, to: autosaveURL)
            lastAutosaveDate = Date()
            lastAutosaveDay = state.currentDay
        } catch {
            if force { return }
            alert = AppAlert(title: "Autosave Failed", message: error.localizedDescription)
        }
    }

    private var autosaveURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "Worlds/Autosaves/Autosave.worlds")
    }

    private var suggestedSaveName: String {
        let seed = worldState?.configuration.seed ?? 0
        return "world_\(seed)_year_\((worldState?.currentDay ?? 0) / 365).worlds"
    }

    private func showToast(title: String, message: String, symbol: String) {
        let toast = ToastItem(title: title, message: message, symbol: symbol)
        toasts.append(toast)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            self?.dismissToast(toast.id)
        }
    }

    private func eventTitle(_ kind: WorldEventKind) -> String {
        switch kind {
        case .worldGenerated: "World Generated"
        case .populationFounded: "A People Emerge"
        case .populationGrowth: "Population Change"
        case .migration: "Migration"
        case .culturalShift: "Cultural Shift"
        case .discovery: "Discovery"
        case .tribeFormed: "Tribe Formed"
        case .guidedAction: "Guided Action"
        case .scriptedEvent: "World Event"
        case .decisionRequested: "Decision Required"
        case .decisionResolved: "Decision Resolved"
        case .editorChange: "Map Edited"
        }
    }

    private func actionTitle(_ action: GuidedFactionAction) -> String {
        switch action {
        case .expandTowardRegion: "Expand toward region"
        case .performInfluenceDemand: "Perform influence demand"
        case .formNewTribe: "Form a new tribe"
        case .improveNeighborRelationship: "Improve neighbor relationship"
        case .inviteClanToJoin: "Invite clan to join"
        }
    }

    private var coreSimulationSpeed: WorldsCore.SimulationSpeed {
        switch speed {
        case .day: .oneDay
        case .week: .oneWeek
        case .month: .oneMonth
        case .year: .oneYear
        case .decade: .tenYears
        case .century: .hundredYears
        case .millennium: .thousandYears
        case .unlimited: .unlimited
        }
    }

    private func eventSymbol(_ kind: WorldEventKind) -> String {
        switch kind {
        case .worldGenerated: "globe.americas.fill"
        case .populationFounded: "person.3.fill"
        case .populationGrowth: "chart.line.uptrend.xyaxis"
        case .migration: "arrow.triangle.swap"
        case .culturalShift: "person.2.wave.2"
        case .discovery: "lightbulb.fill"
        case .tribeFormed: "flag.fill"
        case .guidedAction: "hand.point.up.left.fill"
        case .scriptedEvent: "sparkles"
        case .decisionRequested: "text.bubble.fill"
        case .decisionResolved: "checkmark.bubble.fill"
        case .editorChange: "paintbrush.fill"
        }
    }

    private func format(day: Int64) -> String {
        "Y\(day / 365) D\(day % 365 + 1)"
    }

    private func readableBiome(_ biome: BiomeKind) -> String {
        switch biome {
        case .iceShelf: "Ice Shelf"
        case .iceSheet: "Ice Sheet"
        case .ocean: "Ocean"
        case .river: "River"
        case .tundra: "Tundra"
        case .taiga: "Taiga"
        case .grassland: "Grassland"
        case .forest: "Forest"
        case .rainforest: "Rainforest"
        case .savanna: "Savanna"
        case .desert: "Desert"
        case .mountain: "Mountain"
        }
    }

    private func polityColor(_ id: String) -> Color {
        let value = id.utf8.reduce(UInt64(5_381)) { ($0 &* 33) ^ UInt64($1) }
        return Color(
            hue: Double(value % 360) / 360,
            saturation: 0.62,
            brightness: 0.84
        )
    }

    private static let settingsKey = "Worlds.AppSettings"

    private static func loadSettings() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else {
            return AppSettings()
        }
        return settings
    }
}

private extension Duration {
    var secondsValue: Double {
        let components = self.components
        return Double(components.seconds) + Double(components.attoseconds) / 1_000_000_000_000_000_000
    }
}
