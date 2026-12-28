import SwiftUI

@main
struct KeyTrueApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(Theme.brass)
                .onAppear { model.start() }
                .onChange(of: phase) { newPhase in
                    if newPhase == .active { model.start() }
                    if newPhase == .background { model.stop() }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView {
            TuneView().tabItem { Label("Tune", systemImage: "tuningfork") }
            SetupView().tabItem { Label("Setup", systemImage: "slider.horizontal.3") }
            PianosView().tabItem { Label("Pianos", systemImage: "folder") }
        }
        .alert("Microphone problem", isPresented: $model.showAudioError) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("OK", role: .cancel) {}
        } message: { Text(model.audioError) }
    }
}

enum Theme {
    static let back = Color(red: 0.075, green: 0.082, blue: 0.094)
    static let panel = Color(red: 0.125, green: 0.137, blue: 0.157)
    static let line = Color(red: 0.24, green: 0.26, blue: 0.29)
    static let ivory = Color(red: 0.95, green: 0.93, blue: 0.88)
    static let muted = Color(red: 0.62, green: 0.64, blue: 0.67)
    static let brass = Color(red: 0.89, green: 0.70, blue: 0.36)
    static let good = Color(red: 0.42, green: 0.80, blue: 0.62)
    static let sharp = Color(red: 0.93, green: 0.47, blue: 0.38)
    static let flat = Color(red: 0.45, green: 0.68, blue: 0.95)

    static func deviation(_ cents: Double, tolerance: Double) -> Color {
        if abs(cents) <= tolerance { return good }
        return cents > 0 ? sharp : flat
    }
}

enum Keys {
    static let count = 88
    static let names = ["A", "A♯", "B", "C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯"]
    static func pitchClass(_ key: Int) -> Int { (key + 9) % 12 }      // 0 = C
    static func octave(_ key: Int) -> Int { (key + 9) / 12 }
    static func letter(_ key: Int) -> String { names[key % 12] }
    static func name(_ key: Int) -> String { letter(key) + String(octave(key)) }
    static func isBlack(_ key: Int) -> Bool { [1, 3, 6, 8, 10].contains(pitchClass(key)) }
}
