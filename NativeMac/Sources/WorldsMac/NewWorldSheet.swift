import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NewWorldSheet: View {
    @Environment(\.dismiss) private var dismiss

    let store: GameStore

    @State private var seedText = String(Int.random(in: 0...Int(Int32.max)))
    @State private var mode: GameMode = .simulator
    @State private var heightmapURL: URL?
    @State private var initialPopulation = 1_000
    @State private var placePopulationManually = false
    @State private var speed: GameSpeed = .year

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            Form {
                Section("World") {
                    LabeledContent("Seed") {
                        HStack {
                            TextField("Seed", text: $seedText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 180)
                                .accessibilityLabel("World generation seed")

                            Button {
                                seedText = String(Int.random(in: 0...Int(Int32.max)))
                            } label: {
                                Image(systemName: "dice")
                            }
                            .help("Choose a random seed")
                            .accessibilityLabel("Choose a random seed")
                        }
                    }

                    LabeledContent("Heightmap") {
                        HStack {
                            Text(heightmapURL?.lastPathComponent ?? "Procedural terrain")
                                .foregroundStyle(heightmapURL == nil ? .secondary : .primary)
                                .lineLimit(1)

                            Spacer()

                            if heightmapURL != nil {
                                Button("Clear") {
                                    heightmapURL = nil
                                }
                                .buttonStyle(.borderless)
                            }

                            Button("Choose…") {
                                chooseHeightmap()
                            }
                        }
                        .frame(maxWidth: 300)
                    }
                }

                Section("First steps") {
                    Picker("Open in", selection: $mode) {
                        ForEach(GameMode.allCases) { mode in
                            Label(mode.rawValue, systemImage: mode.symbol)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if mode == .simulator {
                        LabeledContent("Initial population") {
                            TextField("Population", value: $initialPopulation, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 130)
                                .accessibilityLabel("Initial population")
                        }

                        Toggle("Choose a starting location on the map", isOn: $placePopulationManually)

                        Picker("Starting speed", selection: $speed) {
                            ForEach(GameSpeed.allCases) { speed in
                                Text(speed.title).tag(speed)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            Divider()

            HStack {
                Text(validationMessage ?? "The same seed and options always produce the same world.")
                    .font(.caption)
                    .foregroundStyle(
                        validationMessage == nil
                            ? Color(nsColor: .secondaryLabelColor)
                            : Color.red
                    )

                Spacer()

                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Generate") {
                    guard let seed = Int(seedText), validationMessage == nil else { return }

                    let configuration = NewWorldConfiguration(
                        seed: seed,
                        heightmapURL: heightmapURL,
                        mode: mode,
                        initialPopulation: initialPopulation,
                        placePopulationManually: placePopulationManually,
                        startingSpeed: speed
                    )

                    dismiss()
                    store.generateWorld(configuration)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(validationMessage != nil)
            }
            .padding(20)
        }
        .frame(width: 620, height: mode == .simulator ? 560 : 450)
        .animation(.easeInOut(duration: 0.18), value: mode)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "globe.americas.fill")
                .font(.system(size: 34))
                .foregroundStyle(Color.accentColor.gradient)

            VStack(alignment: .leading, spacing: 2) {
                Text("Generate New World")
                    .font(.title2.weight(.semibold))
                Text("Create a deterministic history sandbox.")
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(20)
    }

    private var validationMessage: String? {
        guard let seed = Int(seedText), seed >= 0, seed <= Int(Int32.max) else {
            return "Enter a seed between 0 and \(Int32.max)."
        }

        if mode == .simulator && initialPopulation <= 0 {
            return "Initial population must be greater than zero."
        }

        return nil
    }

    private func chooseHeightmap() {
        let panel = NSOpenPanel()
        panel.title = "Choose Heightmap"
        panel.prompt = "Choose"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .bmp, .image]

        if panel.runModal() == .OK {
            heightmapURL = panel.url
        }
    }
}
