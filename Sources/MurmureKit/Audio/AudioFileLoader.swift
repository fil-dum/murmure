import AVFoundation

/// Conversions entre fichiers audio, tampons et échantillons 16 kHz mono.
public enum AudioFileLoader {
    public static var format16k: AVAudioFormat {
        AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: AudioConstants.sampleRate,
            channels: 1, interleaved: false)!
    }

    /// Lit un fichier audio (wav, m4a, mp3…) et le ramène en 16 kHz mono.
    public static func load(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let source = file.processingFormat
        guard let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(file.length))
        else { throw TranscriptionError.audioConversionFailed }
        try file.read(into: input)
        let output = try convert(input, to: format16k)
        return samples(of: output)
    }

    /// Écrit des échantillons 16 kHz mono dans un fichier WAV.
    public static func write(_ samples: [Float], to url: URL) throws {
        let buffer = try buffer(from: samples, convertedTo: nil)
        let file = try AVAudioFile(
            forWriting: url, settings: format16k.settings,
            commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }

    /// Tampon PCM à partir d'échantillons 16 kHz, converti au format demandé s'il y en a un.
    public static func buffer(from samples: [Float], convertedTo target: AVAudioFormat?) throws -> AVAudioPCMBuffer {
        let format = format16k
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(samples.count, 1)))
        else { throw TranscriptionError.audioConversionFailed }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress, let channel = buffer.floatChannelData?[0] {
                channel.update(from: base, count: samples.count)
            }
        }
        guard let target, target != format else { return buffer }
        return try convert(buffer, to: target)
    }

    public static func samples(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard let channel = buffer.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    public static func convert(_ input: AVAudioPCMBuffer, to target: AVAudioFormat) throws -> AVAudioPCMBuffer {
        if input.format == target { return input }
        guard let converter = AVAudioConverter(from: input.format, to: target) else {
            throw TranscriptionError.audioConversionFailed
        }
        let ratio = target.sampleRate / input.format.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
            throw TranscriptionError.audioConversionFailed
        }
        var fed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
            if fed {
                outStatus.pointee = .endOfStream
                return nil
            }
            fed = true
            outStatus.pointee = .haveData
            return input
        }
        if status == .error || conversionError != nil {
            throw conversionError ?? TranscriptionError.audioConversionFailed
        }
        return output
    }
}
