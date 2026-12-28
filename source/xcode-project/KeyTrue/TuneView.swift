import SwiftUI

enum Graph: String, CaseIterable, Identifiable {
    case curve = "Curve"
    case history = "Pitch"
    case spectrum = "Spectrum"
    case inharmonicity = "Strings"
    var id: String { rawValue }
}

struct TuneView: View {
    @EnvironmentObject var model: AppModel
    @State private var graph: Graph = .curve

    var body: some View {
        VStack(spacing: 12) {
            header
            NotePanel()
            StrobeView().frame(height: 74)
            Picker("Graph", selection: $graph) {
                ForEach(Graph.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            graphView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            KeyboardStrip().frame(height: 54)
            controls
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.back.ignoresSafeArea())
    }

    private var header: some View {
        HStack {
            Picker("Activity", selection: $model.activity) {
                ForEach(Activity.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 180)
            Spacer()
            if model.pitchRaise && model.activity == .tune {
                Text("Pitch raise").font(.caption.bold()).foregroundColor(Theme.sharp)
            }
            Text(progress).font(.caption).foregroundColor(Theme.muted).monospacedDigit()
        }
    }

    private var progress: String {
        let done = model.activity == .measure ? model.piano.measuredCount : model.piano.tunedCount
        return "\(done) of 88"
    }

    @ViewBuilder private var graphView: some View {
        switch graph {
        case .curve: CurveGraph()
        case .history: HistoryGraph()
        case .spectrum: SpectrumGraph()
        case .inharmonicity: InharmonicityGraph()
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            stepButton("chevron.left", -1, "Previous key")
            Picker("Note choice", selection: $model.noteMode) {
                ForEach(NoteMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            stepButton("chevron.right", 1, "Next key")
            Button {
                if model.tonePlaying { model.stopTone() } else { model.playTone() }
            } label: {
                Image(systemName: model.tonePlaying ? "speaker.wave.2.fill" : "speaker.wave.2")
                    .frame(width: 44, height: 44)
                    .background(model.tonePlaying ? Theme.brass : Theme.panel)
                    .foregroundColor(model.tonePlaying ? Theme.back : Theme.ivory)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel(model.tonePlaying ? "Stop tone" : "Play target tone")
        }
    }

    private func stepButton(_ symbol: String, _ delta: Int, _ label: String) -> some View {
        Button {
            model.selectedKey = min(Keys.count - 1, max(0, model.selectedKey + delta))
        } label: {
            Image(systemName: symbol)
                .frame(width: 44, height: 44)
                .background(Theme.panel)
                .foregroundColor(Theme.ivory)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(label)
    }
}

// MARK: - Note and number

struct NotePanel: View {
    @EnvironmentObject var model: AppModel

    private var current: Reading? {
        guard let r = model.reading, r.key == model.selectedKey else { return nil }
        return r
    }

    var body: some View {
        let key = model.selectedKey
        HStack(alignment: .firstTextBaseline) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Keys.letter(key)).font(.system(size: 68, weight: .semibold, design: .serif))
                Text(String(Keys.octave(key))).font(.system(size: 28, design: .serif)).foregroundColor(Theme.muted)
            }
            .foregroundColor(Theme.ivory)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(centsText)
                    .font(.system(size: 46, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(color)
                Text(detail).font(.footnote).monospacedDigit().foregroundColor(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var centsText: String {
        guard let r = current else { return "–" }
        return String(format: "%+.1f¢", r.cents)
    }

    private var color: Color {
        guard let r = current else { return Theme.muted }
        return Theme.deviation(r.cents, tolerance: model.tolerance)
    }

    private var detail: String {
        if model.tonePlaying { return "Playing the target, listening paused" }
        guard let r = current else {
            return String(format: "Target %.2f Hz. Play the key.", model.targetFrequency(model.selectedKey))
        }
        if model.activity == .measure && model.justSaved == r.key { return "Measured. Play the next key." }
        return String(format: "%.2f Hz at partial %d, %.1f beats/s", r.frequency, r.partial, abs(r.beat))
    }
}

// MARK: - Strobe

/// Stripes drift right when sharp, left when flat, and stand still in tune.
struct StrobeView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let phase = model.strobePhase(at: timeline.date)
                draw(context, size, phase)
            }
        }
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ phase: Double) {
        let live: Bool
        if let r = model.reading { live = r.key == model.selectedKey && Date().timeIntervalSince(r.time) < 1.5 } else { live = false }
        let cents = model.reading?.cents ?? 0
        let color = live ? Theme.deviation(cents, tolerance: model.tolerance) : Theme.line
        let rowHeight = size.height / 2
        for row in 0..<2 {
            let count = row == 0 ? 4 : 8
            let period = size.width / CGFloat(count)
            let offset = CGFloat(phase) * period
            for i in -1...count {
                let x = CGFloat(i) * period + offset
                let rect = CGRect(x: x, y: CGFloat(row) * rowHeight + 3, width: period / 2, height: rowHeight - 6)
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(color.opacity(row == 0 ? 0.95 : 0.6)))
            }
        }
    }
}

// MARK: - Keyboard

struct KeyboardStrip: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in draw(context, size) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    let position = value.location.x / max(geo.size.width, 1)
                    let key = Int(position * CGFloat(Keys.count))
                    model.selectedKey = min(Keys.count - 1, max(0, key))
                })
        }
        .accessibilityElement()
        .accessibilityLabel("Keyboard")
        .accessibilityValue(Keys.name(model.selectedKey))
        .accessibilityAdjustableAction { direction in
            let delta = direction == .increment ? 1 : -1
            model.selectedKey = min(Keys.count - 1, max(0, model.selectedKey + delta))
        }
    }

    // Every key gets the same width so the strip lines up with the graphs above.
    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let w = size.width / CGFloat(Keys.count)
        for k in 0..<Keys.count {
            let black = Keys.isBlack(k)
            let rect = CGRect(x: CGFloat(k) * w, y: 0, width: w - 0.5, height: black ? size.height * 0.62 : size.height)
            var color = black ? Color.black : Theme.ivory
            if done(k) { color = black ? Theme.good.opacity(0.55) : Theme.good }
            if k == model.selectedKey { color = Theme.brass }
            context.fill(Path(rect), with: .color(color))
        }
    }

    private func done(_ k: Int) -> Bool {
        model.activity == .measure ? model.piano.measuredB[k] > 0 : model.piano.latest[k] != nil
    }
}
