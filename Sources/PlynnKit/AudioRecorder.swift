import AVFoundation

public enum AudioLevel {
    /// Root-mean-square level of a sample chunk (0 for empty input).
    public static func rms(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for s in samples { sum += s * s }
        return (sum / Float(samples.count)).squareRoot()
    }

    /// RMS of each fixed-size window across the chunk.
    ///
    /// One value per audio callback moves the meter at buffer rate (~12 Hz),
    /// which reads as laggy no matter how it's drawn. Slicing the same chunk
    /// into short windows yields several envelope points per callback, so the
    /// visualiser can run at UI rate off audio that already arrived.
    public static func envelope(of samples: [Float], windowSize: Int) -> [Float] {
        guard windowSize > 0, !samples.isEmpty else { return [] }
        var points: [Float] = []
        points.reserveCapacity(samples.count / windowSize + 1)
        var start = 0
        while start < samples.count {
            let end = min(start + windowSize, samples.count)
            var sum: Float = 0
            for i in start..<end { sum += samples[i] * samples[i] }
            points.append((sum / Float(end - start)).squareRoot())
            start = end
        }
        return points
    }

    /// Perceptual 0…1 from a raw RMS.
    ///
    /// Speech lands roughly between −50 and −10 dBFS, and loudness is
    /// logarithmic — scaling raw amplitude linearly leaves normal talking
    /// hugging the floor and shouting pinned at the ceiling. Mapping the dB
    /// range instead keeps the whole span of a voice visible.
    public static func normalized(rms: Float) -> Float {
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        let floor: Float = -50
        let ceiling: Float = -10
        return min(1, max(0, (db - floor) / (ceiling - floor)))
    }
}

public enum AudioError: Error {
    /// The input device reported no usable format — typically another app
    /// (FaceTime, Zoom) is mid-reconfiguring the shared device.
    case noInputFormat
}

/// Taps the default input device, converts to 16 kHz mono Float32.
/// start() opens the device in the background; stop() closes it and returns
/// all samples.
///
/// When another app engages voice processing on the shared input (FaceTime,
/// Zoom), CoreAudio reconfigures the device and AVAudioEngine posts a
/// configuration-change notification that silently stops the running graph.
/// We observe it and re-arm the tap so capture survives the reconfiguration.
public final class AudioRecorder: @unchecked Sendable {
    /// Opening a microphone can block for seconds (an iPhone over Continuity
    /// takes 2–6), so devices are opened and closed here, one at a time. On the
    /// main thread the wait held up the hotkey tap, and a triple-tap was missed.
    private static let deviceQueue = DispatchQueue(label: "co.charmtechnologies.plynn.microphone")

    private let engine = AVAudioEngine()
    private var samples: [Float] = []
    private var stopRequested = false
    private let lock = NSLock()
    private var configObserver: NSObjectProtocol?

    /// Called on the audio tap thread with each converted 16 kHz chunk —
    /// feeds both the streaming transcriber and the UI level meter.
    public var onChunk: (([Float]) -> Void)?

    /// Replaces the hardware open in tests.
    private let openDevice: (() throws -> Void)?

    public init() { openDevice = nil }

    init(openDevice: @escaping () throws -> Void) { self.openDevice = openDevice }

    /// Returns at once. `onFailure` runs on the device queue, and only if the
    /// microphone still won't open on a second try.
    public func start(onFailure: @escaping @Sendable (Error) -> Void) {
        Self.deviceQueue.async { [self] in
            guard !hasStopRequest else { return }
            do {
                try open()
            } catch {
                // A reconfiguring device (FaceTime/Zoom grabbing the mic) can
                // fail the first open; one retry after a beat usually catches
                // the settled format.
                NSLog("plynn: mic error \(error) — retrying")
                usleep(250_000)
                guard !hasStopRequest else { return }
                do { try open() } catch { onFailure(error) }
            }
        }
    }

    private func open() throws {
        if let openDevice { return try openDevice() }
        try armAndStart()
        // A device reconfiguration (another app grabbing/releasing the mic)
        // stops the engine without an error; rebuild the graph when it does.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            Self.deviceQueue.async {
                guard let self, !self.hasStopRequest else { return }
                try? self.armAndStart()
            }
        }
    }

    private var hasStopRequest: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopRequested
    }

    /// Install the tap for the current hardware format and (re)start the engine.
    /// Safe to call again after a configuration change.
    private func armAndStart() throws {
        let input = engine.inputNode
        engine.stop()
        input.removeTap(onBus: 0)

        let inFmt = input.outputFormat(forBus: 0)
        // A contended/reconfiguring device reports 0 Hz or 0 channels; installing
        // a tap with that format throws deep in CoreAudio. Fail cleanly instead.
        guard inFmt.sampleRate > 0, inFmt.channelCount > 0 else {
            throw AudioError.noInputFormat
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: inFmt) { [weak self] buffer, _ in
            guard let self, let chunk = try? Resampler.convert(buffer: buffer, to: AudioFile.targetFormat)
            else { return }
            self.lock.lock(); self.samples.append(contentsOf: chunk); self.lock.unlock()
            self.onChunk?(chunk)
        }
        engine.prepare()
        try engine.start()
    }

    /// Closes the microphone and returns everything it captured. A recorder is
    /// used once: an open still waiting its turn is skipped.
    public func stop() async -> [Float] {
        requestStop()
        return await withCheckedContinuation { continuation in
            Self.deviceQueue.async { [self] in
                close()
                lock.lock(); defer { lock.unlock() }
                continuation.resume(returning: samples)
            }
        }
    }

    private func requestStop() {
        lock.lock(); defer { lock.unlock() }
        stopRequested = true
    }

    private func close() {
        guard let configObserver else { return }  // never opened
        NotificationCenter.default.removeObserver(configObserver)
        self.configObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}
