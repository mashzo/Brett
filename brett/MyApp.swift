import SwiftUI

@main
struct BrettApp: App {
    @State private var model = CanvasModel()

    var body: some Scene {
        WindowGroup {
            CanvasView(model: model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .commands { CanvasCommands(model: model) }
    }
}
