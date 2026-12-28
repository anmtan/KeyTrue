import SwiftUI

struct SetupView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmClear = false
    @State private var confirmVisit = false

    var body: some View {
        NavigationStack {
            Form {
                pitchSection
                temperamentSection
                stretchSection
                raiseSection
                toneSection
                Section {
                    NavigationLink("Calibrate this device") { CalibrationView() }
                } footer: {
                    Text(String(format: "Current correction: %+.2f¢", model.calibration))
                }
                Section {
                    Button("Start a new tuning visit") { confirmVisit = true }
                    Button("Clear all measurements", role: .destructive) { confirmClear = true }
                } footer: {
                    Text("A new visit keeps the string measurements and forgets the old pitches.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.back.ignoresSafeArea())
            .navigationTitle("Setup")
            .confirmationDialog("Forget the pitches from last time?", isPresented: $confirmVisit, titleVisibility: .visible) {
                Button("Start new visit") { model.clearPitches() }
            }
            .confirmationDialog("Clear every measurement of this piano?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear measurements", role: .destructive) { model.clearMeasurements() }
            }
        }
    }

    private var pitchSection: some View {
        Section("Pitch") {
            Stepper(value: $model.piano.a4, in: 400...460, step: 0.5) {
                LabeledContent("A4", value: String(format: "%.1f Hz", model.piano.a4))
            }
            HStack {
                ForEach([415.0, 432, 440, 442], id: \.self) { hz in
                    Button(String(format: "%.0f", hz)) { model.piano.a4 = hz }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var temperamentSection: some View {
        Section("Temperament") {
            Picker("Temperament", selection: $model.piano.temperament) {
                ForEach(Temperament.all) { Text($0.name).tag($0.id) }
                Text("Custom").tag("custom")
            }
            if model.piano.temperament == "custom" {
                ForEach(0..<12, id: \.self) { i in customRow(i) }
            }
        }
    }

    private func customRow(_ i: Int) -> some View {
        let name = Keys.names[(i + 3) % 12]
        return Stepper(value: $model.piano.custom[i], in: -50...50, step: 0.5) {
            LabeledContent(name, value: String(format: "%+.1f¢", model.piano.custom[i]))
        }
    }

    private var stretchSection: some View {
        Section {
            Picker("Style", selection: styleName) {
                ForEach(Style.presets, id: \.name) { Text($0.name).tag($0.name) }
                if model.piano.style.name == "Custom" { Text("Custom").tag("Custom") }
            }
            DisclosureGroup("Fine control") {
                slider("2:1 octaves", \.oct21, 0...1)
                slider("4:2 octaves", \.oct42, 0...1)
                slider("6:3 octaves", \.oct63, 0...1)
                slider("10:5 octaves", \.oct105, 0...1)
                slider("Twelfths", \.twelfth, 0...1)
                slider("Double octaves", \.double, 0...1)
                slider("Extra treble, cents", \.extraTreble, -10...20)
                slider("Extra bass, cents", \.extraBass, -10...20)
            }
        } header: { Text("Stretch") } footer: {
            Text("The stretch follows your piano's own strings. These set which intervals matter most.")
        }
    }

    private var styleName: Binding<String> {
        Binding(get: { model.piano.style.name },
                set: { name in
                    if let preset = Style.presets.first(where: { $0.name == name }) { model.piano.style = preset }
                })
    }

    private func slider(_ title: String, _ path: WritableKeyPath<Style, Double>, _ range: ClosedRange<Double>) -> some View {
        let value = Binding<Double>(
            get: { model.piano.style[keyPath: path] },
            set: { newValue in
                var style = model.piano.style
                style[keyPath: path] = newValue
                style.name = "Custom"
                model.piano.style = style
            })
        return VStack(alignment: .leading, spacing: 2) {
            LabeledContent(title, value: String(format: "%.2f", value.wrappedValue)).font(.subheadline)
            Slider(value: value, in: range)
        }
    }

    private var raiseSection: some View {
        Section {
            Toggle("Pitch raise", isOn: $model.pitchRaise)
            if model.pitchRaise {
                VStack(alignment: .leading) {
                    LabeledContent("Overpull", value: String(format: "%.0f%%", model.overpullStrength * 100))
                    Slider(value: $model.overpullStrength, in: 0.3...1.5)
                }
                VStack(alignment: .leading) {
                    LabeledContent("Never more than", value: String(format: "%.0f¢ sharp", model.overpullCap))
                    Slider(value: $model.overpullCap, in: 5...35, step: 1)
                }
            }
        } header: { Text("Flat pianos") } footer: {
            Text("Aims sharp by a share of how flat each area was when measured, because the rest of the piano sinks as you add tension. Measure first, then tune the whole piano once with this on, and once more with it off. Old or rusty strings can break and fly: raise in several small passes and wear eye protection.")
        }
    }

    private var toneSection: some View {
        Section("Reference tone") {
            Stepper("Partials: \(model.tonePartials)", value: $model.tonePartials, in: 1...8)
        }
    }
}

struct CalibrationView: View {
    @EnvironmentObject var model: AppModel
    @State private var hertz = 440.0

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Known tone")
                    Spacer()
                    TextField("Hz", value: $hertz, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 100)
                    Text("Hz")
                }
                LabeledContent("Heard", value: heard)
                Button("Use this correction") {
                    if let cents = model.calibrationReading { model.calibration = -cents }
                }
                .disabled(model.calibrationReading == nil)
            } footer: {
                Text("Play a steady tone from a source you trust more than this device. Phone clocks are normally within a small fraction of a cent, so most people can skip this.")
            }
            Section {
                Button("Reset to no correction") { model.calibration = 0 }
            }
        }
        .navigationTitle("Calibrate")
        .onAppear { model.calibrationTone = hertz }
        .onDisappear { model.calibrationTone = nil }
        .onChange(of: hertz) { value in
            if value >= 100 && value <= 5000 { model.calibrationTone = value }
        }
    }

    private var heard: String {
        guard let cents = model.calibrationReading else { return "Listening…" }
        return String(format: "%+.2f¢", cents)
    }
}
