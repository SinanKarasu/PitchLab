// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import Foundation

public struct TempoEvent: Sendable, Equatable {
    public let beat: Double // quarter-note beats, independent of meter
    public let microsecondsPerQuarter: Int
    public var bpm: Double { 60_000_000 / Double(microsecondsPerQuarter) }
    public init(beat: Double, microsecondsPerQuarter: Int) {
        self.beat = beat; self.microsecondsPerQuarter = microsecondsPerQuarter
    }
}
public struct MeterEvent: Sendable, Equatable {
    public let beat: Double
    public let numerator: Int
    public let denominator: Int
    public init(beat: Double, numerator: Int, denominator: Int) {
        self.beat = beat; self.numerator = numerator; self.denominator = denominator
    }
}

public struct TempoMap: Sendable {
    public let tempos: [TempoEvent]
    public let meters: [MeterEvent]
    public let endBeat: Double
    public let ignoredNoteCount: Int
    private let segmentSeconds: [Double]
    public var duration: Double { seconds(forBeat: endBeat) }
    public static let constant = try! TempoMap(tempos: [], meters: [], endBeat: 0)

    public init(tempos: [TempoEvent], meters: [MeterEvent], endBeat: Double, ignoredNoteCount: Int = 0) throws {
        guard endBeat.isFinite, endBeat >= 0,
              tempos.allSatisfy({ $0.beat.isFinite && $0.beat >= 0 && (1...0xFFFFFF).contains($0.microsecondsPerQuarter) }),
              meters.allSatisfy({ $0.beat.isFinite && $0.beat >= 0 && (1...255).contains($0.numerator)
                  && $0.denominator > 0 && $0.denominator <= 128 && $0.denominator.nonzeroBitCount == 1 }) else {
            throw PitchLabError.invalidAudio("Invalid MIDI tempo or time signature.")
        }
        var ts = tempos.enumerated().sorted { $0.element.beat == $1.element.beat ? $0.offset < $1.offset : $0.element.beat < $1.element.beat }.map(\.element)
        var ms = meters.enumerated().sorted { $0.element.beat == $1.element.beat ? $0.offset < $1.offset : $0.element.beat < $1.element.beat }.map(\.element)
        if ts.first?.beat != 0 { ts.insert(TempoEvent(beat: 0, microsecondsPerQuarter: 500_000), at: 0) }
        if ms.first?.beat != 0 { ms.insert(MeterEvent(beat: 0, numerator: 4, denominator: 4), at: 0) }
        var seconds = [0.0]
        for index in 1..<ts.count {
            seconds.append(seconds[index - 1] + (ts[index].beat - ts[index - 1].beat) * Double(ts[index - 1].microsecondsPerQuarter) / 1_000_000)
        }
        self.tempos = ts; self.meters = ms; self.endBeat = endBeat
        self.ignoredNoteCount = ignoredNoteCount; segmentSeconds = seconds
    }
    public func seconds(forBeat beat: Double) -> Double {
        let beat = max(0, beat)
        let i = tempos.lastIndex { $0.beat <= beat } ?? 0
        return segmentSeconds[i] + (beat - tempos[i].beat) * Double(tempos[i].microsecondsPerQuarter) / 1_000_000
    }
    public func beat(forSeconds seconds: Double) -> Double {
        let seconds = max(0, seconds)
        let i = segmentSeconds.lastIndex { $0 <= seconds } ?? 0
        return tempos[i].beat + (seconds - segmentSeconds[i]) * 1_000_000 / Double(tempos[i].microsecondsPerQuarter)
    }
    public func position(at seconds: Double) -> String {
        let beat = beat(forSeconds: seconds)
        var bar = 1
        var meter = meters[0]
        for next in meters.dropFirst() where next.beat <= beat {
            let length = Double(meter.numerator) * 4 / Double(meter.denominator)
            bar += Int(ceil(max(0, next.beat - meter.beat) / length - 1e-9))
            meter = next
        }
        let beatUnit = 4 / Double(meter.denominator)
        let offset = max(0, (beat - meter.beat) / beatUnit)
        bar += Int(floor(offset / Double(meter.numerator)))
        let within = offset.truncatingRemainder(dividingBy: Double(meter.numerator)) + 1
        return String(format: "Bar %d · beat %.2f", bar, within)
    }

