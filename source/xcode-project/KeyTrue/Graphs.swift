import SwiftUI

/// Shared plotting helpers.
private struct Plot {
    let size: CGSize
    let low: Double
    let high: Double

    func x(_ key: Int) -> CGFloat { (CGFloat(key) + 0.5) * size.width / CGFloat(Keys.count) }
    func y(_ value: Double) -> CGFloat {
        let t = (value - low) / (high - low)
        return size.height * CGFloat(1 - min(1.1, max(-0.1, t)))
    }

    func gridLine(_ context: GraphicsContext, _ value: Double, _ label: String) {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: y(value)))
        path.addLine(to: CGPoint(x: size.width, y: y(value)))
        context.stroke(path, with: .color(Theme.line), lineWidth: 0.5)
        let text = Text(label).font(.caption2).foregroundColor(Theme.muted)
        context.draw(text, at: CGPoint(x: 4, y: y(value) - 7), anchor: .leading)
    }

    func dot(_ context: GraphicsContext, _ point: CGPoint, _ radius: CGFloat, _ color: Color, filled: Bool) {
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        let path = Path(ellipseIn: rect)
        if filled { context.fill(path, with: .color(color)) } else { context.stroke(path, with: .color(color), lineWidth: 1) }
    }

    func selection(_ context: GraphicsContext, _ key: Int) {
        let rect = CGRect(x: x(key) - 1.5, y: 0, width: 3, height: size.height)
        context.fill(Path(rect), with: .color(Theme.brass.opacity(0.35)))
    }
}

private struct Legend: View {
    let items: [(String, Color, Bool)]
    var body: some View {
        HStack(spacing: 12) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    Image(systemName: items[i].2 ? "circle.fill" : "circle").font(.system(size: 6)).foregroundColor(items[i].1)
                    Text(items[i].0).font(.caption2).foregroundColor(Theme.muted)
                }
            }
        }
        .padding(6)
    }
}

/// The target stretch with where each string was found and where it is now.
struct CurveGraph: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in draw(context, size) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    let key = Int(value.location.x / max(geo.size.width, 1) * CGFloat(Keys.count))
                    model.selectedKey = min(Keys.count - 1, max(0, key))
                })
        }
        .overlay(alignment: .topTrailing) {
            Legend(items: [("Target", Theme.brass, true), ("Before", Theme.muted, false), ("Now", Theme.good, true)])
        }
        .accessibilityLabel("Tuning curve, cents from equal temperament")
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let targets = (0..<Keys.count).map { model.target($0) }
        let shift = 1200 * log2(model.piano.a4 / 440)
        let before = model.piano.before.map { $0.map { $0 - shift } }
        let latest = model.piano.latest.map { $0.map { $0 - shift } }
        let all = targets + before.compactMap { $0 } + latest.compactMap { $0 }
        let low = min(-30, (all.min() ?? 0) - 5)
        let high = max(40, (all.max() ?? 0) + 8)
        let plot = Plot(size: size, low: low, high: high)

        let step: Double = high - low > 160 ? 50 : 20
        var v = (low / step).rounded(.up) * step
        while v < high {
            plot.gridLine(context, v, String(format: "%+.0f¢", v))
            v += step
        }
        plot.selection(context, model.selectedKey)

        var line = Path()
        for k in 0..<Keys.count {
            let p = CGPoint(x: plot.x(k), y: plot.y(targets[k]))
            if k == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        context.stroke(line, with: .color(Theme.brass), lineWidth: 1.5)

        for k in 0..<Keys.count {
            if let b = before[k] { plot.dot(context, CGPoint(x: plot.x(k), y: plot.y(b)), 2, Theme.muted, filled: false) }
            if let n = latest[k] {
                let color = Theme.deviation(n - targets[k], tolerance: 1.5)
                plot.dot(context, CGPoint(x: plot.x(k), y: plot.y(n)), 2.3, color, filled: true)
            }
        }
    }
}

