import SwiftUI

struct RootView: View {
    let store: GameStore

    var body: some View {
        ZStack {
            switch store.screen {
            case .start:
                StartScreen(store: store)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .game:
                GameShellView(store: store)
                    .transition(.opacity)
            }

            if store.isGenerating {
                GenerationOverlay(store: store)
                    .transition(.opacity)
                    .zIndex(10)
            }

            ToastStack(store: store)
                .zIndex(20)
        }
        .animation(.easeInOut(duration: 0.25), value: store.screen)
        .animation(.easeInOut(duration: 0.2), value: store.isGenerating)
        .sheet(item: sheetBinding) { destination in
            switch destination {
            case .newWorld:
                NewWorldSheet(store: store)
            case .settings:
                SettingsView(store: store)
                    .frame(width: 560, height: 520)
            case .credits:
                CreditsView()
                    .frame(width: 500, height: 470)
            case .guidedActionTarget(let request):
                GuidedActionTargetSheet(
                    store: store,
                    request: request
                )
            case .decision(let decision):
                DecisionSheet(store: store, decision: decision)
            }
        }
        .alert(item: alertBinding) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .onDisappear {
            store.applicationWillClose()
        }
    }

    private var sheetBinding: Binding<SheetDestination?> {
        Binding(
            get: { store.presentedSheet },
            set: { store.presentedSheet = $0 }
        )
    }

    private var alertBinding: Binding<AppAlert?> {
        Binding(
            get: { store.alert },
            set: { store.alert = $0 }
        )
    }
}
