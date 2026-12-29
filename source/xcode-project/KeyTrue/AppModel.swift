import SwiftUI

enum Activity: String, CaseIterable, Identifiable {
    case measure = "Measure"
    case tune = "Tune"
    var id: String { rawValue }
}

enum NoteMode: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case step = "Nearby"
    case lock = "Lock"
    var id: String { rawValue }
}

struct Reading {
    var key: Int
    var cents: Double
    var beat: Double
    var partial: Int
    var frequency: Double
    var inharmonicity: Double
    var partials: [(n: Int, freq: Double, amp: Double)]
    var time: Date
}

struct HistoryPoint: Identifiable {
    let id: Int
    let time: Date
    let cents: Double
}

/// What the analysis thread needs; copied under a lock.
private struct EngineSettings {
    var a4 = 440.0
    var target = [Double](repeating: 0, count: Keys.count)
    var B = [Double](repeating: 0.0005, count: Keys.count)
    var low = 0
    var high = Keys.count - 1
    var range = 60.0
    var calibration = 0.0
    var calibrationTone: Double?
    var paused = false
    var generation = 0
}

final class AppModel: ObservableObject {
    @Published var piano: Piano { didSet { pianoChanged(from: oldValue) } }
    @Published var library: [Piano] = []

    @Published var activity: Activity = .measure { didSet { updateSettings() } }
    @Published var noteMode: NoteMode = .auto { didSet { updateSettings() } }
    @Published var selectedKey = 48 { didSet { if selectedKey != oldValue { selectionChanged() } } }

    @Published var pitchRaise = false { didSet { recompute() } }
    @Published var overpullStrength = 1.0 { didSet { recompute() } }
    @Published var overpullCap = 20.0 { didSet { recompute() } }

    @Published private(set) var reading: Reading?
    @Published private(set) var level = -100.0
    @Published private(set) var history: [HistoryPoint] = []
    @Published private(set) var spectrum = [Float](repeating: -90, count: 240)
    @Published private(set) var justSaved: Int?

    /// Cents from equal temperament at the chosen A4, without and with pitch-raise overpull.
    @Published private(set) var curve = [Double](repeating: 0, count: Keys.count)
    @Published private(set) var overpull = [Double](repeating: 0, count: Keys.count)
    @Published private(set) var modelB = [Double](repeating: 0.0005, count: Keys.count)

    @Published var calibration = UserDefaults.standard.double(forKey: "calibrationCents") {
        didSet { UserDefaults.standard.set(calibration, forKey: "calibrationCents"); updateSettings() }
    }
    @Published var calibrationTone: Double? { didSet { calibrationReading = nil; updateSettings() } }
    @Published private(set) var calibrationReading: Double?   // measured cents from the known tone

    @Published private(set) var tonePlaying = false
    @Published var tonePartials = 4 { didSet { if tonePlaying { playTone() } } }

    @Published var showAudioError = false
    @Published private(set) var audioError = ""
    @Published var fileError: String?

    let spectrumLow = 25.0
    let spectrumHigh = 12000.0
    let tolerance = 1.0

    private let audio = AudioEngine()
    private let queue = DispatchQueue(label: "keytrue.analysis", qos: .userInteractive)
    private let lock = NSLock()
    private var shared = EngineSettings()
    private var timer: DispatchSourceTimer?
    private var saveWork: DispatchWorkItem?
    private var historyID = 0
    private var strobeBase = 0.0
    private var strobeRate = 0.0
    private var strobeTime = Date()

    // Used only on `queue`.
    private let core: OpaquePointer = tc_create()
    private var tracker = tc_tracker()
    private var lastTarget = [Double](repeating: 0, count: Keys.count)
    private var samples = [Float](repeating: 0, count: Int(TC_FRAME))
    private var bands = [Float](repeating: -90, count: 240)

    init() {
        let saved = PianoStore.loadAll()
        let lastID = UserDefaults.standard.string(forKey: "currentPiano")
        let match = saved.first(where: { $0.id.uuidString == lastID })
        piano = match ?? saved.first ?? Piano()
        library = saved
        tc_tracker_reset(&tracker)
        audio.onError = { [weak self] text in
            self?.audioError = text
            self?.showAudioError = true
        }
        activity = piano.measuredCount >= 8 ? .tune : .measure
        recompute()
    }

    deinit { timer?.cancel(); tc_destroy(core) }

    // MARK: Running

