import SwiftUI

@main
struct DeinAppName: App {
    @State private var model = CanvasModel()

    var body: some Scene {
        WindowGroup {
            CanvasView(model: model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .commands { CanvasCommands(model: model) }
    }
}
