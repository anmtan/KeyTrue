import AVFoundation

/// Microphone capture into a ring buffer, plus the reference-tone generator.
final class AudioEngine {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private let size = Int(TC_FRAME)
    private var ring = [Float](repeating: 0, count: Int(TC_FRAME))
    private var writeAt = 0
    private var fresh = 0
    private var toneNode: AVAudioSourceNode?
    private var observers: [NSObjectProtocol] = []
    private let tone = ToneState()

    private(set) var sampleRate: Double = 48000
    private(set) var running = false
    var onError: ((String) -> Void)?

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.restart()
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if raw == AVAudioSession.InterruptionType.ended.rawValue { self?.restart() }
        })
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    func start() {
        guard !running else { return }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                if granted { self?.begin() }
                else { self?.onError?("KeyTrue needs the microphone to hear the piano. Turn it on in Settings.") }
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func restart() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        begin()
    }

    private func begin() {
        guard !running else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            // Measurement mode turns off the voice processing that would bend readings.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try session.setPreferredSampleRate(48000)
            try session.setActive(true)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                onError?("No microphone input is available.")
                return
            }
            sampleRate = format.sampleRate
            attachToneIfNeeded()
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
                self?.append(buffer)
            }
            engine.prepare()
            try engine.start()
            running = true
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            onError?("Audio could not start: \(error.localizedDescription)")
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        lock.lock()
        for i in 0..<n {
            ring[writeAt] = data[i]
            writeAt += 1
            if writeAt == size { writeAt = 0 }
        }
        fresh += n
        lock.unlock()
    }

    /// Copies the newest second or so, oldest first. False when nothing new arrived.
    func snapshot(into out: inout [Float]) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard fresh > 0 else { return false }
        fresh = 0
        let tail = size - writeAt
        for i in 0..<tail { out[i] = ring[writeAt + i] }
        for i in 0..<writeAt { out[tail + i] = ring[i] }
        return true
    }

    // MARK: Tone

    func setTone(frequencies: [Double], amplitudes: [Double]) { tone.set(frequencies, amplitudes) }
    func stopTone() { tone.set([], []) }

    private func attachToneIfNeeded() {
        guard toneNode == nil, let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1) else { return }
        let state = tone
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let raw = buffers.first?.mData else { return noErr }
            state.render(raw.assumingMemoryBound(to: Float.self), Int(frameCount), 48000)
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        toneNode = node
    }
}

/// Fixed-size oscillator bank; never allocates on the audio thread.
private final class ToneState {
    private let maxPartials = 8
    private let lock = NSLock()
    private let freq = UnsafeMutablePointer<Double>.allocate(capacity: 8)
    private let goal = UnsafeMutablePointer<Double>.allocate(capacity: 8)
    private let gain = UnsafeMutablePointer<Double>.allocate(capacity: 8)
    private let phase = UnsafeMutablePointer<Double>.allocate(capacity: 8)

    init() {
        for p in [freq, goal, gain, phase] { p.initialize(repeating: 0, count: 8) }
    }

    deinit {
        for p in [freq, goal, gain, phase] { p.deallocate() }
    }

    func set(_ f: [Double], _ a: [Double]) {
        lock.lock()
        let total = max(a.prefix(maxPartials).reduce(0, +), 0.001)
        for i in 0..<maxPartials {
            if i < f.count && i < a.count {
                freq[i] = f[i]
                goal[i] = 0.5 * a[i] / total
            } else {
                goal[i] = 0
            }
        }
        lock.unlock()
    }

    func render(_ out: UnsafeMutablePointer<Float>, _ frames: Int, _ rate: Double) {
        for i in 0..<frames { out[i] = 0 }
        guard lock.try() else { return }
        defer { lock.unlock() }
        for p in 0..<maxPartials where goal[p] > 0 || gain[p] > 0.00001 {
            let step = 2 * Double.pi * freq[p] / rate
            var ph = phase[p]
            var g = gain[p]
            let target = goal[p]
            for i in 0..<frames {
                g += (target - g) * 0.001
                out[i] += Float(sin(ph) * g)
                ph += step
                if ph > 2 * Double.pi { ph -= 2 * Double.pi }
            }
            phase[p] = ph
            gain[p] = g
        }
    }
}
