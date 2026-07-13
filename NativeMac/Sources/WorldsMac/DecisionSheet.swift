import SwiftUI

struct DecisionSheet: View {
    @Environment(\.dismiss) private var dismiss

    let store: GameStore
    let decision: DecisionPresentation

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(decision.description)
                        .font(.body)
                        .lineSpacing(4)
                        .textSelection(.enabled)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Choose a response")
                            .font(.headline)

                        ForEach(decision.options) { option in
                            DecisionOptionButton(option: option) {
                                if store.resolveDecision(option.id) {
                                    dismiss()
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }

            if decision.allowsCancellation {
                Divider()

                HStack {
                    Text("Canceling leaves the world unchanged.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel Decision", role: .cancel) {
                        if store.cancelDecision() {
                            dismiss()
                        }
                    }
                    .keyboardShortcut(.cancelAction)
                }
                .padding(16)
            }
        }
        .frame(width: 640, height: 560)
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Decision: \(decision.title)")
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "text.bubble.fill")
                .font(.system(size: 32))
                .foregroundStyle(Color.accentColor.gradient)

            VStack(alignment: .leading, spacing: 2) {
                Text(decision.title)
                    .font(.title2.weight(.semibold))
                Text("The simulation is paused while you decide.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(20)
    }
}

private struct DecisionOptionButton: View {
    let option: DecisionOptionPresentation
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: option.isAvailable ? "circle" : "nosign")
                    .font(.title3)
                    .foregroundStyle(option.isAvailable ? Color.accentColor : Color.secondary)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 7) {
                    Text(option.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)

                    if let unavailableReason = option.unavailableReason {
                        Text(unavailableReason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    } else if option.effects.isEmpty {
                        Text("No immediate effects")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Effects")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(option.effects) { effect in
                                Label(effect.summary, systemImage: "arrow.turn.down.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }
                }

                Spacer()

                if option.isAvailable {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(14)
            .contentShape(Rectangle())
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!option.isAvailable)
        .accessibilityHint(option.unavailableReason ?? "Choose this response")
    }
}
