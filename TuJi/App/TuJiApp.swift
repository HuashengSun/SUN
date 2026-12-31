import SwiftUI

@main
struct TuJiApp: App {
    @StateObject private var mapBridge: MapBridge
    @StateObject private var engine: TrackingEngine

    init() {
        let bridge = MapBridge()
        _mapBridge = StateObject(wrappedValue: bridge)
        _engine = StateObject(wrappedValue: TrackingEngine(mapBridge: bridge))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
                .environmentObject(mapBridge)
                .preferredColorScheme(.light)
        }
    }
}
