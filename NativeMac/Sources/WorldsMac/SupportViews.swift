import SwiftUI

struct GenerationOverlay: View {
    let store: GameStore

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.42))
                .background(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                Image(systemName: "globe.americas.fill")
                    .font(.system(size: 54, weight: .light))
                    .symbolEffect(.pulse, options: .repeating)
                    .foregroundStyle(Color.accentColor.gradient)

                VStack(spacing: 8) {
                    Text("Creating Your World")
                        .font(.title2.weight(.semibold))
                    Text(store.generationStage)
                        .foregroundStyle(.secondary)
                }

                ProgressView(value: store.generationProgress)
                    .progressViewStyle(.linear)
                    .frame(width: 320)
                    .accessibilityLabel("World generation progress")
                    .accessibilityValue(
                        Text(store.generationProgress, format: .percent.precision(.fractionLength(0)))
                    )

                Text(store.generationProgress, format: .percent.precision(.fractionLength(0)))
                    .font(.system(.caption, design: .monospaced).weight(.medium))
                    .foregroundStyle(.secondary)

                Button("Cancel", role: .cancel) {
                    store.cancelGeneration()
                }
            }
            .padding(34)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 30, y: 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

struct ToastStack: View {
    let store: GameStore

    var body: some View {
        VStack {
            Spacer()

            HStack {
                Spacer()

                VStack(alignment: .trailing, spacing: 10) {
                    ForEach(store.toasts) { toast in
                        ToastView(toast: toast) {
                            store.dismissToast(toast.id)
                        }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
        }
        .padding(18)
        .allowsHitTesting(!store.toasts.isEmpty)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: store.toasts)
    }
}

private struct ToastView: View {
    let toast: ToastItem
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: toast.symbol)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(toast.title)
                    .font(.headline)
                Text(toast.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Dismiss \(toast.title)")
        }
        .padding(14)
        .frame(width: 340, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.12))
        }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}

struct CreditsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "globe.americas.fill")
                .font(.system(size: 58, weight: .light))
                .foregroundStyle(Color.accentColor.gradient)

            VStack(spacing: 5) {
                Text("Worlds")
                    .font(.largeTitle.weight(.light))
                Text("Native macOS Edition")
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(spacing: 12) {
                Text("Created by Juan Bernardo Tamez Peña (DrTardigrade)")
                    .font(.headline)
                Text("Originally released as an open-source history simulation. This edition preserves the open-ended sandbox in a native Mac application.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)

                Text("Licensed under the MIT License")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: 390)

            Spacer()

            Button("Close") {
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(32)
    }
}