    public static func read(url: URL) throws -> TempoMap {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 16_777_216 else { throw PitchLabError.invalidAudio("The tempo MIDI file is too large.") }
        return try parse(Data(contentsOf: url))
    }
    public static func parse(_ data: Data) throws -> TempoMap {
        var reader = MIDIReader(data)
        guard try reader.bytes(4) == Array("MThd".utf8) else { throw MIDIReader.invalid }
        let length = try reader.integer(4)
        guard length >= 6 else { throw MIDIReader.invalid }
        let format = try reader.integer(2), tracks = try reader.integer(2), division = try reader.integer(2)
        guard format <= 1, tracks > 0, tracks <= 1024, division > 0, division & 0x8000 == 0 else {
            throw PitchLabError.invalidAudio("Use a format 0 or 1 MIDI file with quarter-note timing (not SMPTE or format 2).")
        }
        _ = try reader.bytes(length - 6)
        var tempos: [TempoEvent] = [], meters: [MeterEvent] = []
        var lastTick = 0, notes = 0
        for _ in 0..<tracks {
            guard try reader.bytes(4) == Array("MTrk".utf8) else { throw MIDIReader.invalid }
            let size = try reader.integer(4)
            var track = MIDIReader(Data(try reader.bytes(size)))
            var tick = 0, running: UInt8?
            while !track.isAtEnd {
                tick += try track.vlq()
                guard tick <= 0x7FFFFFFF else { throw MIDIReader.invalid }
                let first = try track.peek()
                let status: UInt8
                if first >= 128 { status = try track.byte() }
                else if let running { status = running }
                else { throw MIDIReader.invalid }
                if status == 0xFF {
                    let type = try track.byte(), count = try track.vlq()
                    let value = try track.bytes(count)
                    let beat = Double(tick) / Double(division)
                    if type == 0x51 {
                        guard value.count == 3 else { throw MIDIReader.invalid }
                        tempos.append(TempoEvent(beat: beat, microsecondsPerQuarter: value.reduce(0) { $0 * 256 + Int($1) }))
                    } else if type == 0x58 {
                        guard value.count == 4, value[1] <= 7 else { throw MIDIReader.invalid }
                        meters.append(MeterEvent(beat: beat, numerator: Int(value[0]), denominator: 1 << value[1]))
                    } else if type == 0x2F {
                        guard value.isEmpty else { throw MIDIReader.invalid }
                        break
                    }
                } else if status == 0xF0 || status == 0xF7 {
                    let count = try track.vlq(); _ = try track.bytes(count); running = nil
                } else if (0x80...0xEF).contains(status) {
                    running = status
                    let size = (status & 0xF0 == 0xC0 || status & 0xF0 == 0xD0) ? 1 : 2
                    let value = try track.bytes(size)
                    guard value.allSatisfy({ $0 < 128 }) else { throw MIDIReader.invalid }
                    if status & 0xF0 == 0x90 && value[1] > 0 { notes += 1 }
                } else { throw MIDIReader.invalid }
            }
            lastTick = max(lastTick, tick)
        }
        return try TempoMap(tempos: tempos, meters: meters, endBeat: Double(lastTick) / Double(division), ignoredNoteCount: notes)
    }
}

private struct MIDIReader {
    private let data: [UInt8]
    private var offset = 0
    init(_ data: Data) { self.data = Array(data) }
    var isAtEnd: Bool { offset == data.count }
    static var invalid: PitchLabError { .invalidAudio("The MIDI tempo file is malformed or truncated.") }
    mutating func bytes(_ count: Int) throws -> [UInt8] {
        guard count >= 0, count <= data.count - offset else { throw Self.invalid }
        defer { offset += count }
        return Array(data[offset..<(offset + count)])
    }
    func peek() throws -> UInt8 { guard offset < data.count else { throw Self.invalid }; return data[offset] }
    mutating func byte() throws -> UInt8 { let result = try peek(); offset += 1; return result }
    mutating func integer(_ count: Int) throws -> Int { try bytes(count).reduce(0) { $0 * 256 + Int($1) } }
    mutating func vlq() throws -> Int {
        var value = 0
        for _ in 0..<4 {
            let b = try byte(); value = (value << 7) | Int(b & 127)
            if b < 128 { return value }
        }
        throw Self.invalid
    }
}
