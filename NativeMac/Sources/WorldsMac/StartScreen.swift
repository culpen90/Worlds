import AppKit
import SwiftUI

struct StartScreen: View {
    let store: GameStore

    var body: some View {
        ZStack {
            WorldBackdrop()

            HStack(spacing: 72) {
                titleBlock
                    .frame(maxWidth: 520, alignment: .leading)

                startCard
                    .frame(width: 340)
            }
            .padding(64)
            .frame(maxWidth: 1_180)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Worlds start screen")
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: "globe.americas.fill")
                .font(.system(size: 74, weight: .light))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.mint, .blue.opacity(0.65))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text("WORLDS")
                    .font(.system(size: 66, weight: .thin, design: .rounded))
                    .tracking(10)

                Text("A living history sandbox")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Text("Shape a world, set its first people in motion, and watch cultures, clans, and polities emerge across millennia.")
                .font(.title3)
                .foregroundStyle(.secondary)
                .lineSpacing(4)
                .frame(maxWidth: 500, alignment: .leading)

            HStack(spacing: 20) {
                FeatureBadge(title: "Seeded worlds", symbol: "number")
                FeatureBadge(title: "Living cultures", symbol: "person.3.sequence")
                FeatureBadge(title: "Open-ended", symbol: "infinity")
            }
        }
    }

    private var startCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Begin")
                .font(.title2.weight(.semibold))
                .padding(.bottom, 6)

            StartActionButton(
                title: "New World",
                subtitle: "Generate a world from a seed",
                symbol: "plus.circle.fill",
                prominent: true
            ) {
                store.present(.newWorld)
            }
            .keyboardShortcut(.defaultAction)

            StartActionButton(
                title: "Load World",
                subtitle: "Continue a saved history",
                symbol: "folder.fill"
            ) {
                store.loadWorld()
            }

            Divider()
                .padding(.vertical, 4)

            StartActionButton(
                title: "Settings",
                subtitle: "Autosave, display, and controls",
                symbol: "gearshape.fill"
            ) {
                store.present(.settings)
            }

            StartActionButton(
                title: "Credits",
                subtitle: "The people behind Worlds",
                symbol: "person.2.fill"
            ) {
                store.present(.credits)
            }

            Button("Quit Worlds") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.top, 8)
            .accessibilityHint("Closes the application")
        }
        .padding(26)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.2), radius: 28, y: 16)
    }
}

private struct StartActionButton: View {
    let title: String
    let subtitle: String
    let symbol: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(prominent ? Color.white : Color.accentColor)
                    .frame(width: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(prominent ? .white.opacity(0.78) : .secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(
                        prominent
                            ? Color.white.opacity(0.8)
                            : Color(nsColor: .tertiaryLabelColor)
                    )
            }
            .contentShape(Rectangle())
            .padding(14)
            .foregroundStyle(prominent ? .white : .primary)
            .background(
                prominent ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
    }
}

private struct FeatureBadge: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.thinMaterial, in: Capsule())
    }
}

private struct WorldBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    colors: [
                        Color(nsColor: .windowBackgroundColor),
                        Color.blue.opacity(0.13),
                        Color.green.opacity(0.08)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.cyan.opacity(0.28), .blue.opacity(0.12), .clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: proxy.size.height * 0.45
                        )
                    )
                    .frame(width: proxy.size.height * 0.9, height: proxy.size.height * 0.9)
                    .offset(x: -proxy.size.width * 0.28, y: proxy.size.height * 0.25)
                    .blur(radius: 24)

                Canvas { context, size in
                    let step: CGFloat = 64
                    var path = Path()
                    stride(from: -size.height, through: size.width + size.height, by: step).forEach { value in
                        path.move(to: CGPoint(x: value, y: 0))
                        path.addLine(to: CGPoint(x: value - size.height, y: size.height))
                    }
                    context.stroke(path, with: .color(.white.opacity(0.025)), lineWidth: 1)
                }
                .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea()
    }
}
