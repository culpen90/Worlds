import SwiftUI

struct SettingsView: View {
    let store: GameStore

    var body: some View {
        @Bindable var store = store

        TabView {
            GeneralSettingsView(settings: $store.settings)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            DisplaySettingsView(settings: $store.settings)
                .tabItem {
                    Label("Display", systemImage: "display")
                }

            ControlSettingsView(settings: $store.settings)
                .tabItem {
                    Label("Controls", systemImage: "keyboard")
                }
        }
        .padding(20)
        .onChange(of: store.settings) { _, settings in
            store.persistSettings(settings)
        }
    }
}

private struct GeneralSettingsView: View {
    @Binding var settings: AppSettings

    var body: some View {
        Form {
            Section("Autosave") {
                Picker("Autosave", selection: $settings.autosaveMode) {
                    ForEach(AppSettings.AutosaveMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                if settings.autosaveMode == .realTime || settings.autosaveMode == .either {
                    LabeledContent("Real time interval") {
                        HStack {
                            Slider(value: $settings.autosaveMinutes, in: 2...60, step: 1)
                                .frame(width: 190)
                            Text("\(settings.autosaveMinutes, format: .number) min")
                                .monospacedDigit()
                                .frame(width: 54, alignment: .trailing)
                        }
                    }
                }

                if settings.autosaveMode == .gameTime || settings.autosaveMode == .either {
                    LabeledContent("Game time interval") {
                        HStack {
                            Slider(value: $settings.autosaveYears, in: 100...2_000_000, step: 100)
                                .frame(width: 190)
                            Text("\(settings.autosaveYears, format: .number.notation(.compactName)) years")
                                .monospacedDigit()
                                .frame(width: 88, alignment: .trailing)
                        }
                    }
                }
            }

            Section {
                Text("Autosaves are versioned and kept separately from manual saves. The most recent autosave is offered after an interrupted session.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct DisplaySettingsView: View {
    @Binding var settings: AppSettings

    var body: some View {
        Form {
            Section("Map") {
                Toggle("Animate compatible overlays", isOn: $settings.showAnimatedOverlays)
                Toggle("Show pointer tooltips", isOn: $settings.showTooltips)
                Toggle("Reduce map motion", isOn: $settings.reduceMapMotion)
            }

            Section("Accessibility") {
                Text("Worlds follows the system appearance, contrast, text size, and Reduce Motion settings. Map data is also exposed through the inspector for VoiceOver.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ControlSettingsView: View {
    @Binding var settings: AppSettings

    var body: some View {
        Form {
            Section("Map navigation") {
                LabeledContent("Pan sensitivity") {
                    Slider(value: $settings.panSensitivity, in: 0.25...2, step: 0.05)
                        .frame(width: 220)
                        .accessibilityValue("\(settings.panSensitivity, format: .number.precision(.fractionLength(2))) times")
                }
                Toggle("Invert horizontal keyboard pan", isOn: $settings.invertHorizontalPan)
                Toggle("Invert vertical keyboard pan", isOn: $settings.invertVerticalPan)
            }

            Section("Shortcuts") {
                ShortcutRow(keys: "Space", action: "Pause or resume")
                ShortcutRow(keys: "1–8", action: "Simulation speed")
                ShortcutRow(keys: "⌘N / ⌘O / ⌘S", action: "New, load, and save")
                ShortcutRow(keys: "V / ⇧G", action: "Next view / toggle globe")
                ShortcutRow(keys: "Arrow keys or W A S D", action: "Pan map")
                ShortcutRow(keys: "Pinch or scroll", action: "Zoom map")
            }
        }
        .formStyle(.grouped)
    }
}

private struct ShortcutRow: View {
    let keys: String
    let action: String

    var body: some View {
        LabeledContent(action) {
            Text(keys)
                .font(.system(.body, design: .monospaced).weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
