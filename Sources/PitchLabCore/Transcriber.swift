// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import BasicPitch
import CoreML
import Foundation

public struct TranscriptionSettings: Sendable {
    public var onsetThreshold: Float = 0.5
    public var frameThreshold: Float = 0.3
    public var minimumNoteMilliseconds: Float = 127.7
    public init() {}
}

public struct Transcription: Sendable {
    public let notes: [MIDINote]
    public let midi: Data
    public let statistics: MIDIStatistics
    public let settings: TranscriptionSettings
    public let elapsedSeconds: Double
}

public enum Transcriber {
    public static func transcribe(
        asset: AudioAsset, settings: TranscriptionSettings,
        progress: @Sendable (Double) -> Void = { _ in }
    ) throws -> Transcription {
        let start = Date()
        try Task.checkCancellation()
        // An exactly silent signal contains no notes. Avoid numerical noise in
        // Core ML kernels becoming false positives on some OS/runtime versions.
        if asset.samples.allSatisfy({ $0 == 0 }) {
            progress(1)
            return Transcription(notes: [], midi: MIDIExport.data(notes: []),
                                 statistics: MIDIStatistics(notes: [], audioDuration: asset.duration),
                                 settings: settings, elapsedSeconds: Date().timeIntervalSince(start))
        }
        let config = MLModelConfiguration()
        // Spotify's Core ML reference uses CPU for consistency. One serial
        // model instance also bounds memory on iPad and permits cancellation.
        config.computeUnits = .cpuOnly
        let inference = try CoreMLInference(configuration: config)
        let pad = Constants.overlapLen / 2
        let paddedLength = asset.samples.count + pad
        let count = Int(ceil(Double(paddedLength) / Double(Constants.hopSize)))
        var predictions: [WindowPrediction] = []
        predictions.reserveCapacity(count)
        for index in 0..<count {
            try Task.checkCancellation()
            let begin = index * Constants.hopSize
            var window = [Float](repeating: 0, count: Constants.audioNSamples)
            let first = max(begin, pad) - pad
            let last = min(begin + window.count, paddedLength) - pad
            let offset = max(begin, pad) - begin
            if last > first {
                window.replaceSubrange(offset..<(offset + last - first), with: asset.samples[first..<last])
            }
            let prediction = try autoreleasepool { try inference.predict(window: window) }
            predictions.append(prediction)
            progress(Double(index + 1) / Double(count) * 0.9)
        }
        try Task.checkCancellation()
        let output = OutputStitcher.stitch(predictions: predictions, originalLength: asset.samples.count)
        let events: [NoteEvent]
        if output.notes.rows < 3 { events = [] }
        else {
            events = NoteCreation.outputToNotesPolyphonic(
                frames: output.notes, onsets: output.onsets,
                onsetThresh: settings.onsetThreshold, frameThresh: settings.frameThreshold,
                minNoteLen: max(1, Int((Double(settings.minimumNoteMilliseconds) / 1000 * 22050 / 256).rounded()))
            )
        }
        try Task.checkCancellation()
        let times = NoteCreation.modelFramesToTime(nFrames: output.notes.rows + 1)
        let notes = MIDINote.normalized(events.enumerated().map { id, event in
            MIDINote(id: id, pitch: event.midiPitch,
                     start: times[min(event.startFrame, times.count - 1)],
                     end: times[min(event.endFrame, times.count - 1)],
                     velocity: max(1, min(127, Int((event.amplitude * 127).rounded()))))
        }, duration: asset.duration)
        progress(1)
        return Transcription(notes: notes, midi: MIDIExport.data(notes: notes),
                             statistics: MIDIStatistics(notes: notes, audioDuration: asset.duration),
                             settings: settings, elapsedSeconds: Date().timeIntervalSince(start))
    }
}
