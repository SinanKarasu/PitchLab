// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import AudioToolbox
import Foundation
import XCTest
@testable import PitchLabCore

final class StemSetTests: XCTestCase {
    func testTempoConversionsAndMultiTrackMIDI() throws {
        let map = try TempoMap(tempos: [TempoEvent(beat: 0, microsecondsPerQuarter: 500_000),
                                       TempoEvent(beat: 4, microsecondsPerQuarter: 1_000_000)],
                               meters: [MeterEvent(beat: 0, numerator: 3, denominator: 4)], endBeat: 10,
                               ignoredNoteCount: 1)
        XCTAssertEqual(map.seconds(forBeat: 6), 4)
        XCTAssertEqual(map.beat(forSeconds: 4), 6)
        XCTAssertEqual(map.position(at: 3), "Bar 2 · beat 3.00")
        for time in stride(from: 0.0, to: 10, by: 0.137) {
            XCTAssertEqual(map.seconds(forBeat: map.beat(forSeconds: time)), time, accuracy: 1e-9)
        }
        let a = MIDINote(id: 0, pitch: 60, start: 1.5, end: 3.25, velocity: 80)
        let b = MIDINote(id: 1, pitch: 64, start: 3.5, end: 4.75, velocity: 100)
        let midi = try MIDIExport.data(tracks: [MIDIStemTrack(name: "Bass", program: 32, notes: [a]),
                                               MIDIStemTrack(name: "Piano", program: 0, notes: [b])],
                                       tempoMap: map, duration: 8)
        let reread = try TempoMap.parse(midi)
        XCTAssertEqual(reread.tempos, map.tempos)
        XCTAssertEqual(reread.meters, map.meters)
        XCTAssertEqual(reread.ignoredNoteCount, 2, "Source dummy note must not be copied")
        XCTAssertEqual(reread.duration, 8, accuracy: 0.001)
        XCTAssertEqual(Array(midi[10..<12]), [0, 3]) // conductor + two stems
        var optionalSequence: MusicSequence?
        XCTAssertEqual(NewMusicSequence(&optionalSequence), noErr)
        let sequence = try XCTUnwrap(optionalSequence)
        defer { DisposeMusicSequence(sequence) }
        XCTAssertEqual(MusicSequenceFileLoadData(sequence, midi as CFData, .midiType, []), noErr)
        var trackCount: UInt32 = 0
        MusicSequenceGetTrackCount(sequence, &trackCount)
        var decoded: [(Double, Double, MIDINoteMessage)] = []
        for index in 0..<trackCount {
            var optionalTrack: MusicTrack?; MusicSequenceGetIndTrack(sequence, index, &optionalTrack)
            guard let track = optionalTrack else { continue }
            var optionalIterator: MusicEventIterator?; NewMusicEventIterator(track, &optionalIterator)
            let iterator = try XCTUnwrap(optionalIterator)
            defer { DisposeMusicEventIterator(iterator) }
            var has = DarwinBoolean(false); MusicEventIteratorHasCurrentEvent(iterator, &has)
            while has.boolValue {
                var stamp: MusicTimeStamp = 0, type: MusicEventType = 0, size: UInt32 = 0
                var pointer: UnsafeRawPointer?
                MusicEventIteratorGetEventInfo(iterator, &stamp, &type, &pointer, &size)
                if type == kMusicEventType_MIDINoteMessage, let pointer {
                    let note = pointer.load(as: MIDINoteMessage.self)
                    var start = 0.0, end = 0.0
                    MusicSequenceGetSecondsForBeats(sequence, stamp, &start)
                    MusicSequenceGetSecondsForBeats(sequence, stamp + Double(note.duration), &end)
                    decoded.append((start, end, note))
                }
                MusicEventIteratorNextEvent(iterator); MusicEventIteratorHasCurrentEvent(iterator, &has)
            }
        }
        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(Set(decoded.map { $0.2.channel }), [0, 1])
        for note in [a, b] {
            let item = try XCTUnwrap(decoded.first { Int($0.2.note) == note.pitch })
            XCTAssertEqual(item.0, note.start, accuracy: 0.002)
            XCTAssertEqual(item.1, note.end, accuracy: 0.002)
        }
    }
    func testFolderImportClassificationAndFailureCleanup() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let source = root.appendingPathComponent("Song")
        try manager.createDirectory(at: source, withIntermediateDirectories: true)
        try PitchLabCoreTests.writeFixture(url: source.appendingPathComponent("Song (Bass).wav"), silent: false)
        try PitchLabCoreTests.writeFixture(url: source.appendingPathComponent("Song (Kick).wav"), silent: true)
        let timing = MIDIExport.data(notes: [MIDINote(id: 0, pitch: 62, start: 0, end: 0.25, velocity: 80)])
        try timing.write(to: source.appendingPathComponent("TempoMap.mid"))
        let session = try StemSet.importFolder(source, to: root.appendingPathComponent("Owned"))
        XCTAssertEqual(session.tracks.count, 2)
        XCTAssertEqual(session.tracks.map(\.name).sorted(), ["Bass", "Kick"])
        XCTAssertEqual(session.tracks.first { $0.name == "Bass" }?.instrument, .bass)
        XCTAssertEqual(session.tracks.first { $0.name == "Kick" }?.instrument, .percussion)
        XCTAssertEqual(session.tempoMap?.ignoredNoteCount, 1)
        XCTAssertEqual(session.tracks[0].duration, 4, accuracy: 0.001)
        XCTAssertFalse(session.warnings.isEmpty, "A short tempo map should warn")
        XCTAssertEqual(try Data(contentsOf: session.tracks[0].url), try Data(contentsOf: source.appendingPathComponent(session.tracks[0].url.lastPathComponent)))
        // One invalid stem fails the import atomically, preserving all originals.
        try Data("broken".utf8).write(to: source.appendingPathComponent("Broken.wav"))
        let failed = root.appendingPathComponent("Failed")
        XCTAssertThrowsError(try StemSet.importFolder(source, to: failed))
        XCTAssertFalse(manager.fileExists(atPath: failed.path))
        XCTAssertTrue(manager.fileExists(atPath: source.appendingPathComponent("Song (Bass).wav").path))
    }
    func testSeparateFilesPreserveTimingAndDoNotOverwrite() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let map = try TempoMap(tempos: [TempoEvent(beat: 0, microsecondsPerQuarter: 700_000),
                                       TempoEvent(beat: 3, microsecondsPerQuarter: 900_000)],
                               meters: [MeterEvent(beat: 0, numerator: 3, denominator: 4)], endBeat: 12)
        let note = MIDINote(id: 0, pitch: 60, start: 1, end: 3, velocity: 90)
        let tracks = [MIDIStemTrack(name: "../Bass", program: 32, notes: [note]),
                      MIDIStemTrack(name: "../Bass", program: 0, notes: [])]
        let folder = parent.appendingPathComponent("MIDI")
        let urls = try MIDIExport.writeSeparate(tracks: tracks, tempoMap: map, duration: 10, to: folder)
        XCTAssertEqual(urls.count, 2)
        XCTAssertNotEqual(urls[0].lastPathComponent, urls[1].lastPathComponent)
        for (index, url) in urls.enumerated() {
            XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL.path, folder.standardizedFileURL.path)
            let data = try Data(contentsOf: url)
            let timing = try TempoMap.parse(data)
            XCTAssertEqual(timing.tempos, map.tempos)
            XCTAssertEqual(timing.meters, map.meters)
            XCTAssertEqual(timing.ignoredNoteCount, index == 0 ? 1 : 0)
            XCTAssertEqual(Array(data[10..<12]), [0, 2]) // conductor + one stem
        }
        let originals = try urls.map { try Data(contentsOf: $0) }
        XCTAssertThrowsError(try MIDIExport.writeSeparate(tracks: tracks, tempoMap: map, duration: 10, to: folder))
        XCTAssertEqual(try urls.map { try Data(contentsOf: $0) }, originals)
    }
    func testMalformedMIDIAndExportLimits() throws {
        let valid = MIDIExport.data(notes: [])
        for count in [0, 4, 13, valid.count - 1] {
            XCTAssertThrowsError(try TempoMap.parse(Data(valid.prefix(count))))
        }
        var smpte = valid; smpte[12] = 0xE7
        XCTAssertThrowsError(try TempoMap.parse(smpte))
        let tracks = (0..<16).map { MIDIStemTrack(name: "\($0)", program: 0, notes: []) }
        XCTAssertThrowsError(try MIDIExport.data(tracks: tracks, tempoMap: nil, duration: 4))
        XCTAssertThrowsError(try TempoMap(tempos: [TempoEvent(beat: 0, microsecondsPerQuarter: 0)], meters: [], endBeat: 0))
    }
    func testProvidedLogicExportWhenAvailable() throws {
        guard let path = ProcessInfo.processInfo.environment["PITCHLAB_LOGIC_FIXTURE"] else {
            throw XCTSkip("Set PITCHLAB_LOGIC_FIXTURE to the November 27 Logic tempo-map export")
        }
        let url = URL(fileURLWithPath: path)
        let map = try TempoMap.read(url: url)
        XCTAssertEqual(map.tempos.count, 84)
        XCTAssertEqual(map.meters.first?.numerator, 3)
        XCTAssertEqual(map.meters.first?.denominator, 4)
        XCTAssertEqual(map.ignoredNoteCount, 1)
        XCTAssertEqual(map.duration, 376.241685, accuracy: 0.00001)
        // Re-export a synthetic note near the end to exercise accumulated drift.
        let data = try MIDIExport.data(tracks: [MIDIStemTrack(name: "Test", program: 0,
            notes: [MIDINote(id: 0, pitch: 69, start: 370, end: 375, velocity: 90)])], tempoMap: map, duration: 376.253333)
        let roundtrip = try TempoMap.parse(data)
        XCTAssertEqual(roundtrip.tempos, map.tempos)
        XCTAssertEqual(roundtrip.meters, map.meters)
        XCTAssertEqual(roundtrip.ignoredNoteCount, 1)
        XCTAssertEqual(roundtrip.duration, 376.253333, accuracy: 0.002)
    }
}
