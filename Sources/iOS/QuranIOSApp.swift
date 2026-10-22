import SwiftUI

@main
struct QuranIOSApp: App {
    @State private var model = QuranReaderModel()

    var body: some Scene {
        WindowGroup {
            QuranReaderView()
                .environment(model)
                .onOpenURL { url in Task { await model.handleRoutineInvocation(url) } }
        }
        .commands { QuranCommands(model: model) }
    }
}
