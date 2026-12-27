import SwiftUI
import NetworkMapCore

@main
struct NetworkMapApp: App {
    @State private var model = ScanModel()

    init() {
        // Nothing here is worth restoring, and when macOS tries to restore a window that an older
        // build saved, no window opens at all. Always start fresh.
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
    }

    var body: some Scene {
        Window("Roll Call", id: "main") {
            root
                .frame(minWidth: 520, minHeight: 440)
                .task {
                    Appearance.applySaved()
                    #if DEBUG
                    DebugCapture.prepare(model)
                    #endif
                    model.start()
                }
        }
        // No grey strip along the top: the three window buttons sit on the app's own background.
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        // Nothing here is worth restoring, and a window saved by an older build can stop this one opening.
        .restorationBehavior(.disabled)

        Settings { SettingsView(model: model) }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        if DebugCapture.showsEveryMachine {
            EveryMachine()
        } else if DebugCapture.showsSettings {
            SettingsView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.panel)
        } else {
            RootView(model: model)
        }
        #else
        RootView(model: model)
        #endif
    }
}