    func start() {
        UIApplication.shared.isIdleTimerDisabled = true
        audio.start()
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.3, repeating: 0.085)
        t.setEventHandler { [weak self] in self?.analyse() }
        t.resume()
        timer = t
    }

    func stop() {
        UIApplication.shared.isIdleTimerDisabled = false
        timer?.cancel()
        timer = nil
        stopTone()
        audio.stop()
        saveNow()
    }

    private func analyse() {
        lock.lock()
        let s = shared
        lock.unlock()
        guard audio.snapshot(into: &samples), !s.paused else { return }
        let rate = audio.sampleRate * pow(2, s.calibration / 1200)

        if let tone = s.calibrationTone {
            // Measured against the raw clock, so the result replaces the old calibration.
            let f = tc_measure_tone(core, samples, audio.sampleRate, tone)
            let cents: Double? = f > 0 ? 1200 * log2(f / tone) : nil
            DispatchQueue.main.async { self.calibrationReading = cents }
            return
        }

        var r = tc_result()
        tc_analyze(core, samples, rate, s.a4, s.target, s.B, Int32(s.low), Int32(s.high), s.range, &r)
        if r.level_db < -65 { r.key = -1 }
        if r.key >= 0 {
            // Readings taken against an older target cannot be mixed with new ones.
            let k = Int(r.key)
            if abs(lastTarget[k] - s.target[k]) > 0.2 { tc_tracker_reset(&tracker) }
        }
        lastTarget = s.target
        let bandCount = Int32(bands.count)
        tc_spectrum(core, rate, spectrumLow, spectrumHigh, &bands, bandCount)
        var steadyCents = 0.0
        var steadyB = 0.0
        let steady = tc_tracker_push(&tracker, &r, &steadyCents, &steadyB) == 1
        let result = r
        let copy = bands
        DispatchQueue.main.async {
            guard self.currentGeneration == s.generation else { return }
            self.show(result, copy)
            if steady && result.key >= 0 { self.store(Int(result.key), steadyCents, steadyB) }
        }
    }

    private var currentGeneration: Int {
        lock.lock()
        defer { lock.unlock() }
        return shared.generation
    }

    private func show(_ r: tc_result, _ bands: [Float]) {
        level = r.level_db
        spectrum = bands
        let now = Date()
        guard r.key >= 0 else {
            if let last = reading, now.timeIntervalSince(last.time) > 1.2 { setStrobe(0) }
            return
        }
        let key = Int(r.key)
        if noteMode != .lock && key != selectedKey { selectedKey = key }
        let numbers = withUnsafeBytes(of: r.pn) { Array($0.bindMemory(to: Int32.self)) }
        let freqs = withUnsafeBytes(of: r.pf) { Array($0.bindMemory(to: Double.self)) }
        let amps = withUnsafeBytes(of: r.pa) { Array($0.bindMemory(to: Double.self)) }
        let found = (0..<Int(r.count)).map { (n: Int(numbers[$0]), freq: freqs[$0], amp: amps[$0]) }
        reading = Reading(key: key, cents: r.cents, beat: r.beat_hz, partial: Int(r.main_partial),
                          frequency: r.main_freq, inharmonicity: r.B, partials: found, time: now)
        historyID += 1
        history.append(HistoryPoint(id: historyID, time: now, cents: r.cents))
        history.removeAll { now.timeIntervalSince($0.time) > 12 }
        setStrobe(r.beat_hz)
    }

    private func store(_ key: Int, _ cents: Double, _ B: Double) {
        let absolute = cents + target(key) + 1200 * log2(piano.a4 / 440)
        switch activity {
        case .measure:
            // Without a fitted inharmonicity, keep listening.
            guard B > 0 else { return }
            var p = piano
            p.measuredB[key] = B
            p.before[key] = absolute
            piano = p
        case .tune:
            piano.latest[key] = absolute
        }
        if justSaved != key {
            justSaved = key
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func setStrobe(_ rate: Double) {
        let now = Date()
        strobeBase = strobePhase(at: now)
        strobeTime = now
        strobeRate = rate
    }

    func strobePhase(at date: Date) -> Double {
        let p = strobeBase + strobeRate * date.timeIntervalSince(strobeTime)
        return p - floor(p)
    }

    // MARK: Targets

    func target(_ key: Int) -> Double { curve[key] + (pitchRaise && activity == .tune ? overpull[key] : 0) }

    func deviation(_ absolute: Double?, _ key: Int) -> Double? {
        guard let absolute = absolute else { return nil }
        return absolute - 1200 * log2(piano.a4 / 440) - curve[key]
    }

    func targetFrequency(_ key: Int, partial: Int = 1) -> Double {
        tc_partial_freq(Int32(key), Int32(partial), piano.a4, target(key), modelB[key])
    }

    private func pianoChanged(from old: Piano) {
        if old.id != piano.id {
            UserDefaults.standard.set(piano.id.uuidString, forKey: "currentPiano")
            justSaved = nil
            reading = nil
            history = []
        }
        guard old != piano else { return }
        recompute()
        scheduleSave()
    }

    private func recompute() {
        var B = [Double](repeating: 0, count: Keys.count)
        tc_fill_B(piano.measuredB, &B)
        var c = [Double](repeating: 0, count: Keys.count)
        var style = piano.style.core
        tc_curve(B, &style, &c)
        let offsets = Temperament.offsets(for: piano)
        for k in 0..<Keys.count { c[k] += offsets[Keys.pitchClass(k)] }
        modelB = B
        curve = c

        var dev = [Double](repeating: 0, count: Keys.count)
        var has = [Int32](repeating: 0, count: Keys.count)
        for k in 0..<Keys.count {
            if let d = deviation(piano.before[k], k) { dev[k] = d; has[k] = 1 }
        }
        var over = [Double](repeating: 0, count: Keys.count)
        tc_overpull(dev, has, overpullStrength, overpullCap, 28, &over)
        overpull = over
        updateSettings()
    }

    private func updateSettings() {
        lock.lock()
        shared.a4 = piano.a4
        shared.target = (0..<Keys.count).map { target($0) }
        shared.B = modelB
        shared.calibration = calibration
        shared.calibrationTone = calibrationTone
        shared.paused = tonePlaying
        switch noteMode {
        case .auto: shared.low = 0; shared.high = Keys.count - 1; shared.range = 60
        case .step: shared.low = max(0, selectedKey - 2); shared.high = min(Keys.count - 1, selectedKey + 2); shared.range = 60
        case .lock: shared.low = selectedKey; shared.high = selectedKey; shared.range = 250
        }
        shared.generation += 1
        lock.unlock()
    }

    private func selectionChanged() {
        history = []
        justSaved = nil
        if noteMode != .auto { updateSettings() }
        if tonePlaying { playTone() }
    }

    func resetTracker() { queue.async { tc_tracker_reset(&self.tracker) } }

    // MARK: Tone

    func playTone() {
        let count = max(1, tonePartials)
        let freqs = (1...count).map { targetFrequency(selectedKey, partial: $0) }.filter { $0 < 16000 }
        let amps = freqs.indices.map { 1 / Double($0 + 1) }
        audio.setTone(frequencies: freqs, amplitudes: amps)
        if !tonePlaying { tonePlaying = true; updateSettings() }
    }

    func stopTone() {
        audio.stopTone()
        guard tonePlaying else { return }
        tonePlaying = false
        updateSettings()
    }

    // MARK: Files

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        var p = piano
        p.modified = Date()
        do {
            try PianoStore.save(p)
            library = PianoStore.loadAll()
        } catch { fileError = "The piano could not be saved: \(error.localizedDescription)" }
    }

    func open(_ p: Piano) {
        guard p.id != piano.id else { return }
        saveNow()
        piano = p
        pitchRaise = false
        activity = p.measuredCount >= 8 ? .tune : .measure
    }

    func newPiano(named name: String) {
        saveNow()
        var p = Piano()
        if !name.isEmpty { p.name = name }
        piano = p
        pitchRaise = false
        activity = .measure
        saveNow()
    }

    func duplicate(_ p: Piano) {
        var copy = p
        copy.id = UUID()
        copy.name = p.name + " copy"
        do { try PianoStore.save(copy); library = PianoStore.loadAll() }
        catch { fileError = error.localizedDescription }
    }

    func delete(_ p: Piano) {
        do {
            if FileManager.default.fileExists(atPath: PianoStore.url(p).path) { try PianoStore.delete(p) }
            library = PianoStore.loadAll()
            if p.id == piano.id {
                piano = library.first ?? Piano()
                saveWork?.cancel()
            }
        } catch { fileError = error.localizedDescription }
    }

    func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            var p = try PianoStore.read(url)
            if library.contains(where: { $0.id == p.id }) { p.id = UUID(); p.name += " (imported)" }
            try PianoStore.save(p)
            library = PianoStore.loadAll()
        } catch { fileError = "That file is not a KeyTrue piano." }
    }

    /// Start a fresh tuning visit: keep the inharmonicity, forget the pitches.
    func clearPitches() {
        var p = piano
        p.before = [Double?](repeating: nil, count: Keys.count)
        p.latest = p.before
        piano = p
        justSaved = nil
        resetTracker()
    }

    func clearMeasurements() {
        var p = piano
        p.measuredB = [Double](repeating: 0, count: Keys.count)
        p.before = [Double?](repeating: nil, count: Keys.count)
        p.latest = p.before
        piano = p
        activity = .measure
        justSaved = nil
        resetTracker()
    }
}