/// The last twelve seconds of pitch for the current key.
struct HistoryGraph: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            Canvas { context, size in draw(context, size, timeline.date) }
        }
        .accessibilityLabel("Recent pitch")
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ now: Date) {
        let furthest = model.history.map { abs($0.cents) }.max() ?? 0
        let span: Double = furthest < 4 ? 5 : (furthest < 18 ? 20 : max(60, furthest * 1.1))
        let plot = Plot(size: size, low: -span, high: span)
        for v in [-span * 0.8, -span * 0.4, 0, span * 0.4, span * 0.8] {
            plot.gridLine(context, v, String(format: "%+.0f¢", v))
        }
        let band = CGRect(x: 0, y: plot.y(model.tolerance), width: size.width, height: plot.y(-model.tolerance) - plot.y(model.tolerance))
        context.fill(Path(band), with: .color(Theme.good.opacity(0.15)))
        for h in model.history {
            let age = now.timeIntervalSince(h.time)
            let x = size.width * CGFloat(1 - age / 12)
            let color = Theme.deviation(h.cents, tolerance: model.tolerance)
            plot.dot(context, CGPoint(x: x, y: plot.y(h.cents)), 2.5, color, filled: true)
        }
    }
}

/// Live spectrum with the detected partials marked.
struct SpectrumGraph: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Canvas { context, size in draw(context, size) }
            .accessibilityLabel("Live spectrum")
    }

    private func x(_ f: Double, _ width: CGFloat) -> CGFloat {
        width * CGFloat(log(f / model.spectrumLow) / log(model.spectrumHigh / model.spectrumLow))
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let plot = Plot(size: size, low: -80, high: 6)
        for v in [-60.0, -40, -20, 0] { plot.gridLine(context, v, String(format: "%.0f dB", v)) }
        for f in [50.0, 100, 200, 500, 1000, 2000, 5000, 10000] {
            let label = f >= 1000 ? String(format: "%.0fk", f / 1000) : String(format: "%.0f", f)
            let text = Text(label).font(.caption2).foregroundColor(Theme.muted)
            context.draw(text, at: CGPoint(x: x(f, size.width), y: size.height - 8))
        }
        var path = Path()
        let bands = model.spectrum
        for i in bands.indices {
            let p = CGPoint(x: size.width * CGFloat(i) / CGFloat(max(bands.count - 1, 1)), y: plot.y(Double(bands[i])))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        context.stroke(path, with: .color(Theme.ivory.opacity(0.85)), lineWidth: 1)
        guard let r = model.reading, Date().timeIntervalSince(r.time) < 1.5 else { return }
        for p in r.partials {
            let px = x(p.freq, size.width)
            let color = p.n == r.partial ? Theme.brass : Theme.good
            context.fill(Path(CGRect(x: px - 0.75, y: 14, width: 1.5, height: size.height - 30)), with: .color(color.opacity(0.4)))
            context.draw(Text("\(p.n)").font(.caption2).foregroundColor(color), at: CGPoint(x: px, y: 8))
        }
    }
}

/// Inharmonicity (log scale): measured strings over the fitted model.
struct InharmonicityGraph: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Canvas { context, size in draw(context, size) }
            .overlay(alignment: .topLeading) {
                Legend(items: [("Measured stiffness", Theme.good, true), ("Used for the curve", Theme.brass, true)])
            }
            .accessibilityLabel("String inharmonicity")
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let plot = Plot(size: size, low: -4.6, high: -1.2)
        for v in [-4.0, -3, -2] { plot.gridLine(context, v, String(format: "%g", pow(10, v))) }
        plot.selection(context, model.selectedKey)
        var line = Path()
        for k in 0..<Keys.count {
            let p = CGPoint(x: plot.x(k), y: plot.y(log10(model.modelB[k])))
            if k == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        context.stroke(line, with: .color(Theme.brass), lineWidth: 1.5)
        for k in 0..<Keys.count where model.piano.measuredB[k] > 0 {
            plot.dot(context, CGPoint(x: plot.x(k), y: plot.y(log10(model.piano.measuredB[k]))), 2.3, Theme.good, filled: true)
        }
    }
}
