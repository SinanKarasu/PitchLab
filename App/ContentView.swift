// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import Combine
import PitchLabCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var store = AnalysisStore()
    @State private var importing = false
    @State private var exporting = false
    @State private var importingFolder = false
    @State private var choosingSeparateExportFolder = false
    @State private var exportData = Data()
    @State private var exportFilename = "PitchLab"
    @State private var showSettings = false
    private let timer = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if store.stemSet != nil { stemPanel }
                if let asset = store.asset {
                    audioPanel(asset)
                    conversionPanel
                    if let result = store.result {
                        statisticsPanel(result)
                        notesPanel(result)
                    }
                } else { emptyState }
                Text("Basic Pitch by Spotify · Processing stays on this device")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(24).frame(maxWidth: 1200).frame(maxWidth: .infinity)
        }
        .background(Color.primary.opacity(0.025))
        .fileImporter(isPresented: $importing, allowedContentTypes: UTType.pitchLabAudioTypes) { result in
            do { store.load(try result.get()) }
            catch { store.error = error.localizedDescription }
        }
        .fileImporter(isPresented: $importingFolder, allowedContentTypes: [.folder]) { result in
            do { store.loadFolder(try result.get()) }
            catch { store.error = error.localizedDescription }
        }
        .fileImporter(isPresented: $choosingSeparateExportFolder, allowedContentTypes: [.folder]) { result in
            do { store.exportSeparate(to: try result.get()) }
            catch { store.error = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting,
                      document: MIDIFile(data: exportData), contentType: .midi,
                      defaultFilename: exportFilename) { result in
            if case .failure(let error) = result { store.error = error.localizedDescription }
        }
        .alert("PitchLab", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK") { store.error = nil }
        } message: { Text(store.error ?? "") }
        .onOpenURL { url in store.load(url) }
        .onReceive(timer) { _ in if store.isPlaying { store.updatePlayback() } }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) { title; Spacer(); importButtons }
            VStack(alignment: .leading, spacing: 14) { title; importButtons }
        }
    }
    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("PitchLab", systemImage: "waveform.badge.magnifyingglass").font(.largeTitle.bold())
            Text("Audio → MIDI, with a closer look at what’s inside.")
                .foregroundStyle(.secondary)
        }
    }
    private var openButton: some View {
        Button { importing = true } label: { Label("Open Audio…", systemImage: "folder") }
            .buttonStyle(.borderedProminent).disabled(store.isBusy)
            .keyboardShortcut("o")
    }
    private var importButtons: some View {
        HStack {
            openButton
            Button { importingFolder = true } label: { Label("Open Stem Folder…", systemImage: "folder.badge.plus") }
                .buttonStyle(.bordered).disabled(store.isBusy)
        }
    }
    private var stemPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let session = store.stemSet {
                Text("\(session.name) · \(session.tracks.count) stems").font(.title2.bold())
                if let map = session.tempoMap {
                    let first = map.meters[0]
                    Text(String(format: "%@ · %d tempo events · %.2f–%.2f BPM · %d/%d",
                        session.timingFilename ?? "Tempo map", map.tempos.count,
                        map.tempos.map(\.bpm).min() ?? 120, map.tempos.map(\.bpm).max() ?? 120,
                        first.numerator, first.denominator)).font(.callout)
                    Text("Timing only: MIDI notes are ignored. All stems start at 0; leading silence is retained.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(map.position(at: store.currentTime)).font(.callout.monospacedDigit())
                } else {
                    Text("No tempo-map MIDI found. Exports will use a fixed 120 BPM grid, not an estimated tempo.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(session.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                    ForEach(session.tracks) { track in
                        Button { store.selectStem(track.id) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Label(track.name, systemImage: track.instrument == .percussion ? "drum" : "waveform")
                                    .font(.headline)
                                Text(track.instrument == .percussion ? "Percussion · skipped" : track.transcription.map { "\($0.notes.count) notes" } ?? "Ready")
                                    .font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                                .background(store.selectedStemID == track.id ? Color.mint.opacity(0.16) : Color.primary.opacity(0.035),
                                            in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(store.selectedStemID == track.id ? Color.mint : .clear))
                        }.buttonStyle(.plain).disabled(store.isBusy)
                    }
                }
                if let track = store.selectedStem {
                    Picker("\(track.name) instrument", selection: Binding(get: { store.selectedStem?.instrument ?? .other },
                        set: { store.setInstrument($0) })) {
                        ForEach(StemInstrument.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.disabled(store.isBusy).frame(maxWidth: 440)
                    Text("Instrument assignment controls the exported MIDI sound. It does not change what Basic Pitch detects. Percussion is not transcribed.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack { stemBatchButtons; Spacer() }
                    VStack(alignment: .leading, spacing: 12) { stemBatchButtons }
                }
                Text(store.allStemsReady
                     ? "Export All defaults to one MIDI file with a separate track for each pitched stem. Use its menu for separate files."
                     : "Convert all \(store.pitchedStemCount) pitched stems to enable Export All. Percussion is excluded.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Play Audio previews the selected stem. Converted stems retain their own notes and statistics when you switch tracks.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.panel()
    }
    @ViewBuilder private var stemBatchButtons: some View {
        Button { store.convert(all: true) } label: { Label("Convert Pitched Stems", systemImage: "music.note.list") }
            .buttonStyle(.borderedProminent).disabled(store.isBusy || store.asset == nil || !(store.stemSet?.tracks.contains { $0.instrument != .percussion } ?? false))
        Menu {
            Button("One MIDI File — Separate Tracks (Default)…") { prepareExport(all: true) }
            Button("Separate MIDI Files…") { choosingSeparateExportFolder = true }
        } label: {
            Label("Export All MIDI…", systemImage: "square.and.arrow.up")
        } primaryAction: {
            prepareExport(all: true)
        }
        .disabled(store.isBusy || !store.allStemsReady)
        .help("Default: one MIDI file with a track per pitched stem. The menu also offers separate files.")
    }
    private func prepareExport(all: Bool) {
        do {
            exportData = try store.exportMIDI(all: all)
            exportFilename = all ? (store.stemSet?.name ?? "PitchLab") + "-stems" : exportName
            exporting = true
        } catch { store.error = error.localizedDescription }
    }
    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "waveform.path").font(.system(size: 66, weight: .ultraLight)).foregroundStyle(.mint)
            Text("Start with a recording").font(.title2.bold())
            Text("Open an audio file, or a folder of aligned stems and an optional TempoMap.mid.\nInspect waveforms, transcribe pitched parts, and export MIDI.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("Up to 10 minutes per file in this version.").font(.caption).foregroundStyle(.secondary)
            if store.isBusy { ProgressView(); Text(store.status) }
        }.frame(maxWidth: .infinity).padding(.vertical, 90).panel()
    }
    private func audioPanel(_ asset: AudioAsset) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(asset.name).font(.headline).lineLimit(2)
                    Text(String(format: "%.1f seconds · %.0f Hz · %d channel%@", asset.duration,
                                asset.sourceSampleRate, asset.sourceChannels, asset.sourceChannels == 1 ? "" : "s"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { store.togglePlayback() } label: {
                    Label(store.isPlaying ? "Pause" : "Play Audio", systemImage: store.isPlaying ? "pause.fill" : "play.fill")
                }.buttonStyle(.bordered).disabled(store.isBusy && store.result == nil)
            }
            WaveformView(asset: asset, time: store.currentTime)
            HStack {
                Text(clock(store.currentTime)).font(.caption.monospacedDigit()).frame(width: 65)
                Slider(value: Binding(get: { store.currentTime }, set: { store.seek($0) }), in: 0...max(0.001, asset.duration))
                    .accessibilityLabel("Audio position")
                Text(clock(asset.duration)).font(.caption.monospacedDigit()).frame(width: 65)
            }
        }.panel()
    }
    private var conversionPanel: some View {
        @Bindable var store = store
        return VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack { convertButton; exportButton; Spacer(); status }
                VStack(alignment: .leading, spacing: 12) { HStack { convertButton; exportButton }; status }
            }
            if store.isBusy {
                HStack {
                    ProgressView(value: store.progress).progressViewStyle(.linear)
                    Button("Cancel") { store.cancel() }.buttonStyle(.bordered)
                }
            }
            DisclosureGroup("Transcription settings", isExpanded: $showSettings) {
                VStack(alignment: .leading, spacing: 14) {
                    setting("Onset threshold", value: $store.settings.onsetThreshold, range: 0.1...0.9)
                    setting("Frame threshold", value: $store.settings.frameThreshold, range: 0.1...0.9)
                    setting("Minimum note length", value: $store.settings.minimumNoteMilliseconds,
                            range: 35...500, format: "%.0f ms")
                    Text("Lower thresholds detect more notes and may introduce false positives. Changes apply on the next conversion.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(.top, 12).disabled(store.isBusy)
            }
            Text("Best results come from one pitched instrument at a time. Dense mixes and percussion can produce spurious notes. MIDI contains notes and estimated velocities; pitch bends and instrument identification are not included yet.")
                .font(.caption).foregroundStyle(.secondary)
        }.panel()
    }
    private var convertButton: some View {
        Button { store.convert() } label: { Label(store.result == nil ? "Convert to MIDI" : "Convert Again", systemImage: "music.note") }
            .buttonStyle(.borderedProminent).disabled(store.isBusy || store.asset == nil || !store.canTranscribe)
    }
    private var exportButton: some View {
        Button { prepareExport(all: false) } label: { Label(store.stemSet == nil ? "Export MIDI…" : "Export Selected MIDI…", systemImage: "square.and.arrow.up") }
            .buttonStyle(.bordered).disabled(store.result == nil || store.isBusy || !store.canTranscribe)
    }
    private var status: some View { Text(store.status).font(.callout).foregroundStyle(.secondary) }
    private func setting(_ label: String, value: Binding<Float>, range: ClosedRange<Float>, format: String = "%.2f") -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                Spacer()
                Text(String(format: format, value.wrappedValue)).monospacedDigit()
            }
            Slider(value: value, in: range).accessibilityLabel(label)
        }
    }
    private func statisticsPanel(_ result: Transcription) -> some View {
        let stats = result.statistics
        return VStack(alignment: .leading, spacing: 16) {
            Label("MIDI statistics", systemImage: "chart.bar.xaxis").font(.title2.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                metric("Notes", "\(stats.noteCount)")
                metric("Unique pitches", "\(stats.uniquePitches)")
                metric("Pitch range", pitchRange(stats))
                metric("Peak polyphony", "\(stats.maximumPolyphony)")
                metric("Mean velocity", String(format: "%.1f / 127", stats.meanVelocity))
                metric("Mean duration", String(format: "%.0f ms", stats.meanDuration * 1000))
                metric("Median duration", String(format: "%.0f ms", stats.medianDuration * 1000))
                metric("Notes / minute", String(format: "%.1f", stats.notesPerMinute))
                metric("Active time", String(format: "%.1f%%", stats.activeFraction * 100))
            }
            if !result.notes.isEmpty {
                Text("Most frequent pitches").font(.headline)
                let pitches = stats.pitchCounts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(8)
                Text(pitches.map { "\(MIDINote.name(for: $0.key)): \($0.value)" }.joined(separator: "    ·    "))
                    .font(.callout.monospacedDigit())
            }
            Text(String(format: "Settings used: onset %.2f · frame %.2f · minimum %.0f ms", result.settings.onsetThreshold,
                        result.settings.frameThreshold, result.settings.minimumNoteMilliseconds))
                .font(.caption).foregroundStyle(.secondary)
            Text(store.stemSet == nil
                ? "Export: Standard MIDI File, one track/channel. 120 BPM is the export timing grid, not a detected tempo. Active time is the fraction with at least one note; polyphony counts simultaneous notes. C4 = MIDI 60."
                : "Stem MIDI export uses a conductor track and a separate channel per instrument. Imported tempo/meter is preserved; otherwise a fixed 120 BPM grid is used. Active time and note density include silence. C4 = MIDI 60.")
                .font(.caption).foregroundStyle(.secondary)
        }.panel()
    }
    private func notesPanel(_ result: Transcription) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Detected notes").font(.title2.bold())
                Spacer()
                Text("\(result.notes.count) total").font(.caption).foregroundStyle(.secondary)
            }
            if result.notes.isEmpty {
                Text("No notes above the current thresholds.").foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 8) {
                    GridRow { Text("Note"); Text("MIDI"); Text("Start (s)"); Text("Length (s)"); Text("Velocity") }.font(.caption.bold())
                    ForEach(result.notes.prefix(100)) { note in
                        GridRow {
                            Text(note.name).foregroundStyle(.mint)
                            Text("\(note.pitch)")
                            Text(String(format: "%.3f", note.start))
                            Text(String(format: "%.3f", note.duration))
                            Text("\(note.velocity)")
                        }.font(.caption.monospacedDigit())
                    }
                }
                }
                if result.notes.count > 100 {
                    Text("Showing the first 100 notes. The export and statistics include every note.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }
    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold().monospacedDigit()).minimumScaleFactor(0.7).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }
    private func pitchRange(_ stats: MIDIStatistics) -> String {
        guard let lo = stats.lowestPitch, let hi = stats.highestPitch else { return "—" }
        return MIDINote.name(for: lo) + "–" + MIDINote.name(for: hi)
    }
    private var exportName: String {
        ((store.asset?.name as NSString?)?.deletingPathExtension ?? "PitchLab") + "-transcription"
    }
    private func clock(_ value: Double) -> String {
        String(format: "%02d:%05.2f", Int(value) / 60, value.truncatingRemainder(dividingBy: 60))
    }
}

private extension View {
    func panel() -> some View {
        padding(20).background(.background, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.08)))
    }
}
