// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import AVFoundation
import Foundation

public enum PitchLabError: LocalizedError {
    case invalidAudio(String)
    public var errorDescription: String? {
        switch self { case .invalidAudio(let message): return message }
    }
}

public struct WaveformBin: Sendable {
    public let minimum: Float
    public let maximum: Float
}

public struct AudioAsset: Sendable {
    public let url: URL
    public let name: String
    public let sourceSampleRate: Double
    public let sourceChannels: Int
    public let duration: Double
    /// Analysis waveform: mono PCM at Spotify's required sample rate.
    public let samples: [Float]
    public let overview: [WaveformBin]
    public static let analysisSampleRate = 22_050.0
    // Bounded baseline: limit dense model output memory on iPad.
    public static let maximumDuration = 600.0

    public static func load(url: URL) throws -> AudioAsset {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let source = file.processingFormat
        let duration = Double(file.length) / source.sampleRate
        guard duration.isFinite, duration > 0, source.channelCount > 0 else {
            throw PitchLabError.invalidAudio("This file has no decodable audio samples.")
        }
        guard duration <= maximumDuration else {
            throw PitchLabError.invalidAudio("Choose an audio file of 10 minutes or less for this first version.")
        }
        let target = AVAudioFormat(standardFormatWithSampleRate: analysisSampleRate, channels: 1)!
        guard let converter = AVAudioConverter(from: source, to: target),
              let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: 32_768),
              let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 8_192) else {
            throw PitchLabError.invalidAudio("Couldn't create the audio decoder.")
        }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        var result: [Float] = []
        result.reserveCapacity(Int(ceil(duration * analysisSampleRate)))
        var readError: Error?
        var ended = false
        while !ended {
            try Task.checkCancellation()
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { requested, state in
                do {
                    guard file.framePosition < file.length else {
                        state.pointee = .endOfStream
                        return nil
                    }
                    let remaining = AVAudioFrameCount(min(Int64(input.frameCapacity), file.length - file.framePosition))
                    let count = min(remaining, max(1, requested))
                    try file.read(into: input, frameCount: count)
                    if input.frameLength == 0 {
                        state.pointee = .endOfStream
                        return nil
                    }
                    state.pointee = .haveData
                    return input
                } catch {
                    readError = error
                    state.pointee = .endOfStream
                    return nil
                }
            }
            if let readError { throw readError }
            if status == .error {
                throw conversionError ?? PitchLabError.invalidAudio("Audio conversion failed.")
            }
            if let data = output.floatChannelData?[0] {
                result.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(output.frameLength)))
            }
            ended = status == .endOfStream
            if status == .inputRanDry && output.frameLength == 0 {
                throw PitchLabError.invalidAudio("The audio decoder stopped before reaching the end of the file.")
            }
        }
        guard !result.isEmpty, result.allSatisfy(\.isFinite) else {
            throw PitchLabError.invalidAudio("The decoded audio is empty or contains invalid samples.")
        }
        return AudioAsset(url: url, name: url.lastPathComponent,
                          sourceSampleRate: source.sampleRate, sourceChannels: Int(source.channelCount),
                          duration: duration, samples: result, overview: makeOverview(samples: result))
    }

    public static func makeOverview(samples: [Float], bins: Int = 1800) -> [WaveformBin] {
        guard !samples.isEmpty, bins > 0 else { return [] }
        let size = max(1, Int(ceil(Double(samples.count) / Double(bins))))
        return stride(from: 0, to: samples.count, by: size).map { start in
            let values = samples[start..<min(samples.count, start + size)]
            return WaveformBin(minimum: values.min() ?? 0, maximum: values.max() ?? 0)
        }
    }
}
