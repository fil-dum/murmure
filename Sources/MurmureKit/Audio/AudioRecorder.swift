import AVFoundation
import AudioToolbox
import CoreAudio

/// Capte le micro et accumule des échantillons 16 kHz mono.
///
/// Passe directement par l'unité audio du matériel (AUHAL), en entrée seulement.
/// AVAudioEngine fabrique un périphérique agrégé entrée + sortie à chaque démarrage, ce qui
/// ajoute du silence au début de chaque dictée.
public final class AudioRecorder: @unchecked Sendable {
    /// Niveau sonore 0…1, appelé sur le fil principal environ 20 fois par seconde.
    public var onLevel: ((Float) -> Void)?
    /// Micro à utiliser (identifiant stable). Nil = l'entrée par défaut du système.
    public var deviceUID: String?

    private let lock = NSLock()
    private var samples: [Float] = []
    private var running = false
    private var startedAt: ContinuousClock.Instant?
    private var firstSoundAt: ContinuousClock.Instant?

    private var unit: AudioUnit?
    private var configuredDevice: AudioDeviceID = 0
    private var scratch: AVAudioPCMBuffer?
    private var converter: AVAudioConverter?
    private let target = AudioFileLoader.format16k

    public init() {}

    deinit {
        teardown()
    }

    public var isRunning: Bool { running }

    /// Rend le micro au système, quand la dictée est désactivée.
    public func release() {
        stop()
        teardown()
    }

    /// Prépare le micro d'avance sans l'allumer: à l'appui sur la touche, il ne reste
    /// qu'à démarrer le matériel.
    public func prepare() {
        guard !running else { return }
        try? configureIfNeeded()
    }

    public func start() throws {
        guard !running else { return }
        do {
            try startUnit()
        } catch {
            // Unité périmée (micro débranché puis rebranché, service audio de macOS
            // relancé): on la jette et on réessaie une fois avec une unité neuve.
            teardown()
            try startUnit()
        }
    }

    private func startUnit() throws {
        try configureIfNeeded()
        guard let unit else { throw TranscriptionError.audioConversionFailed }
        lock.withLock {
            samples.removeAll(keepingCapacity: true)
            startedAt = ContinuousClock.now
            firstSoundAt = nil
        }
        running = true
        let status = AudioOutputUnitStart(unit)
        if status != noErr {
            running = false
            teardown()
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    /// Arrête la capture et rend tout l'audio accumulé.
    @discardableResult
    public func stop() -> [Float] {
        guard running else { return [] }
        running = false
        if let unit { AudioOutputUnitStop(unit) }
        return lock.withLock { samples }
    }

    /// Copie de l'audio accumulé à partir d'un index, sans arrêter la capture.
    public func snapshot(from index: Int = 0) -> [Float] {
        lock.withLock { index < samples.count ? Array(samples[index...]) : [] }
    }

    public var sampleCount: Int {
        lock.withLock { samples.count }
    }

    /// Délai entre la demande de démarrage et le premier son réel (non nul), en secondes.
    /// Tout ce qui est dit pendant ce délai est perdu.
    public var startLatency: TimeInterval? {
        lock.withLock {
            guard let startedAt, let firstSoundAt else { return nil }
            let d = firstSoundAt - startedAt
            return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
        }
    }

    // MARK: - Unité audio

    private func resolvedDevice() -> AudioDeviceID? {
        if let deviceUID, let device = AudioDevices.device(uid: deviceUID) { return device.id }
        return AudioDevices.defaultInput()?.id
    }

    /// (Re)crée l'unité si le micro voulu a changé depuis la dernière configuration.
    private func configureIfNeeded() throws {
        guard let device = resolvedDevice() else { throw TranscriptionError.audioConversionFailed }
        if unit != nil, device == configuredDevice { return }
        teardown()

        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &description) else {
            throw TranscriptionError.audioConversionFailed
        }
        var created: AudioUnit?
        try check(AudioComponentInstanceNew(component, &created))
        guard let unit = created else { throw TranscriptionError.audioConversionFailed }

        do {
            var on: UInt32 = 1
            var off: UInt32 = 0
            let flagSize = UInt32(MemoryLayout<UInt32>.size)
            try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &on, flagSize))
            try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &off, flagSize))
            var deviceID = device
            try check(AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                &deviceID, UInt32(MemoryLayout<AudioDeviceID>.size)))

            // Format du matériel, puis format client: même cadence, Float32 non entrelacé.
            var hardware = AudioStreamBasicDescription()
            var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            try check(AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &hardware, &formatSize))
            guard hardware.mSampleRate > 0, hardware.mChannelsPerFrame > 0,
                  let format = AVAudioFormat(
                      commonFormat: .pcmFormatFloat32, sampleRate: hardware.mSampleRate,
                      channels: hardware.mChannelsPerFrame, interleaved: false)
            else { throw TranscriptionError.audioConversionFailed }
            var client = format.streamDescription.pointee
            try check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &client, formatSize))

            var callback = AURenderCallbackStruct(
                inputProc: recorderInputCallback,
                inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
            try check(AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
                &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)))
            try check(AudioUnitInitialize(unit))

            scratch = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192)
            converter = AVAudioConverter(from: format, to: target)
            self.unit = unit
            configuredDevice = device
        } catch {
            AudioComponentInstanceDispose(unit)
            throw error
        }
    }

    private func teardown() {
        guard let unit else { return }
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
        self.unit = nil
        configuredDevice = 0
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    /// Appelé par le matériel quand de l'audio est prêt.
    fileprivate func render(
        flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
        timestamp: UnsafePointer<AudioTimeStamp>,
        frames: UInt32
    ) -> OSStatus {
        guard running, let unit, let scratch, frames <= scratch.frameCapacity else { return noErr }
        scratch.frameLength = frames
        let status = AudioUnitRender(unit, flags, timestamp, 1, frames, scratch.mutableAudioBufferList)
        guard status == noErr else { return status }
        consume(scratch)
        return noErr
    }

    private func consume(_ buffer: AVAudioPCMBuffer) {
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
        lock.withLock {
            if firstSoundAt == nil, rms > 0 { firstSoundAt = ContinuousClock.now }
            samples.append(contentsOf: chunk)
        }

        if let onLevel {
            // -50 dB (silence) … -10 dB (voix forte) ramené sur 0…1.
            let decibels = 20 * log10(max(rms, 1e-6))
            let level = min(max((decibels + 50) / 40, 0), 1)
            DispatchQueue.main.async { onLevel(level) }
        }
    }
}

private func recorderInputCallback(
    refCon: UnsafeMutableRawPointer,
    flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    timestamp: UnsafePointer<AudioTimeStamp>,
    bus: UInt32,
    frames: UInt32,
    data: UnsafeMutablePointer<AudioBufferList>?
) -> OSStatus {
    Unmanaged<AudioRecorder>.fromOpaque(refCon).takeUnretainedValue()
        .render(flags: flags, timestamp: timestamp, frames: frames)
}
