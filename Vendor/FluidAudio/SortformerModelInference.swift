// Adapted for Relay from FluidAudio. See LICENSE and NOTICE.
#if Diarizer
@preconcurrency import CoreML
import Foundation
import OSLog

// MARK: - Models Container

/// Container for Sortformer CoreML models.
///
/// Sortformer uses three models:
/// - Preprocessor: Audio → Mel features
/// - PreEncoder: Mel features + State → Concatenated embeddings
/// - Head: Concatenated embeddings → Predictions + Chunk embeddings
public struct SortformerModels {
    /// Main Sortformer model for diarization (combined pipeline, deprecated)
    public let mainModel: MLModel

    /// Time taken to compile/load models
    public let compilationDuration: TimeInterval

    /// Cached buffers
    private let memoryOptimizer: RelayArrays
    private let chunkArray: MLMultiArray
    private let chunkLengthArray: MLMultiArray
    private let fifoArray: MLMultiArray
    private let fifoLengthArray: MLMultiArray
    private let spkcacheArray: MLMultiArray
    private let spkcacheLengthArray: MLMultiArray

    public init(
        config: SortformerConfig,
        main: MLModel,
        compilationDuration: TimeInterval = 0
    ) throws {
        self.mainModel = main
        self.compilationDuration = compilationDuration

        self.memoryOptimizer = .init()
        self.chunkArray = try memoryOptimizer.createAlignedArray(
            shape: [1, NSNumber(value: config.chunkMelFrames), NSNumber(value: config.melFeatures)], dataType: .float32)
        self.fifoArray = try memoryOptimizer.createAlignedArray(
            shape: [1, NSNumber(value: config.fifoLen), NSNumber(value: config.preEncoderDims)], dataType: .float32)
        self.spkcacheArray = try memoryOptimizer.createAlignedArray(
            shape: [1, NSNumber(value: config.spkcacheLen), NSNumber(value: config.preEncoderDims)], dataType: .float32)
        self.chunkLengthArray = try memoryOptimizer.createAlignedArray(shape: [1], dataType: .int32)
        self.fifoLengthArray = try memoryOptimizer.createAlignedArray(shape: [1], dataType: .int32)
        self.spkcacheLengthArray = try memoryOptimizer.createAlignedArray(shape: [1], dataType: .int32)
    }
}
extension SortformerModels {

    /// Main model output structure
    public struct MainModelOutput {
        /// Raw predictions (logits) [spkcache_len + fifo_len + chunk_len, num_speakers]
        public let predictions: [Float]

        /// Chunk embeddings [chunk_len, fc_d_model]
        public let chunkEmbeddings: [Float]

        /// Actual chunk embedding length
        public let chunkLength: Int
    }

    /// Run main Sortformer model.
    ///
    /// - Parameters:
    ///   - chunk: Feature chunk [T, 128] transposed from mel
    ///   - chunkLength: Actual chunk length
    ///   - spkcache: Speaker cache embeddings [spkcache_len, 512]
    ///   - spkcacheLength: Actual speaker cache length
    ///   - fifo: FIFO queue embeddings [fifo_len, 512]
    ///   - fifoLength: Actual FIFO length
    ///   - config: Sortformer configuration
    /// - Returns: MainModelOutput with predictions and embeddings
    public func runMainModel(
        chunk: [Float],
        chunkLength: Int,
        spkcache: [Float],
        spkcacheLength: Int,
        fifo: [Float],
        fifoLength: Int,
        config: SortformerConfig
    ) throws -> MainModelOutput {
        // Copy chunk features
        memoryOptimizer.optimizedCopy(
            from: chunk,
            to: chunkArray,
            pad: true
        )

        // Copy FIFO queue
        memoryOptimizer.optimizedCopy(
            from: fifo,
            to: fifoArray,
            pad: true
        )

        // Copy speaker cache
        memoryOptimizer.optimizedCopy(
            from: spkcache,
            to: spkcacheArray,
            pad: true
        )

        // Create chunk length input
        chunkLengthArray[0] = NSNumber(value: Int32(chunkLength))

        // Create FIFO length input
        fifoLengthArray[0] = NSNumber(value: Int32(fifoLength))

        // Create speaker cache length input
        spkcacheLengthArray[0] = NSNumber(value: Int32(spkcacheLength))

        // Run inference
        let inputFeatures = try MLDictionaryFeatureProvider(dictionary: [
            "chunk": MLFeatureValue(multiArray: chunkArray),
            "chunk_lengths": MLFeatureValue(multiArray: chunkLengthArray),
            "spkcache": MLFeatureValue(multiArray: spkcacheArray),
            "spkcache_lengths": MLFeatureValue(multiArray: spkcacheLengthArray),
            "fifo": MLFeatureValue(multiArray: fifoArray),
            "fifo_lengths": MLFeatureValue(multiArray: fifoLengthArray),
        ])

        let output = try mainModel.prediction(from: inputFeatures)

        // Extract outputs (names must match CoreML Sortformer model)
        // Note: Output names use _out suffix to avoid macOS 26+ BNNS compiler error
        // where input and output tensors cannot share the same name

        // Chunk embeddings may be Float16 (head module uses fp16) or Float32
        let chunkEmbeddings: [Float]
        let predictions: [Float]
        let chunkEmbeddingsLength: Int

        // Get speaker probabilities
        if let preds = output.featureValue(for: "speaker_preds_out")?.shapedArrayValue(of: Float32.self)?.scalars {
            predictions = preds
        } else if let preds = output.featureValue(for: "speaker_preds")?.shapedArrayValue(of: Float32.self)?.scalars {
            predictions = preds
        } else {
            throw SortformerError.inferenceFailed("Missing speaker_preds or speaker_preds_out")
        }

        // Get chunk length
        if let length = output.featureValue(for: "chunk_pre_encoder_lengths_out")?.shapedArrayValue(
            of: Int32.self)?.scalars.first
        {
            chunkEmbeddingsLength = Int(length)
        } else if let length = output.featureValue(for: "chunk_pre_encoder_lengths")?.shapedArrayValue(
            of: Int32.self)?.scalars.first
        {
            chunkEmbeddingsLength = Int(length)
        } else {
            throw SortformerError.inferenceFailed("Missing chunk_pre_encoder_lengths or chunk_pre_encoder_lengths_out")
        }

        // Get acoustic embeddings
        if let fp32 = output.featureValue(for: "chunk_pre_encoder_embs_out")?.shapedArrayValue(of: Float32.self)?
            .scalars
        {
            chunkEmbeddings = fp32
        } else if let fp32 = output.featureValue(for: "chunk_pre_encoder_embs")?.shapedArrayValue(of: Float32.self)?
            .scalars
        {
            chunkEmbeddings = fp32
        } else {
            #if arch(arm64)
            if #available(macOS 15.0, iOS 18.0, tvOS 18.0, *),
                let fp16 = output.featureValue(for: "chunk_pre_encoder_embs_out")?.shapedArrayValue(of: Float16.self)?
                    .scalars
            {
                chunkEmbeddings = fp16.map { Float($0) }
            } else {
                throw SortformerError.inferenceFailed("Missing chunk_pre_encoder_embs_out")
            }
            #else
            throw SortformerError.inferenceFailed("Missing chunk_pre_encoder_embs_out")
            #endif
        }

        return MainModelOutput(
            predictions: predictions,
            chunkEmbeddings: chunkEmbeddings,
            chunkLength: Int(chunkEmbeddingsLength)
        )
    }
}
#endif

