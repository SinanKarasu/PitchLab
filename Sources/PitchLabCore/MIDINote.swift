// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import Foundation

public struct MIDINote: Identifiable, Codable, Sendable, Equatable {
    public var id: Int
    public var pitch: Int
    public var start: Double
    public var end: Double
    public var velocity: Int
    public var duration: Double { end - start }
    public var name: String { Self.name(for: pitch) }
    public static func name(for pitch: Int) -> String {
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        return names[((pitch % 12) + 12) % 12] + String(pitch / 12 - 1)
    }
    public init(id: Int, pitch: Int, start: Double, end: Double, velocity: Int) {
        self.id = id; self.pitch = pitch; self.start = start; self.end = end; self.velocity = velocity
    }

    /// Normalize for a single-channel SMF: prevent one note-off cutting off a
    /// simultaneous voice of the same pitch. Statistics use these exact notes.
    public static func normalized(_ notes: [MIDINote], duration: Double) -> [MIDINote] {
        var groups: [Int: [MIDINote]] = [:]
        for var note in notes where note.start.isFinite && note.end.isFinite && (0...127).contains(note.pitch) {
            note.start = max(0, note.start); note.end = min(duration, note.end)
            note.velocity = max(1, min(127, note.velocity))
            guard note.end > note.start else { continue }
            groups[note.pitch, default: []].append(note)
        }
        var result: [MIDINote] = []
        for values in groups.values {
            var merged: [MIDINote] = []
            for note in values.sorted(by: { $0.start < $1.start }) {
                if let last = merged.last, note.start < last.end {
                    merged[merged.count - 1].end = max(last.end, note.end)
                    merged[merged.count - 1].velocity = max(last.velocity, note.velocity)
                } else { merged.append(note) }
            }
            result += merged
        }
        return result.sorted { $0.start == $1.start ? $0.pitch < $1.pitch : $0.start < $1.start }
            .enumerated().map { index, note in
                var note = note; note.id = index; return note
            }
    }
}

public struct MIDIStatistics: Sendable {
    public let noteCount: Int
    public let uniquePitches: Int
    public let lowestPitch: Int?
    public let highestPitch: Int?
    public let meanVelocity: Double
    public let meanDuration: Double
    public let medianDuration: Double
    public let maximumPolyphony: Int
    public let notesPerMinute: Double
    public let activeFraction: Double
    public let pitchCounts: [Int: Int]
    public let firstOnset: Double?
    public let lastRelease: Double?

    public init(notes: [MIDINote], audioDuration: Double) {
        noteCount = notes.count
        pitchCounts = Dictionary(grouping: notes, by: \.pitch).mapValues(\.count)
        uniquePitches = pitchCounts.count
        lowestPitch = pitchCounts.keys.min(); highestPitch = pitchCounts.keys.max()
        meanVelocity = notes.isEmpty ? 0 : Double(notes.reduce(0) { $0 + $1.velocity }) / Double(notes.count)
        let durations = notes.map(\.duration).sorted()
        meanDuration = durations.isEmpty ? 0 : durations.reduce(0, +) / Double(durations.count)
        if durations.isEmpty { medianDuration = 0 }
        else if durations.count % 2 == 0 {
            medianDuration = (durations[durations.count / 2 - 1] + durations[durations.count / 2]) / 2
        } else { medianDuration = durations[durations.count / 2] }
        notesPerMinute = audioDuration > 0 ? Double(notes.count) * 60 / audioDuration : 0
        firstOnset = notes.map(\.start).min(); lastRelease = notes.map(\.end).max()
        var boundaries: [(Double, Int)] = []
        for note in notes { boundaries.append((note.start, 1)); boundaries.append((note.end, -1)) }
        boundaries.sort { lhs, rhs in
            if lhs.0 == rhs.0 { return lhs.1 < rhs.1 }
            return lhs.0 < rhs.0
        }
        var active = 0, peak = 0
        var previous = 0.0, coverage = 0.0
        for (time, change) in boundaries {
            if active > 0 { coverage += max(0, min(time, audioDuration) - max(0, previous)) }
            active += change; peak = max(peak, active); previous = time
        }
        maximumPolyphony = peak
        activeFraction = audioDuration > 0 ? min(1, coverage / audioDuration) : 0
    }
}
