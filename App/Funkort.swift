import SwiftUI

@main struct Funkort:App {
    @State private var model = Model()
    var body:some Scene {
        WindowGroup { Root().environment(model).environment(\.locale,Locale(identifier:"de_DE")) }
    }
}
struct Root:View {
    @Environment(Model.self) private var model
    @Environment(\.scenePhase) private var phase
    @AppStorage("interval") private var interval = 60
    @State private var tab = 0
    @State private var selected:String?
    private struct Loop:Equatable { let on:Bool; let seconds:Int }

    var body:some View {
        TabView(selection:$tab) {
            Tab("Karte",systemImage:"map.fill",value:0) { MapScreen(selected:$selected,tab:$tab) }
            Tab("Geräte",systemImage:"antenna.radiowaves.left.and.right",value:1) {
                DeviceList { selected = $0; tab = 0 }
            }
            Tab("Verbindung",systemImage:"link",value:2) { AccountScreen() }
        }
        .privacyCover()
        .task(id:Loop(on:phase == .active && model.connected && !model.demo,seconds:interval)) {
            guard phase == .active, model.connected, !model.demo else { return }
            await model.refresh()
            while interval > 0, !Task.isCancelled {
                try? await Task.sleep(for:.seconds(interval))
                if !Task.isCancelled { await model.refresh() }
            }
        }
        #if SCREENSHOTS
        .sheet(isPresented:.constant(ProcessInfo.processInfo.arguments.contains("-detail"))) { NavigationStack { DeviceDetail(id:"demo1") } }
        .sheet(isPresented:.constant(ProcessInfo.processInfo.arguments.contains("-edit"))) { DeviceEditor(device:Model.sampleDevices()[1],isNew:false) }
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if !args.contains("-empty") { model.startDemo() }
            if args.contains("-devices") { tab = 1 }
            if args.contains("-account") { tab = 2 }
            if args.contains("-select") { selected = "demo1" }
        }
        #endif
    }
}
