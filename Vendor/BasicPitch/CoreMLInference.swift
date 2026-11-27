// Copyright 2024 Spotify AB
// Licensed under the Apache License, Version 2.0
// Swift port: Copyright (c) 2026 Ralph; see LICENSE-MIT.
// Modified for PitchLab by Sinan Karasu, 2026: resolve the bundled Resources
// directory, compile model packages before loading, and remove unused parallel
// batch prediction. Upstream licenses and copyright notices are retained.

import Accelerate
import CoreML
import Foundation

public struct WindowPrediction: Sendable {
    public let notes: Matrix   // 172 x 88
    public let onsets: Matrix   // 172 x 88
    public let contours: Matrix // 172 x 264
}

public final class CoreMLInference: @unchecked Sendable {
    private let model: MLModel
    private let modelURL: URL
    private let config: MLModelConfiguration

    public init(modelURL: URL, configuration: MLModelConfiguration? = nil) throws {
        let config = configuration ?? {
            let c = MLModelConfiguration()
            c.computeUnits = .cpuAndNeuralEngine
            return c
        }()
        self.config = config

        let resolvedModel: MLModel
        let resolvedURL: URL
        do {
            if modelURL.pathExtension == "mlpackage" {
                resolvedURL = try MLModel.compileModel(at: modelURL)
            } else { resolvedURL = modelURL }
            resolvedModel = try MLModel(contentsOf: resolvedURL, configuration: config)
        } catch {
            throw BasicPitchError.modelLoadFailed(error)
        }
        self.model = resolvedModel
        self.modelURL = resolvedURL
    }

    /// Load model from the SPM bundle resource.
    public convenience init(configuration: MLModelConfiguration? = nil) throws {
        if let compiledURL = Bundle.module.url(forResource: "nmp", withExtension: "mlmodelc") {
            try self.init(modelURL: compiledURL, configuration: configuration)
            return
        }
        if let packageURL = Bundle.module.url(forResource: "nmp", withExtension: "mlpackage", subdirectory: "Resources") {
            try self.init(modelURL: packageURL, configuration: configuration)
            return
        }
        throw BasicPitchError.modelNotFound
    }

    // MARK: - Single prediction

    /// Run inference on a single audio window (43844 floats).
    public func predict(window: [Float]) throws -> WindowPrediction {
        let result = try runModel(model, window: window)
        return try extractPrediction(from: result)
    }

    // MARK: - Internals

    /// Reusable MLMultiArray input — allocated once per call to avoid repeated allocation.
    private func runModel(_ model: MLModel, window: [Float]) throws -> MLFeatureProvider {
        let audioNSamples = Constants.audioNSamples
        let inputArray = try MLMultiArray(shape: [1, NSNumber(value: audioNSamples), 1], dataType: .float32)
        let ptr = inputArray.dataPointer.bindMemory(to: Float.self, capacity: audioNSamples)

        window.withUnsafeBufferPointer { src in
            let copyCount = min(src.count, audioNSamples)
            memcpy(ptr, src.baseAddress!, copyCount * MemoryLayout<Float>.size)
            if copyCount < audioNSamples {
                memset(ptr.advanced(by: copyCount), 0, (audioNSamples - copyCount) * MemoryLayout<Float>.size)
            }
        }

        let provider = try MLDictionaryFeatureProvider(
            dictionary: ["input_2": MLFeatureValue(multiArray: inputArray)]
        )
        do {
            return try model.prediction(from: provider)
        } catch {
            throw BasicPitchError.inferenceError(error)
        }
    }

    private func extractPrediction(from result: MLFeatureProvider) throws -> WindowPrediction {
        let notes = try extractMatrix(from: result, key: "Identity_1",
                                      rows: Constants.annotNFrames, cols: Constants.nFreqBinsNotes)
        let onsets = try extractMatrix(from: result, key: "Identity_2",
                                       rows: Constants.annotNFrames, cols: Constants.nFreqBinsNotes)
        let contours = try extractMatrix(from: result, key: "Identity",
                                          rows: Constants.annotNFrames, cols: Constants.nFreqBinsContours)
        return WindowPrediction(notes: notes, onsets: onsets, contours: contours)
    }

    private func extractMatrix(from result: MLFeatureProvider, key: String, rows: Int, cols: Int) throws -> Matrix {
        guard let multiArray = result.featureValue(for: key)?.multiArrayValue else {
            throw BasicPitchError.inferenceError(
                NSError(domain: "BasicPitch", code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "Missing output key: \(key)"])
            )
        }

        let strides = multiArray.strides.map { $0.intValue }
        let totalCount = rows * cols
        var data = [Float](repeating: 0, count: totalCount)
        let srcPtr = multiArray.dataPointer.bindMemory(to: Float.self, capacity: multiArray.count)

        data.withUnsafeMutableBufferPointer { dst in
            if strides[2] == 1 {
                for r in 0..<rows {
                    memcpy(dst.baseAddress!.advanced(by: r * cols),
                           srcPtr.advanced(by: r * strides[1]),
                           cols * MemoryLayout<Float>.size)
                }
            } else {
                let srcStride = strides[2]
                for r in 0..<rows {
                    let src = srcPtr.advanced(by: r * strides[1])
                    let dstRow = dst.baseAddress!.advanced(by: r * cols)
                    for c in 0..<cols {
                        dstRow[c] = src[c * srcStride]
                    }
                }
            }
        }
        return Matrix(rows: rows, cols: cols, data: data)
    }
}
