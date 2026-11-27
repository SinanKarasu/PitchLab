// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT

import PitchLabCore
import SwiftUI

struct WaveformView: View {
    let asset: AudioAsset
    let time: Double
    @State private var detail = false
    @State private var windowLog = -1.0
    private var span: Double { min(asset.duration, pow(10, windowLog)) }
    private var start: Double { max(0, min(time - span / 2, asset.duration - span)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { waveformTitle; Spacer(); viewPicker }
                VStack(alignment: .leading, spacing: 10) { waveformTitle; viewPicker }
            }
            Canvas { context, size in
                let mid = size.height / 2
                var grid = Path()
                for index in 0...4 {
                    let y = size.height * Double(index) / 4
                    grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
                }
                for index in 0...10 {
                    let x = size.width * Double(index) / 10
                    grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height))
                }
                context.stroke(grid, with: .color(.white.opacity(0.09)), lineWidth: 1)
                var path = Path()
                func y(_ value: Float) -> Double { mid - Double(max(-1, min(1, value))) * (mid - 8) }
                if detail {
                    let lo = max(0, Int(start * AudioAsset.analysisSampleRate))
                    let hi = min(asset.samples.count, Int((start + span) * AudioAsset.analysisSampleRate))
                    let count = hi - lo
                    if count > 0 {
                        // Preserve peaks when the detail window has more samples than pixels.
                        if count > Int(size.width) * 2 {
                            let step = max(1, count / max(1, Int(size.width)))
                            for i in stride(from: lo, to: hi, by: step) {
                                let slice = asset.samples[i..<min(hi, i + step)]
                                let x = Double(i - lo) / Double(count) * size.width
                                path.move(to: CGPoint(x: x, y: y(slice.min() ?? 0)))
                                path.addLine(to: CGPoint(x: x, y: y(slice.max() ?? 0)))
                            }
                        } else {
                            for i in lo..<hi {
                                let point = CGPoint(x: Double(i - lo) / Double(max(1, count - 1)) * size.width,
                                                    y: y(asset.samples[i]))
                                if i == lo { path.move(to: point) } else { path.addLine(to: point) }
                            }
                        }
                    }
                } else {
                    for (i, bin) in asset.overview.enumerated() {
                        let x = Double(i) / Double(max(1, asset.overview.count - 1)) * size.width
                        path.move(to: CGPoint(x: x, y: y(bin.minimum)))
                        path.addLine(to: CGPoint(x: x, y: y(bin.maximum)))
                    }
                }
                context.stroke(path, with: .color(.mint), lineWidth: 1)
                let position = detail ? (time - start) / max(span, 0.00001) : time / asset.duration
                var cursor = Path()
                cursor.move(to: CGPoint(x: position * size.width, y: 0))
                cursor.addLine(to: CGPoint(x: position * size.width, y: size.height))
                context.stroke(cursor, with: .color(.orange), lineWidth: 1.5)
            }
            .frame(height: 220)
            .background(Color(red: 0.035, green: 0.065, blue: 0.09))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel("Audio waveform, amplitude against time")
            HStack {
                Text(String(format: "%.3f s", detail ? start : 0))
                Spacer()
                Text("Mono analysis signal · 22.05 kHz · amplitude ±1")
                Spacer()
                Text(String(format: "%.3f s", detail ? start + span : asset.duration))
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if detail {
                HStack {
                    Text("Window")
                    Slider(value: $windowLog, in: -2...1)
                    Text(String(format: "%.0f ms", span * 1000)).monospacedDigit().frame(width: 80)
                }.font(.caption)
            }
        }
    }
    private var waveformTitle: some View {
        Label("Waveform", systemImage: "waveform.path").font(.headline)
    }
    private var viewPicker: some View {
        Picker("View", selection: $detail) {
            Text("Overview").tag(false)
            Text("Oscilloscope").tag(true)
        }.pickerStyle(.segmented).frame(maxWidth: 260)
    }

}
