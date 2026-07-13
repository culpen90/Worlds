import XCTest
@testable import WorldsCore

final class WorldsCoreTests: XCTestCase {
    func testGenerationIsDeterministicAndSeedSensitive() throws {
        let configuration = WorldConfiguration(
            width: 64,
            height: 32,
            seed: 42,
            initialPopulation: 900
        )
        let first = try WorldGenerator.generate(configuration: configuration)
        let second = try WorldGenerator.generate(configuration: configuration)
        let different = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 64, height: 32, seed: 43, initialPopulation: 900)
        )

        XCTAssertEqual(first, second)
        XCTAssertNotEqual(first.cells.map(\.altitude), different.cells.map(\.altitude))
        XCTAssertTrue(first.cells.contains(where: \.isLand))
        XCTAssertTrue(first.cells.contains { !$0.isLand })
        XCTAssertEqual(first.populationGroups.count, 1)
    }

    func testGeneratorSupportsFullFourHundredByTwoHundredWorld() throws {
        let world = try WorldGenerator.generate(
            configuration: WorldConfiguration(
                width: 400,
                height: 200,
                seed: 7_654_321,
                initialPopulation: 0
            )
        )

        XCTAssertEqual(world.cells.count, 80_000)
        XCTAssertEqual(world.cells.last?.point, GridPoint(x: 399, y: 199))
        XCTAssertTrue(world.cells.allSatisfy { $0.altitude.isFinite && $0.rainfall.isFinite })
        XCTAssertGreaterThan(world.cells.filter(\.isLand).count, 5_000)
    }

    func testSimulationAdvancesPopulationCultureMigrationAndPolitiesDeterministically() throws {
        let configuration = WorldConfiguration(width: 72, height: 36, seed: 91, initialPopulation: 1_800)
        var first = try WorldGenerator.generate(configuration: configuration)
        var second = first
        let initialPopulation = first.totalPopulation

        let firstReport = SimulationEngine.advance(&first, by: 365)
        let secondReport = SimulationEngine.advance(&second, by: 365)

        XCTAssertEqual(first, second)
        XCTAssertEqual(firstReport, secondReport)
        XCTAssertEqual(first.currentDay, 365)
        XCTAssertNotEqual(first.totalPopulation, initialPopulation)
        XCTAssertFalse(first.cultures[0].discoveries.isEmpty)
        XCTAssertTrue(first.events.contains { $0.kind == .discovery })
        XCTAssertTrue(first.events.contains { $0.kind == .migration })
        XCTAssertTrue(first.events.contains { $0.kind == .tribeFormed })
        XCTAssertFalse(first.polities.isEmpty)
    }

    func testVersionedSaveRoundTripPreservesCompleteState() throws {
        var original = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 48, height: 24, seed: 8008, initialPopulation: 700)
        )
        SimulationEngine.advance(&original, by: 190)

        let data = try WorldSaveCodec.encode(original, prettyPrinted: true)
        let restored = try WorldSaveCodec.decode(data)

        XCTAssertEqual(restored, original)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("com.worlds.native.save"))
    }

    func testBrushRecordsCanBeRevertedAndReapplied() throws {
        var world = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 48, height: 24, seed: 121, initialPopulation: 500)
        )
        let originalCells = world.cells
        let center = world.cells[world.populationGroups[0].cellID].point
        let stroke = BrushStroke(tool: .altitude, center: center, radius: 3.5, strength: 850)

        let record = WorldEditor.apply(stroke, to: &world)
        let editedCells = world.cells
        XCTAssertFalse(record.changes.isEmpty)
        XCTAssertNotEqual(editedCells, originalCells)

        record.revert(on: &world)
        XCTAssertEqual(world.cells, originalCells)
        record.apply(to: &world)
        XCTAssertEqual(world.cells, editedCells)
    }

    func testBundledBaseModDecodesTrackedData() throws {
        let catalog = try BaseModCatalog.loadBundled()

        XCTAssertEqual(catalog.manifest.loaderVersion, "0.3.4")
        XCTAssertTrue(catalog.biomes.contains { $0.id == "grassland" })
        XCTAssertTrue(catalog.discoveries.contains { $0.id == "tribalism" })
        XCTAssertTrue(catalog.preferences.contains { $0.id == "cohesion" })
        XCTAssertNotNil(catalog.documents["Events/discoveryEvents.json"])
        XCTAssertGreaterThan(catalog.documents.count, 10)
        XCTAssertEqual(catalog.actionCategories.count, 2)
        XCTAssertEqual(catalog.actions.count, 5)
        XCTAssertEqual(catalog.decisions.count, 19)
        XCTAssertEqual(catalog.eventDefinitions.count, 24)
        XCTAssertEqual(catalog.elements.count, 36)
        XCTAssertEqual(catalog.regionAttributes.count, 20)
        XCTAssertEqual(catalog.localizations["en"]?["boat_making"], "boat making")
    }

    func testHeightmapResamplingControlsTerrainWithoutImageFrameworks() throws {
        let heightmap = try Heightmap(
            width: 2,
            height: 2,
            samples: [0, 1, 0.5, 0.25]
        )
        let world = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 16, height: 8, seed: 55, initialPopulation: 0),
            heightmap: heightmap
        )

        XCTAssertEqual(try XCTUnwrap(world.cell(at: GridPoint(x: 0, y: 0))).altitude, -15_000, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(world.cell(at: GridPoint(x: 15, y: 0))).altitude, 15_000, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(world.cell(at: GridPoint(x: 0, y: 7))).altitude, 0, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(world.cell(at: GridPoint(x: 15, y: 7))).altitude, -7_500, accuracy: 0.0001)
        XCTAssertEqual(Set(world.cells.map(\.altitude)).count > 4, true)
    }

    func testAllEightSimulationSpeedLevelsMatchLegacyTargets() {
        XCTAssertEqual(SimulationSpeed.activeLevels.count, 8)
        XCTAssertEqual(SimulationSpeed.oneDay.maximumDaysPerSecond, 1)
        XCTAssertEqual(SimulationSpeed.oneWeek.maximumDaysPerSecond, 7)
        XCTAssertEqual(SimulationSpeed.oneMonth.maximumDaysPerSecond, 30)
        XCTAssertEqual(SimulationSpeed.oneYear.maximumDaysPerSecond, 365)
        XCTAssertEqual(SimulationSpeed.tenYears.maximumDaysPerSecond, 3_650)
        XCTAssertEqual(SimulationSpeed.hundredYears.maximumDaysPerSecond, 36_500)
        XCTAssertEqual(SimulationSpeed.thousandYears.maximumDaysPerSecond, 365_000)
        XCTAssertEqual(SimulationSpeed.unlimited.maximumDaysPerSecond, Int64(Int32.max) / 10)
    }

    func testGuidedFactionActionsExposeReasonsAndDeterministicOutcomes() throws {
        let base = try makeDiplomaticWorld()

        for action in GuidedFactionAction.allCases {
            let actor = action == .performInfluenceDemand || action == .formNewTribe ? "faction-b" : "faction-a"
            let availability = GuidedFactionActionEngine.availability(of: action, for: actor, in: base)
            XCTAssertTrue(availability.isAvailable, "\(action): \(availability.reasons)")
        }

        var expanded = base
        let expansion = GuidedFactionActionEngine.availability(of: .expandTowardRegion, for: "faction-a", in: expanded)
        let expansionCell = try XCTUnwrap(expansion.validCellIDs.first)
        let expansionOutcome = try GuidedFactionActionEngine.perform(
            .expandTowardRegion,
            for: "faction-a",
            selection: GuidedActionSelection(cellID: expansionCell),
            in: &expanded
        )
        XCTAssertTrue(expansionOutcome.accepted)
        XCTAssertTrue(expanded.polities.first { $0.id == "polity-a" }!.territoryCellIDs.contains(expansionCell))

        var demandA = base
        var demandB = base
        let demandOutcomeA = try GuidedFactionActionEngine.perform(
            .performInfluenceDemand,
            for: "faction-b",
            in: &demandA
        )
        let demandOutcomeB = try GuidedFactionActionEngine.perform(
            .performInfluenceDemand,
            for: "faction-b",
            in: &demandB
        )
        XCTAssertEqual(demandOutcomeA, demandOutcomeB)
        XCTAssertEqual(demandA, demandB)

        var separated = base
        _ = try GuidedFactionActionEngine.perform(.formNewTribe, for: "faction-b", in: &separated)
        XCTAssertNotEqual(separated.factions.first { $0.id == "faction-b" }?.polityID, "polity-a")

        var diplomacyA = base
        var diplomacyB = base
        let improveA = try GuidedFactionActionEngine.perform(
            .improveNeighborRelationship,
            for: "faction-a",
            selection: GuidedActionSelection(factionID: "faction-c"),
            in: &diplomacyA
        )
        let improveB = try GuidedFactionActionEngine.perform(
            .improveNeighborRelationship,
            for: "faction-a",
            selection: GuidedActionSelection(factionID: "faction-c"),
            in: &diplomacyB
        )
        XCTAssertEqual(improveA, improveB)
        XCTAssertEqual(diplomacyA, diplomacyB)

        var invited = base
        let invite = try GuidedFactionActionEngine.perform(
            .inviteClanToJoin,
            for: "faction-a",
            selection: GuidedActionSelection(factionID: "faction-c"),
            in: &invited
        )
        XCTAssertTrue(invite.succeeded)
        XCTAssertEqual(invited.events.last?.kind, .guidedAction)
    }

    func testUnavailableGuidedActionReturnsConcreteReasons() throws {
        let world = try makeDiplomaticWorld()
        let result = GuidedFactionActionEngine.availability(
            of: .expandTowardRegion,
            for: "faction-b",
            in: world
        )
        XCTAssertFalse(result.isAvailable)
        XCTAssertTrue(result.reasons.contains { $0.contains("dominant clan") })
    }

    func testLegacyPlntImporterExtractsSupportedStateAndWarnings() throws {
        let xml = """
        <World Width="20" Height="10" Seed="-42" CurrentDate="12345" AltitudeScale="0.75" SeaLevelOffset="100" RiverStrength="0.5" RainfallOffset="20" TemperatureOffset="2">
          <TerrainCellAlterationList>
            <CellAlt Lon="3" Lat="2" BA="0.75" BT="0.5" BR="0.4" BTO="0.1" BRO="4" Ar="0.8" Acc="0.7" M="true" />
          </TerrainCellAlterationList>
          <CellGroups><CellGroup Id="group-legacy" EP="640" Lo="3" La="2" /></CellGroups>
          <FactionInfos>
            <FactionInfo Id="faction-legacy" T="Clan"><Clan Inf="0.8" IsDom="true" PId="polity-legacy" CGId="group-legacy" /></FactionInfo>
          </FactionInfos>
          <PolityInfos>
            <PolityInfo Id="polity-legacy" T="Tribe"><Tribe DFId="faction-legacy" CGId="group-legacy" /></PolityInfo>
          </PolityInfos>
        </World>
        """

        let result = try LegacyPlntImporter.import(data: Data(xml.utf8))
        XCTAssertEqual(result.legacySettings.currentDate, 12_345)
        XCTAssertEqual(result.state.currentDay, 12_345)
        XCTAssertEqual(result.statistics.terrainAlterations, 1)
        XCTAssertEqual(result.state.populationGroups.first?.population, 640)
        XCTAssertEqual(result.state.factions.first?.polityID, "polity-legacy")
        XCTAssertEqual(result.state.polities.first?.dominantFactionID, "faction-legacy")
        XCTAssertEqual(
            try XCTUnwrap(result.state.cell(at: GridPoint(x: 3, y: 2))).altitude,
            5_525,
            accuracy: 0.001
        )
        XCTAssertTrue(result.warnings.contains { $0.code == .unsupportedScheduledEvents })
        XCTAssertTrue(result.warnings.contains { $0.code == .approximateTerrainConversion })
    }

    func testScriptedRuntimeCoversEveryBundledDecisionAndEventIdentifier() throws {
        let catalog = try BaseModCatalog.loadBundled()
        XCTAssertEqual(ScriptedContentRuntime.supportedDecisionIDs, Set(catalog.decisions.map(\.id)))
        XCTAssertEqual(ScriptedContentRuntime.supportedEventIDs, Set(catalog.eventDefinitions.map(\.id)))
        XCTAssertEqual(ScriptedContentRuntime.supportedDecisionIDs.count, 19)
        XCTAssertEqual(ScriptedContentRuntime.supportedEventIDs.count, 24)
    }

    func testScheduledDiscoveryAndDecisionPauseIntegrateWithSimulation() throws {
        var world = try makeDiplomaticWorld()
        world.scheduledContentEvents.removeAll()
        _ = try ScriptedContentRuntime.schedule(
            eventID: "gain_tribalism_discovery",
            target: ContentTarget(kind: .group, id: "group-a"),
            dueDay: world.currentDay,
            parameters: ["force": "true"],
            in: &world
        )
        let discoveryReport = ScriptedContentRuntime.processDueEvents(in: &world)
        XCTAssertEqual(discoveryReport.processedEventIDs.count, 1)
        XCTAssertTrue(world.cultures.first { $0.id == "culture-a" }!.discoveries.contains("tribalism"))

        _ = try ScriptedContentRuntime.schedule(
            eventID: "clan_collapse",
            target: ContentTarget(kind: .faction, id: "faction-b"),
            dueDay: world.currentDay + 1,
            parameters: ["force": "true"],
            in: &world
        )
        let report = SimulationEngine.advance(&world, by: 10)
        XCTAssertEqual(report.daysAdvanced, 1)
        XCTAssertTrue(report.pausedForDecision)
        let request = try XCTUnwrap(world.pendingDecisions.first { $0.definitionID == "clan_collapse" })
        XCTAssertFalse(request.allowsCancellation)
        _ = try ScriptedContentRuntime.resolve(decisionID: request.id, optionID: "acknowledge", in: &world)
        XCTAssertFalse(world.factions.contains { $0.id == "faction-b" })
    }

    func testInfluenceAndRelationshipDecisionChains() throws {
        var influenceWorld = try makeDiplomaticWorld()
        let oldInfluence = influenceWorld.factions.first { $0.id == "faction-b" }!.influence
        let start = try ScriptedContentRuntime.requestDecision(
            definitionID: "clan_decide_performing_influence_demand",
            target: ContentTarget(kind: .faction, id: "faction-b"),
            in: &influenceWorld
        )
        _ = try ScriptedContentRuntime.resolve(
            decisionID: start.id,
            optionID: "make_demand",
            in: &influenceWorld
        )
        let demanded = try XCTUnwrap(
            influenceWorld.pendingDecisions.first { $0.definitionID == "influence_demanded_from_clan" }
        )
        _ = try ScriptedContentRuntime.resolve(
            decisionID: demanded.id,
            optionID: "accept_demand",
            in: &influenceWorld
        )
        XCTAssertGreaterThan(
            influenceWorld.factions.first { $0.id == "faction-b" }!.influence,
            oldInfluence
        )
        XCTAssertTrue(influenceWorld.pendingDecisions.contains { $0.definitionID == "faction_accede_demand" })

        var relationshipWorld = try makeDiplomaticWorld()
        let oldRelationship = relationshipWorld.factions.first { $0.id == "faction-a" }!.relationships["faction-c"]!
        let outreach = try ScriptedContentRuntime.requestDecision(
            definitionID: "improve_relationship_with_neighbors_clan",
            target: ContentTarget(kind: .faction, id: "faction-a"),
            parameters: ["contactFactionID": "faction-c"],
            in: &relationshipWorld
        )
        _ = try ScriptedContentRuntime.resolve(
            decisionID: outreach.id,
            optionID: "make_attempt",
            in: &relationshipWorld
        )
        let response = try XCTUnwrap(
            relationshipWorld.pendingDecisions.first {
                $0.definitionID == "faction_decide_on_relationship_fostering_attempt"
            }
        )
        _ = try ScriptedContentRuntime.resolve(
            decisionID: response.id,
            optionID: "foster_relationship",
            in: &relationshipWorld
        )
        XCTAssertGreaterThan(
            relationshipWorld.factions.first { $0.id == "faction-a" }!.relationships["faction-c"]!,
            oldRelationship
        )
    }

    func testMigrationSplitJoinCollapseAndExpansionDecisionHandlers() throws {
        var migration = try makeDiplomaticWorld()
        let oldCell = migration.populationGroups.first { $0.id == "group-b" }!.cellID
        let migrate = try ScriptedContentRuntime.requestDecision(
            definitionID: "clan_migration",
            target: ContentTarget(kind: .faction, id: "faction-b"),
            in: &migration
        )
        _ = try ScriptedContentRuntime.resolve(
            decisionID: migrate.id,
            optionID: "randomly_move_core",
            in: &migration
        )
        XCTAssertNotEqual(migration.populationGroups.first { $0.id == "group-b" }!.cellID, oldCell)

        var split = try makeDiplomaticWorld()
        let factionCount = split.factions.count
        let splitRequest = try ScriptedContentRuntime.requestDecision(
            definitionID: "clan_decide_split",
            target: ContentTarget(kind: .faction, id: "faction-b"),
            parameters: ["groupID": "group-b"],
            in: &split
        )
        _ = try ScriptedContentRuntime.resolve(
            decisionID: splitRequest.id,
            optionID: "option_allow_split",
            in: &split
        )
        XCTAssertEqual(split.factions.count, factionCount + 1)
        XCTAssertNotEqual(split.populationGroups.first { $0.id == "group-b" }!.factionID, "faction-b")

        var joined = try makeDiplomaticWorld()
        let invitation = try ScriptedContentRuntime.requestDecision(
            definitionID: "tribe_invites_clan_join",
            target: ContentTarget(kind: .faction, id: "faction-a"),
            parameters: ["contactFactionID": "faction-c"],
            in: &joined
        )
        _ = try ScriptedContentRuntime.resolve(decisionID: invitation.id, optionID: "invite", in: &joined)
        let joinResponse = try XCTUnwrap(
            joined.pendingDecisions.first { $0.definitionID == "faction_decide_on_join_tribe_offer" }
        )
        _ = try ScriptedContentRuntime.resolve(
            decisionID: joinResponse.id,
            optionID: "accept_offer_not_dominant",
            in: &joined
        )
        XCTAssertEqual(joined.factions.first { $0.id == "faction-c" }!.polityID, "polity-a")

        var expanded = try makeDiplomaticWorld()
        let availability = GuidedFactionActionEngine.availability(
            of: .expandTowardRegion,
            for: "faction-a",
            in: expanded
        )
        let cellID = try XCTUnwrap(availability.validCellIDs.first)
        let expansion = try ScriptedContentRuntime.requestDecision(
            definitionID: "tribe_decide_expand_toward_region",
            target: ContentTarget(kind: .faction, id: "faction-a"),
            parameters: ["cellID": String(cellID)],
            in: &expanded
        )
        _ = try ScriptedContentRuntime.resolve(
            decisionID: expansion.id,
            optionID: "option_allow_expansion",
            in: &expanded
        )
        XCTAssertTrue(expanded.polities.first { $0.id == "polity-a" }!.territoryCellIDs.contains(cellID))
    }

    func testLanguageAndRegionModelsFormAndSpreadDeterministically() throws {
        var first = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 64, height: 32, seed: 4_404, initialPopulation: 900)
        )
        let second = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 64, height: 32, seed: 4_404, initialPopulation: 900)
        )
        XCTAssertEqual(first.languages, second.languages)
        XCTAssertEqual(first.regions, second.regions)
        XCTAssertFalse(first.languages.isEmpty)
        XCTAssertFalse(first.regions.isEmpty)
        XCTAssertTrue(first.regions.contains { $0.population > 0 })

        let group = first.populationGroups[0]
        let destination = try XCTUnwrap(first.neighboringCellIDs(of: group.cellID).first { first.cells[$0].isLand })
        first.populationGroups.append(
            PopulationGroup(
                id: "spread-group",
                cellID: destination,
                population: 120,
                cultureID: group.cultureID
            )
        )
        LanguageRegionEngine.update(in: &first)
        let language = try XCTUnwrap(first.languages.first { $0.id == "language-\(group.cultureID)" })
        XCTAssertTrue(language.speakerGroupIDs.contains("spread-group"))
        XCTAssertTrue(language.cellIDs.contains(destination))
    }

    func testOlderNativeSaveWithoutNewCollectionsMigratesWithDefaults() throws {
        let state = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 32, height: 16, seed: 77, initialPopulation: 0)
        )
        let encoded = try WorldSaveCodec.encode(state)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var stateJSON = try XCTUnwrap(root["state"] as? [String: Any])
        stateJSON.removeValue(forKey: "scheduledContentEvents")
        stateJSON.removeValue(forKey: "pendingDecisions")
        stateJSON.removeValue(forKey: "languages")
        stateJSON.removeValue(forKey: "regions")
        root["state"] = stateJSON
        let legacyNativeData = try JSONSerialization.data(withJSONObject: root)

        let restored = try WorldSaveCodec.decode(legacyNativeData)
        XCTAssertTrue(restored.scheduledContentEvents.isEmpty)
        XCTAssertTrue(restored.pendingDecisions.isEmpty)
        XCTAssertTrue(restored.languages.isEmpty)
        XCTAssertTrue(restored.regions.isEmpty)
    }

    func testTerrainRecomputationIsDeterministicAfterClimateEditing() throws {
        var first = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 48, height: 24, seed: 1_919, initialPopulation: 500)
        )
        var second = first
        let center = first.cells[first.populationGroups[0].cellID].point
        let stroke = BrushStroke(tool: .rainfall, center: center, radius: 5, strength: 1_200)

        let firstRecord = WorldEditor.apply(stroke, to: &first)
        let secondRecord = WorldEditor.apply(stroke, to: &second)

        XCTAssertEqual(first, second)
        XCTAssertEqual(firstRecord, secondRecord)
        XCTAssertTrue(firstRecord.changes.contains { $0.before.waterFlow != $0.after.waterFlow })
        XCTAssertFalse(first.regions.isEmpty)
        XCTAssertTrue(first.regions.contains { $0.population > 0 })
    }

    func testGlobalSeaLevelChangeIsTrulyGlobalAndReversible() throws {
        var world = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 64, height: 32, seed: 2_020, initialPopulation: 500)
        )
        let originalCells = world.cells
        let originalRegions = world.regions
        let originalLand = world.cells.filter(\.isLand).count

        let record = WorldEditor.setSeaLevel(2_000, in: &world)
        let raisedCells = world.cells
        let raisedRegions = world.regions
        XCTAssertEqual(world.configuration.seaLevel, 2_000)
        XCTAssertLessThan(world.cells.filter(\.isLand).count, originalLand)
        XCTAssertFalse(record.changes.isEmpty)

        record.revert(on: &world)
        XCTAssertEqual(world.configuration.seaLevel, 0)
        XCTAssertEqual(world.cells, originalCells)
        XCTAssertEqual(world.regions, originalRegions)

        record.apply(to: &world)
        XCTAssertEqual(world.configuration.seaLevel, 2_000)
        XCTAssertEqual(world.cells, raisedCells)
        XCTAssertEqual(world.regions, raisedRegions)
    }

    private func makeDiplomaticWorld() throws -> WorldState {
        var world = try WorldGenerator.generate(
            configuration: WorldConfiguration(width: 40, height: 20, seed: 908, initialPopulation: 0)
        )
        guard let first = world.cells.first(where: { cell in
            cell.isLand && world.neighboringCellIDs(of: cell.id).contains(where: { world.cells[$0].isLand })
        }) else {
            throw WorldGenerationError.noHabitableLand
        }
        let neighbor = world.neighboringCellIDs(of: first.id).first { world.cells[$0].isLand }!
        world.cultures = [
            Culture(
                id: "culture-a",
                name: "Aruan",
                traits: CultureTraits(
                    authority: 0.5,
                    cohesion: 0.3,
                    isolation: 0.2,
                    aggression: 0.4,
                    curiosity: 0.6,
                    mobility: 0.5
                )
            ),
            Culture(
                id: "culture-c",
                name: "Coran",
                traits: CultureTraits(
                    authority: 0.5,
                    cohesion: 0.35,
                    isolation: 0.2,
                    aggression: 0.25,
                    curiosity: 0.6,
                    mobility: 0.5
                )
            )
        ]
        world.factions = [
            Faction(
                id: "faction-a",
                name: "Aru Hearth",
                cultureID: "culture-a",
                polityID: "polity-a",
                influence: 0.7,
                relationships: ["faction-b": 0.2, "faction-c": 0.6]
            ),
            Faction(
                id: "faction-b",
                name: "Bela Hearth",
                cultureID: "culture-a",
                polityID: "polity-a",
                influence: 0.3,
                relationships: ["faction-a": 0.2]
            ),
            Faction(
                id: "faction-c",
                name: "Cora Hearth",
                cultureID: "culture-c",
                polityID: "polity-c",
                influence: 1,
                relationships: ["faction-a": 0.6]
            )
        ]
        world.populationGroups = [
            PopulationGroup(id: "group-a", cellID: first.id, population: 800, cultureID: "culture-a", factionID: "faction-a"),
            PopulationGroup(id: "group-b", cellID: first.id, population: 400, cultureID: "culture-a", factionID: "faction-b"),
            PopulationGroup(id: "group-c", cellID: neighbor, population: 700, cultureID: "culture-c", factionID: "faction-c")
        ]
        world.polities = [
            Polity(
                id: "polity-a",
                name: "Aru Tribe",
                dominantFactionID: "faction-a",
                factionIDs: ["faction-a", "faction-b"],
                territoryCellIDs: [first.id],
                foundedDay: 0
            ),
            Polity(
                id: "polity-c",
                name: "Cora Tribe",
                dominantFactionID: "faction-c",
                factionIDs: ["faction-c"],
                territoryCellIDs: [neighbor],
                foundedDay: 0
            )
        ]
        return world
    }
}
