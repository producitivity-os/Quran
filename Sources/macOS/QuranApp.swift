import AppKit
import ProductivityRoutineKit
import SwiftUI

@main
struct QuranApp: App {
    @NSApplicationDelegateAdaptor(RoutineDockMenuApplicationDelegate.self) private var appDelegate
    @State private var model: QuranReaderModel

    init() {
        let model = QuranReaderModel()
        _model = State(initialValue: model)
        RoutineDockMenuController.shared.configure(items: { model.dockMenuItems() }) { request in
            Task {
                await model.handleRoutineAction(request)
                NSApp.activate(ignoringOtherApps: true)
                NSApp.windows.first(where: { $0.canBecomeKey })?.makeKeyAndOrderFront(nil)
            }
        }
    }

    var body: some Scene {
        Window("Quran", id: "main") {
            QuranReaderView()
                .environment(model)
                .frame(minWidth: 620, minHeight: 700)
                .onOpenURL { url in Task { await model.handleRoutineInvocation(url) } }
        }
        .defaultSize(width: 720, height: 900)
        .commands { QuranCommands(model: model) }

        Settings {
            QuranSettingsView()
                .environment(model)
        }
    }
}
