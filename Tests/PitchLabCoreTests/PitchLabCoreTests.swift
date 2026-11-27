// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import AVFoundation
import AudioToolbox
import XCTest
@testable import PitchLabCore

final class PitchLabCoreTests: XCTestCase {
    func testStatisticsIncludeOverlapAndSilence() {
        let notes = [MIDINote(id: 0, pitch: 60, start: 1, end: 3, velocity: 80),
                     MIDINote(id: 1, pitch: 64, start: 2, end: 4, velocity: 100),
                     MIDINote(id: 2, pitch: 60, start: 4, end: 5, velocity: 60)]
        let stats = MIDIStatistics(notes: notes, audioDuration: 10)
        XCTAssertEqual(stats.maximumPolyphony, 2)
        XCTAssertEqual(stats.activeFraction, 0.4, accuracy: 0.0001)
        XCTAssertEqual(stats.meanVelocity, 80)
        XCTAssertEqual(stats.medianDuration, 2)
        XCTAssertEqual(stats.uniquePitches, 2)
        XCTAssertEqual(stats.notesPerMinute, 18)
        XCTAssertEqual(stats.pitchCounts[60], 2)
        XCTAssertEqual(MIDINote.name(for: 60), "C4")
        XCTAssertEqual(MIDIStatistics(notes: [], audioDuration: 0).noteCount, 0)
    }
    func testSMFRoundTripInAppleSequencer() throws {
        let notes = [MIDINote(id: 0, pitch: 60, start: 0.25, end: 1.25, velocity: 100),
                     MIDINote(id: 1, pitch: 64, start: 0.5, end: 1, velocity: 70)]
        let data = MIDIExport.data(notes: notes)
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "MThd")
        var optionalSequence: MusicSequence?
        XCTAssertEqual(NewMusicSequence(&optionalSequence), noErr)
        let sequence = try XCTUnwrap(optionalSequence)
        defer { DisposeMusicSequence(sequence) }
        XCTAssertEqual(MusicSequenceFileLoadData(sequence, data as CFData, .midiType, []), noErr)
        var trackCount: UInt32 = 0
        MusicSequenceGetTrackCount(sequence, &trackCount)
        var decoded: [(Double, MIDINoteMessage)] = []
        for index in 0..<trackCount {
            var optionalTrack: MusicTrack?
            MusicSequenceGetIndTrack(sequence, index, &optionalTrack)
            guard let track = optionalTrack else { continue }
            var optionalIterator: MusicEventIterator?
            NewMusicEventIterator(track, &optionalIterator)
            let iterator = try XCTUnwrap(optionalIterator)
            defer { DisposeMusicEventIterator(iterator) }
            var has = DarwinBoolean(false)
            MusicEventIteratorHasCurrentEvent(iterator, &has)
            while has.boolValue {
                var stamp = MusicTimeStamp(0), type = MusicEventType(0), size: UInt32 = 0
                var pointer: UnsafeRawPointer?
                MusicEventIteratorGetEventInfo(iterator, &stamp, &type, &pointer, &size)
                if type == kMusicEventType_MIDINoteMessage, let pointer {
                    decoded.append((stamp / 2, pointer.load(as: MIDINoteMessage.self)))
                }
                MusicEventIteratorNextEvent(iterator)
                MusicEventIteratorHasCurrentEvent(iterator, &has)
            }
        }
        XCTAssertEqual(decoded.count, notes.count)
        for note in notes {
            let item = try XCTUnwrap(decoded.first { Int($0.1.note) == note.pitch })
            XCTAssertEqual(item.0, note.start, accuracy: 1.0 / 1920)
            XCTAssertEqual(Double(item.1.duration) / 2, note.duration, accuracy: 1.0 / 1920)
            XCTAssertEqual(Int(item.1.velocity), note.velocity)
        }
        XCTAssertFalse(MIDIExport.data(notes: []).isEmpty)
    }
    func testNormalizationAndOverview() {
        let notes = [MIDINote(id: 0, pitch: 60, start: -1, end: 2, velocity: 0),
                     MIDINote(id: 1, pitch: 60, start: 1, end: 4, velocity: 100)]
        let normalized = MIDINote.normalized(notes, duration: 3)
        XCTAssertEqual(normalized.count, 1)
        XCTAssertEqual(normalized[0].start, 0)
        XCTAssertEqual(normalized[0].end, 3)
        XCTAssertEqual(normalized[0].velocity, 100)
        let bins = AudioAsset.makeOverview(samples: [0.1, -0.9, 0.8, -0.2], bins: 2)
        XCTAssertEqual(bins.count, 2)
        XCTAssertEqual(bins[0].minimum, -0.9)
        XCTAssertEqual(bins[1].maximum, 0.8)
    }
    func testCoreMLTranscribesKnownToneAndSilence() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try Self.writeFixture(url: url, silent: false)
        let asset = try AudioAsset.load(url: url)
        XCTAssertEqual(asset.sourceChannels, 2)
        XCTAssertEqual(asset.sourceSampleRate, 44100)
        XCTAssertEqual(asset.duration, 4, accuracy: 0.001)
        XCTAssertEqual(Double(asset.samples.count) / 22050, 4, accuracy: 0.01)
        let result = try Transcriber.transcribe(asset: asset, settings: .init())
        XCTAssertTrue(result.notes.contains { $0.pitch == 69 }, "A4 should be detected: \(result.notes)")
        XCTAssertTrue(result.notes.allSatisfy { $0.start >= 0 && $0.end <= asset.duration && $0.duration > 0 })
        XCTAssertEqual(result.statistics.noteCount, result.notes.count)
        XCTAssertGreaterThan(result.midi.count, 26)
        try Self.writeFixture(url: url, silent: true)
        let silent = try AudioAsset.load(url: url)
        XCTAssertTrue(silent.samples.allSatisfy { $0 == 0 }, "Decoded silence must remain zero")
        let empty = try Transcriber.transcribe(asset: silent, settings: .init())
        XCTAssertTrue(empty.notes.isEmpty)
    }
    func testVeryShortAudioDoesNotCrash() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 100)!
        buffer.frameLength = 100
        for i in 0..<100 { buffer.floatChannelData![0][i] = Float(sin(Double(i) * 0.3) * 0.1) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        let asset = try AudioAsset.load(url: url)
        XCTAssertTrue(try Transcriber.transcribe(asset: asset, settings: .init()).notes.isEmpty)
    }
    static func writeFixture(url: URL, silent: Bool) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let frames = 44100 * 4
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(frames))!
        buffer.frameLength = UInt32(frames)
        for i in 0..<frames {
            let t = Double(i) / 44100
            let envelope = max(0, min(1, (t - 0.4) * 50, (3.5 - t) * 50))
            let tone = 0.45 * sin(2 * .pi * 440 * t) + 0.12 * sin(2 * .pi * 880 * t)
            let sample = silent ? Float(0) : Float(envelope * tone)
            buffer.floatChannelData![0][i] = sample
            buffer.floatChannelData![1][i] = sample * 0.8
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }
}
