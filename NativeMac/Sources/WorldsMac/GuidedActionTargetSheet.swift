import SwiftUI

struct GuidedActionTargetSheet: View {
    @Environment(\.dismiss) private var dismiss

    let store: GameStore
    let request: GuidedActionSelectionPresentation

    @State private var selectedTargetID: String?

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            List(request.targets, selection: $selectedTargetID) { target in
                TargetRow(target: target)
                    .tag(target.id)
                    .accessibilityAddTraits(selectedTargetID == target.id ? .isSelected : [])
            }
            .listStyle(.inset)

            Divider()

            HStack {
                Text("Choose one \(request.targetKind.rawValue.lowercased()) to continue.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Cancel", role: .cancel) {
                    store.cancelGuidedActionSelection()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Choose") {
                    guard let selectedTargetID else { return }
                    store.chooseGuidedActionTarget(selectedTargetID)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedTargetID == nil)
            }
            .padding(16)
        }
        .frame(width: 560, height: 480)
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Choose a target for \(request.actionTitle)")
    }

    private var header: some View {
        HStack(spacing: 13) {
            Image(systemName: request.targetKind == .cell ? "map.fill" : "person.2.fill")
                .font(.system(size: 30))
                .foregroundStyle(Color.accentColor.gradient)

            VStack(alignment: .leading, spacing: 2) {
                Text(request.actionTitle)
                    .font(.title2.weight(.semibold))
                Text("Select a target \(request.targetKind.rawValue.lowercased())")
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(18)
    }
}

private struct TargetRow: View {
    let target: GuidedTargetItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: target.symbol)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(target.title)
                    .font(.headline)
                Text(target.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(target.detail)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
