// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import Foundation
import Darwin

public enum MIDIExport {
    /// Format 0, one channel, 960 PPQ, fixed 120 BPM timing grid.
    /// This is a time encoding, not an estimate of the recording's tempo.
    /// Pitch bends deliberately omitted in this first version.
    public static func data(notes: [MIDINote]) -> Data {
        struct Event { let tick: UInt32; let off: Bool; let pitch: UInt8; let velocity: UInt8 }
        let events: [Event] = notes.flatMap { note in
            let start = UInt32(max(0, (note.start * 1920).rounded()))
            let end = max(start + 1, UInt32(max(0, (note.end * 1920).rounded())))
            return [Event(tick: start, off: false, pitch: UInt8(note.pitch), velocity: UInt8(note.velocity)),
                    Event(tick: end, off: true, pitch: UInt8(note.pitch), velocity: 0)]
        }.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if $0.off != $1.off { return $0.off }
            return $0.pitch < $1.pitch
        }
        var track = Data([0, 0xFF, 0x51, 3, 0x07, 0xA1, 0x20])
        var last: UInt32 = 0
        for e in events {
            track.append(contentsOf: variableLength(e.tick - last))
            track.append(contentsOf: [e.off ? 0x80 : 0x90, e.pitch, e.velocity])
            last = e.tick
        }
        track.append(contentsOf: [0, 0xFF, 0x2F, 0])
        var result = Data("MThd".utf8)
        result.append(contentsOf: [0, 0, 0, 6, 0, 0, 0, 1, 3, 0xC0])
        result.append(Data("MTrk".utf8))
        let length = UInt32(track.count)
        result.append(contentsOf: [UInt8((length >> 24) & 255), UInt8((length >> 16) & 255),
                                  UInt8((length >> 8) & 255), UInt8(length & 255)])
        result.append(track)
        return result
    }
    private static func variableLength(_ value: UInt32) -> [UInt8] {
        var value = value
        var bytes = [UInt8(value & 127)]
        value >>= 7
        while value > 0 { bytes.insert(UInt8(value & 127) | 128, at: 0); value >>= 7 }
        return bytes
    }
}

public struct MIDIStemTrack: Sendable {
    public let name: String
    public let program: UInt8
    public let notes: [MIDINote]
    public init(name: String, program: UInt8, notes: [MIDINote]) {
        self.name = name; self.program = program; self.notes = notes
    }
}

