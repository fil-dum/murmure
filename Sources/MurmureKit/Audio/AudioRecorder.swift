import AVFoundation
import AudioToolbox
import CoreAudio

/// Capte le micro et accumule des échantillons 16 kHz mono.
public final class AudioRecorder: @unchecked Sendable {
    /// Niveau sonore 0…1, appelé sur le fil principal environ 20 fois par seconde.
    public var onLevel: ((Float) -> Void)?
    /// Micro à utiliser (identifiant stable). Nil = l'entrée par défaut du système.
    public var deviceUID: String?

    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var samples: [Float] = []
    private var converter: AVAudioConverter?
    private var running = false

    public init() {}

    public var isRunning: Bool { running }

    public func start() throws {
        guard !running else { return }
        lock.withLock { samples.removeAll(keepingCapacity: true) }

        let input = engine.inputNode
        selectDevice(on: input)
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0 else {
            throw TranscriptionError.audioConversionFailed
        }
        let target = AudioFileLoader.format16k
        converter = AVAudioConverter(from: source, to: target)

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: source) { [weak self] buffer, _ in
            self?.consume(buffer, target: target)
        }
        engine.prepare()
        try engine.start()
        running = true
    }

    /// Arrête la capture et rend tout l'audio accumulé.
    @discardableResult
    public func stop() -> [Float] {
        guard running else { return [] }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        return lock.withLock { samples }
    }

    /// Copie de l'audio accumulé à partir d'un index, sans arrêter la capture.
    public func snapshot(from index: Int = 0) -> [Float] {
        lock.withLock { index < samples.count ? Array(samples[index...]) : [] }
    }

    public var sampleCount: Int {
        lock.withLock { samples.count }
    }

    /// Branche l'entrée choisie; si elle est absente (micro débranché), garde celle du système.
    private func selectDevice(on input: AVAudioInputNode) {
        guard let deviceUID, let device = AudioDevices.device(uid: deviceUID), let unit = input.audioUnit else { return }
        var id = device.id
        AudioUnitSetProperty(
            unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
            &id, UInt32(MemoryLayout<AudioDeviceID>.size))
    }

    private func consume(_ buffer: AVAudioPCMBuffer, target: AVAudioFormat) {
        guard let converter else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }

        var fed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, output.frameLength > 0, let channel = output.floatChannelData?[0] else { return }
        let chunk = UnsafeBufferPointer(start: channel, count: Int(output.frameLength))

        var sum: Float = 0
        for value in chunk { sum += value * value }
        let rms = (sum / Float(chunk.count)).squareRoot()
        lock.withLock { samples.append(contentsOf: chunk) }

        if let onLevel {
            // -50 dB (silence) … -10 dB (voix forte) ramené sur 0…1.
            let decibels = 20 * log10(max(rms, 1e-6))
            let level = min(max((decibels + 50) / 40, 0), 1)
            DispatchQueue.main.async { onLevel(level) }
        }
    }
}
