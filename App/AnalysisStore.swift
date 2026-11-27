// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import AVFoundation
import Observation
import PitchLabCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class AnalysisStore {
    var asset: AudioAsset?
    var result: Transcription?
    var stemSet: StemSet?
    var selectedStemID: UUID?
    var selectedStem: StemTrack? { stemSet?.tracks.first { $0.id == selectedStemID } }
    var canTranscribe: Bool { selectedStem?.instrument != .percussion }
    var completedStemCount: Int { stemSet?.tracks.filter { $0.transcription != nil && $0.instrument != .percussion }.count ?? 0 }
    var pitchedStemCount: Int { stemSet?.tracks.filter { $0.instrument != .percussion }.count ?? 0 }
    var allStemsReady: Bool { pitchedStemCount > 0 && completedStemCount == pitchedStemCount }
    var settings = TranscriptionSettings()
    var isBusy = false
    var status = "Open an audio file to begin."
    var progress = 0.0
    var error: String?
    var currentTime = 0.0
    var isPlaying = false
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var importDirectory: URL?
    @ObservationIgnored private var operation = UUID()

    func load(_ url: URL) {
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { loadFolder(url); return }
        guard !isBusy else { return }
        player?.stop(); isPlaying = false
        isBusy = true; progress = 0; error = nil
        status = "Reading audio…"
        let id = UUID(); operation = id
        work = Task.detached(priority: .userInitiated) { [weak self] in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var folder: URL?
            do {
                let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                let directory = caches.appendingPathComponent("PitchLab/Imports/" + UUID().uuidString)
                folder = directory
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let copy = directory.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: copy)
                try Task.checkCancellation()
                let asset = try AudioAsset.load(url: copy)
                try Task.checkCancellation()
                await self?.loaded(asset, directory: directory, id: id)
            } catch {
                if let folder { try? FileManager.default.removeItem(at: folder) }
                await self?.failed(error, id: id)
            }
        }
    }

    private func loaded(_ asset: AudioAsset, directory: URL, id: UUID) {
        guard operation == id else { return }
        player = nil
        if let importDirectory { try? FileManager.default.removeItem(at: importDirectory) }
        importDirectory = directory
        self.asset = asset; result = nil; currentTime = 0
        stemSet = nil; selectedStemID = nil
        isBusy = false; work = nil
        status = "Ready to transcribe."
    }

    func loadFolder(_ url: URL) {
        guard !isBusy else { return }
        player?.stop(); isPlaying = false
        isBusy = true; progress = 0; error = nil; status = "Importing stem folder…"
        let id = UUID(); operation = id
        let target = self
        work = Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var directory: URL?
            do {
                let parent = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("PitchLab/Imports")
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                let destination = parent.appendingPathComponent(UUID().uuidString)
                directory = destination
                let session = try StemSet.importFolder(url, to: destination) { value in
                    Task { @MainActor in
                        guard target.operation == id, target.isBusy else { return }
                        target.progress = max(target.progress, value * 0.9)
                    }
                }
                let first = session.tracks.first { $0.instrument != .percussion } ?? session.tracks[0]
                let asset = try AudioAsset.load(url: first.url)
                try Task.checkCancellation()
                await target.folderLoaded(session, asset: asset, selected: first.id, id: id)
            } catch {
                if let directory { try? FileManager.default.removeItem(at: directory) }
                await target.failed(error, id: id)
            }
        }
    }
    private func folderLoaded(_ session: StemSet, asset: AudioAsset, selected: UUID, id: UUID) {
        guard operation == id else { return }
        player = nil
        if let importDirectory { try? FileManager.default.removeItem(at: importDirectory) }
        importDirectory = session.directory
        stemSet = session; selectedStemID = selected
        self.asset = asset; result = nil; currentTime = 0
        isBusy = false; work = nil; progress = 1
        status = "Imported \(session.tracks.count) stems. Choose a stem or convert all pitched stems."
    }
    func selectStem(_ id: UUID) {
        guard !isBusy, (selectedStemID != id || asset == nil), let track = stemSet?.tracks.first(where: { $0.id == id }) else { return }
        player?.stop(); player = nil; isPlaying = false
        asset = nil; result = nil; selectedStemID = id
        isBusy = true; progress = 0; error = nil; status = "Reading \(track.name)…"
        let operationID = UUID(); operation = operationID
        let target = self
        work = Task.detached(priority: .userInitiated) {
            do {
                let value = try AudioAsset.load(url: track.url)
                try Task.checkCancellation()
                await target.stemLoaded(value, trackID: id, id: operationID)
            } catch { await target.failed(error, id: operationID) }
        }
    }
    private func stemLoaded(_ value: AudioAsset, trackID: UUID, id: UUID) {
        guard operation == id else { return }
        asset = value; result = selectedStem?.transcription
        currentTime = min(currentTime, value.duration)
        isBusy = false; work = nil
        status = selectedStem?.instrument == .percussion ? "Percussion stem: playback available; pitched-note transcription is skipped."
            : "Ready to transcribe \(selectedStem?.name ?? value.name)."
    }
    func setInstrument(_ instrument: StemInstrument) {
        guard !isBusy, let index = stemSet?.tracks.firstIndex(where: { $0.id == selectedStemID }) else { return }
        stemSet?.tracks[index].instrument = instrument
    }
    func convert(all: Bool = false) {
        guard let asset, !isBusy else { return }
        if !all && !canTranscribe { return }
        let candidates = stemSet?.tracks.filter { $0.instrument != .percussion && (all || $0.id == selectedStemID) } ?? []
        if stemSet != nil && candidates.isEmpty { return }
        isBusy = true; progress = 0; error = nil
        status = "Transcribing on this device…"
        let settings = settings
        let id = UUID(); operation = id
        let target = self
        let selected = selectedStemID
        work = Task.detached(priority: .userInitiated) {
            do {
                if candidates.isEmpty {
                    let transcription = try Transcriber.transcribe(asset: asset, settings: settings) { value in
                        Task { @MainActor in target.reportProgress(value, name: nil, id: id) }
                    }
                    try Task.checkCancellation()
                    await target.record(transcription, trackID: nil, id: id)
                } else {
                    for (index, track) in candidates.enumerated() {
                        try Task.checkCancellation()
                        // Release each nonselected decoded stem before loading the next.
                        let value = try autoreleasepool {
                            let audio = track.id == selected ? asset : try AudioAsset.load(url: track.url)
                            return try Transcriber.transcribe(asset: audio, settings: settings) { fraction in
                                let total = (Double(index) + fraction) / Double(candidates.count)
                                Task { @MainActor in target.reportProgress(total, name: track.name, id: id) }
                            }
                        }
                        try Task.checkCancellation()
                        await target.record(value, trackID: track.id, id: id)
                    }
                }
                await target.finishedConversion(id: id)
            } catch { await target.failed(error, id: id) }
        }
    }
    private func reportProgress(_ value: Double, name: String?, id: UUID) {
        guard operation == id, isBusy, value >= progress else { return }
        progress = value
        if let name { status = "Transcribing \(name)…" }
    }
    private func record(_ value: Transcription, trackID: UUID?, id: UUID) {
        guard operation == id else { return }
        if let trackID, let index = stemSet?.tracks.firstIndex(where: { $0.id == trackID }) {
            stemSet?.tracks[index].transcription = value
        }
        if trackID == selectedStemID { result = value }
    }
    private func finishedConversion(id: UUID) {
        guard operation == id else { return }
        progress = 1; isBusy = false; work = nil
        if stemSet != nil { status = "Conversion complete. \(completedStemCount) pitched stems have MIDI results." }
        else { status = "Detected \(result?.notes.count ?? 0) notes." }
    }
    private func tracksForExport(all: Bool) throws -> [MIDIStemTrack] {
        guard let session = stemSet else { return [] }
        if all && !allStemsReady {
            throw PitchLabError.invalidAudio("Convert every pitched stem before exporting all. Percussion is excluded.")
        }
        return session.tracks.filter { $0.instrument != .percussion && (all || $0.id == selectedStemID) }.compactMap { track in
            guard let result = track.transcription else { return nil }
            return MIDIStemTrack(name: track.name, program: track.instrument.program ?? 0, notes: result.notes)
        }
    }
    func exportMIDI(all: Bool) throws -> Data {
        guard let session = stemSet else { return result?.midi ?? Data() }
        return try MIDIExport.data(tracks: tracksForExport(all: all), tempoMap: session.tempoMap,
                                   duration: session.tracks.map(\.duration).max() ?? 0)
    }
    func exportSeparate(to parent: URL) {
        guard !isBusy, let session = stemSet else { return }
        do {
            let tracks = try tracksForExport(all: true)
            let map = session.tempoMap, duration = session.tracks.map(\.duration).max() ?? 0
            let id = UUID(); operation = id
            isBusy = true; progress = 0; error = nil; status = "Exporting separate MIDI files…"
            let target = self
            work = Task.detached(priority: .userInitiated) {
                let scoped = parent.startAccessingSecurityScopedResource()
                defer { if scoped { parent.stopAccessingSecurityScopedResource() } }
                do {
                    var folder = parent.appendingPathComponent("PitchLab MIDI")
                    var suffix = 2
                    while FileManager.default.fileExists(atPath: folder.path) {
                        folder = parent.appendingPathComponent("PitchLab MIDI \(suffix)"); suffix += 1
                    }
                    let urls = try MIDIExport.writeSeparate(tracks: tracks, tempoMap: map, duration: duration, to: folder)
                    await target.separateExported(count: urls.count, folder: folder, id: id)
                } catch { await target.failed(error, id: id) }
            }
        } catch { self.error = error.localizedDescription }
    }
    private func separateExported(count: Int, folder: URL, id: UUID) {
        guard operation == id else { return }
        isBusy = false; progress = 1; work = nil
        status = "Exported \(count) MIDI files to \(folder.lastPathComponent)."
    }

    private func failed(_ error: Error, id: UUID) {
        guard operation == id else { return }
        isBusy = false; work = nil
        if error is CancellationError { status = "Cancelled." }
        else { self.error = error.localizedDescription; status = "Couldn't complete the operation." }
    }
    func cancel() { work?.cancel(); status = "Cancelling…" }

    func togglePlayback() {
        guard let asset else { return }
        do {
            #if !os(macOS)
            try AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            if player == nil {
                player = try AVAudioPlayer(contentsOf: asset.url)
                player?.prepareToPlay()
                player?.currentTime = currentTime
            }
            guard let player else { return }
            if player.isPlaying { player.pause() }
            else {
                if player.currentTime >= player.duration - 0.02 { player.currentTime = 0 }
                guard player.play() else { throw PitchLabError.invalidAudio("Couldn't start audio playback.") }
            }
            updatePlayback()
        } catch { self.error = error.localizedDescription }
    }
    func seek(_ time: Double) {
        currentTime = min(asset?.duration ?? 0, max(0, time))
        player?.currentTime = currentTime
    }
    func updatePlayback() {
        guard let player else { return }
        currentTime = player.currentTime; isPlaying = player.isPlaying
    }
}

struct MIDIFile: FileDocument {
    static var readableContentTypes: [UTType] { [.midi] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension UTType {
    static var pitchLabAudioTypes: [UTType] {
        ["wav", "aiff", "aif", "caf", "m4a", "mp3", "aac", "flac"]
            .compactMap { UTType(filenameExtension: $0) }
    }
}
