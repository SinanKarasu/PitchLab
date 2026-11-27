// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import AVFoundation
import Foundation

public enum StemInstrument: String, CaseIterable, Codable, Sendable {
    case piano = "Piano", electricPiano = "Electric piano", guitar = "Guitar", bass = "Bass"
    case voice = "Voice", strings = "Strings", other = "Other pitched", percussion = "Percussion"
    public var program: UInt8? {
        switch self {
        case .piano, .other: return 0
        case .electricPiano: return 4
        case .guitar: return 24
        case .bass: return 32
        case .voice: return 53
        case .strings: return 48
        case .percussion: return nil
        }
    }
    static func guess(_ name: String) -> StemInstrument {
        let name = name.lowercased()
        if ["drum", "cymbal", "hi-hat", "hihat", "kick", "snare", "toms", "percussion"].contains(where: name.contains) { return .percussion }
        if name.contains("bass") { return .bass }
        if name.contains("guitar") { return .guitar }
        if name.contains("piano") { return .piano }
        if name.contains("vocal") || name.contains("voice") { return .voice }
        if name.contains("string") { return .strings }
        return .other
    }
}
public struct StemTrack: Identifiable, Sendable {
    public let id: UUID
    public let url: URL
    public let name: String
    public let duration: Double
    public let sampleRate: Double
    public let channels: Int
    public var instrument: StemInstrument
    public var transcription: Transcription?
    public init(url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        id = UUID(); self.url = url
        let title = url.deletingPathExtension().lastPathComponent
        if title.hasSuffix(")"), let opening = title.range(of: " (", options: .backwards) {
            name = String(title[opening.upperBound..<title.index(before: title.endIndex)])
        } else { name = title }
        duration = Double(file.length) / file.processingFormat.sampleRate
        sampleRate = file.processingFormat.sampleRate; channels = Int(file.processingFormat.channelCount)
        guard duration > 0, duration <= AudioAsset.maximumDuration else {
            throw PitchLabError.invalidAudio("\(url.lastPathComponent): choose audio of 10 minutes or less, with at least one sample.")
        }
        instrument = StemInstrument.guess(name)
    }
}
public struct StemSet: Sendable {
    public let name: String
    public let directory: URL
    public var tracks: [StemTrack]
    public let tempoMap: TempoMap?
    public let timingFilename: String?
    public let warnings: [String]
    public static let audioExtensions: Set<String> = ["wav", "aiff", "aif", "caf", "m4a", "mp3", "aac", "flac"]

    /// Direct children only. A successful import owns copies of every supported
    /// audio file; failure removes only the newly created destination.
    public static func importFolder(_ source: URL, to destination: URL,
                                    progress: @Sendable (Double) -> Void = { _ in }) throws -> StemSet {
        let entries = try FileManager.default.contentsOfDirectory(at: source,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
        let files = try entries.filter {
            let properties = try $0.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return properties.isRegularFile == true && properties.isSymbolicLink != true
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let audio = files.filter { audioExtensions.contains($0.pathExtension.lowercased()) }
        guard !audio.isEmpty else { throw PitchLabError.invalidAudio("No supported audio files were found directly inside that folder.") }
        guard audio.count <= 64 else { throw PitchLabError.invalidAudio("Import up to 64 stems per folder in this version.") }
        let midis = files.filter { ["mid", "midi"].contains($0.pathExtension.lowercased()) }
        let preferred = midis.filter { $0.deletingPathExtension().lastPathComponent.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "") == "tempomap" }
        let timing: URL?
        if preferred.count == 1 { timing = preferred[0] }
        else if preferred.isEmpty && midis.count == 1 { timing = midis[0] }
        else if midis.isEmpty { timing = nil }
        else { throw PitchLabError.invalidAudio("Several MIDI files could be the tempo map. Keep one timing file named TempoMap.mid in the folder.") }
        let map = try timing.map { try TempoMap.read(url: $0) }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        do {
            var tracks: [StemTrack] = []
            for (index, url) in audio.enumerated() {
                try Task.checkCancellation()
                let copy = destination.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: copy)
                tracks.append(try StemTrack(url: copy))
                progress(Double(index + 1) / Double(audio.count))
            }
            if let timing { try FileManager.default.copyItem(at: timing, to: destination.appendingPathComponent(timing.lastPathComponent)) }
            var warnings: [String] = []
            let durations = tracks.map(\.duration)
            let longest = durations.max() ?? 0, shortest = durations.min() ?? 0
            if longest - shortest > 0.02 { warnings.append("Stem lengths differ. All files are placed at time zero; leading silence is preserved. Check the export start positions in Logic.") }
            if let map, abs(map.duration - longest) > 0.25 {
                warnings.append("The timing file and audio have different lengths. The final tempo continues beyond the MIDI end. Confirm they share the same export start position.")
            }
            return StemSet(name: source.lastPathComponent, directory: destination, tracks: tracks,
                           tempoMap: map, timingFilename: timing?.lastPathComponent, warnings: warnings)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}