extension MIDIExport {
    /// Format 1: a shared conductor track plus one named track and distinct
    /// non-drum channel per stem. Source-note events from a tempo file never enter.
    public static func data(tracks: [MIDIStemTrack], tempoMap: TempoMap?, duration: Double) throws -> Data {
        guard !tracks.isEmpty, tracks.count <= 15 else {
            throw PitchLabError.invalidAudio("Export between 1 and 15 pitched stems together; MIDI channel 10 is reserved for percussion.")
        }
        let map = tempoMap ?? .constant
        func tick(beat: Double) throws -> UInt32 {
            let value = (beat * 960).rounded()
            guard value.isFinite, value >= 0, value <= 0x0FFFFFFE else {
                throw PitchLabError.invalidAudio("MIDI timing is outside the supported range.")
            }
            return UInt32(value)
        }
        struct Event { let tick: UInt32; let priority: Int; let order: Int; let bytes: [UInt8] }
        func encode(_ events: [Event], ending: UInt32) -> Data {
            let events = events.sorted {
                if $0.tick != $1.tick { return $0.tick < $1.tick }
                if $0.priority != $1.priority { return $0.priority < $1.priority }
                return $0.order < $1.order
            }
            var data = Data(), previous: UInt32 = 0
            for event in events {
                data.append(contentsOf: variableLength(event.tick - previous))
                data.append(contentsOf: event.bytes); previous = event.tick
            }
            data.append(contentsOf: variableLength(max(ending, previous) - previous))
            data.append(contentsOf: [0xFF, 0x2F, 0])
            return data
        }
        func name(_ value: String) -> [UInt8] {
            let bytes = Array(value.utf8)
            return [0xFF, 3] + variableLength(UInt32(bytes.count)) + bytes
        }
        let lastNote = tracks.flatMap(\.notes).map(\.end).max() ?? 0
        let ending = try tick(beat: max(map.endBeat, map.beat(forSeconds: max(duration, lastNote))))
        var conductor = [Event(tick: 0, priority: 0, order: 0, bytes: name("Tempo and meter"))]
        for (index, tempo) in map.tempos.enumerated() {
            let value = tempo.microsecondsPerQuarter
            conductor.append(Event(tick: try tick(beat: tempo.beat), priority: 1, order: index,
                bytes: [0xFF, 0x51, 3, UInt8((value >> 16) & 255), UInt8((value >> 8) & 255), UInt8(value & 255)]))
        }
        for (index, meter) in map.meters.enumerated() {
            conductor.append(Event(tick: try tick(beat: meter.beat), priority: 2, order: index,
                bytes: [0xFF, 0x58, 4, UInt8(meter.numerator), UInt8(meter.denominator.trailingZeroBitCount), 24, 8]))
        }
        var chunks = [encode(conductor, ending: ending)]
        for (index, track) in tracks.enumerated() {
            let channel = UInt8(index < 9 ? index : index + 1)
            var events = [Event(tick: 0, priority: 0, order: 0, bytes: name(track.name)),
                          Event(tick: 0, priority: 1, order: 0, bytes: [0xC0 | channel, track.program & 127])]
            for (order, note) in track.notes.enumerated() {
                guard (0...127).contains(note.pitch), (1...127).contains(note.velocity),
                      note.start >= 0, note.end > note.start else { throw PitchLabError.invalidAudio("An exported MIDI note is invalid.") }
                let start = try tick(beat: map.beat(forSeconds: note.start))
                let end = max(start + 1, try tick(beat: map.beat(forSeconds: note.end)))
                events.append(Event(tick: start, priority: 3, order: order, bytes: [0x90 | channel, UInt8(note.pitch), UInt8(note.velocity)]))
                events.append(Event(tick: end, priority: 2, order: order, bytes: [0x80 | channel, UInt8(note.pitch), 0]))
            }
            chunks.append(encode(events, ending: ending))
        }
        var result = Data("MThd".utf8)
        result.append(contentsOf: [0, 0, 0, 6, 0, 1, UInt8(chunks.count >> 8), UInt8(chunks.count & 255), 3, 0xC0])
        for chunk in chunks {
            result.append(Data("MTrk".utf8)); let n = UInt32(chunk.count)
            result.append(contentsOf: [UInt8((n >> 24) & 255), UInt8((n >> 16) & 255), UInt8((n >> 8) & 255), UInt8(n & 255)])
            result.append(chunk)
        }
        return result
    }
}

extension MIDIExport {
    /// Each stem gets its own MIDI file with the same tempo/meter map and song
    /// duration. The destination must be new; existing user files are never replaced.
    @discardableResult
    public static func writeSeparate(tracks: [MIDIStemTrack], tempoMap: TempoMap?, duration: Double,
                                     to directory: URL) throws -> [URL] {
        guard !tracks.isEmpty else { throw PitchLabError.invalidAudio("No transcribed stems are available to export.") }
        let files = try tracks.enumerated().map { index, track -> (String, Data) in
            let cleaned = track.name.map { character -> Character in
                if character == "/" || character == ":" || character.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) { return "-" }
                return character
            }
            var name = String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
            while name.utf8.count > 180 { name.removeLast() }
            if name.isEmpty { name = "Stem" }
            let filename = String(format: "%02d ", index + 1) + name + ".mid"
            return (filename, try data(tracks: [track], tempoMap: tempoMap, duration: duration))
        }
        let manager = FileManager.default
        // Outside the cleanup block: if creation fails because this folder
        // already exists, never remove or modify that pre-existing directory.
        let created = directory.path.withCString { Darwin.mkdir($0, 0o700) }
        guard created == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: directory.path])
        }
        do {
            var urls: [URL] = []
            for (name, data) in files {
                try Task.checkCancellation()
                let url = directory.appendingPathComponent(name)
                try data.write(to: url, options: .atomic); urls.append(url)
            }
            return urls
        } catch {
            try? manager.removeItem(at: directory)
            throw error
        }
    }
}
