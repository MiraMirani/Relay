// Adapted for Relay from FluidAudio. See LICENSE and NOTICE.
#if Diarizer
import Foundation
final class StreamingFeatures {
    let config=SortformerConfig.fastV2_1
    private var _realSamplesReceived=0
    private let melSpectrogram=AudioMelSpectrogram()
    private var audioBuffer=[Float](),lastAudioSample:Float=0
    private var melFramesEmitted=0, melInputExhausted=false, warnedDroppedAudio=false
    private var featureBuffer=[Float](),startFeat=0
    init(){resetMelStreamLocked()}
    func append(_ frames:[Float]){
        audioBuffer.append(contentsOf:frames)
        _realSamplesReceived += frames.count
        preprocessAudioToFeaturesLocked()
    }
    func next()->([Float],Int,Int,Int)? { getNextChunkFeaturesLocked() }
    private func resetMelStreamLocked() {
        featureBuffer.removeAll(keepingCapacity: true)
        startFeat = 0
        lastAudioSample = 0
        melFramesEmitted = 0
        melInputExhausted = false
        warnedDroppedAudio = false
        _realSamplesReceived = 0
        audioBuffer.removeAll(keepingCapacity: true)
        audioBuffer.append(contentsOf: [Float](repeating: 0, count: melSpectrogram.nFFT / 2))
    }
    private func preprocessAudioToFeaturesLocked() {
        guard !melInputExhausted else { return }
        let halfWindow = config.melWindow / 2
        guard _realSamplesReceived >= halfWindow else { return }
        let computableFrames = (_realSamplesReceived - halfWindow) / config.melStride + 1
        let count = computableFrames - melFramesEmitted
        guard count > 0 else { return }
        emitMelFramesLocked(count)
    }

    /// Compute the next `count` frames of the mel stream from `audioBuffer`
    /// and append them to `featureBuffer`, consuming `count * melStride`
    /// samples - caller must hold lock and guarantee the buffer covers the
    /// frames' windows.
    private func emitMelFramesLocked(_ count: Int) {
        let (mel, melLength, _) = melSpectrogram.computeFlatTransposed(
            audio: audioBuffer,
            lastAudioSample: lastAudioSample,
            paddingMode: .prePadded,
            expectedFrameCount: count
        )
        assert(melLength == count && mel.count == count * config.melFeatures)
        featureBuffer.append(contentsOf: mel)

        let samplesConsumed = count * config.melStride
        lastAudioSample = audioBuffer[samplesConsumed - 1]
        audioBuffer.removeFirst(samplesConsumed)
        melFramesEmitted += count
    }
    private func getNextChunkFeaturesLocked(
        isFinal: Bool = false
    ) -> (mel: [Float], melLength: Int, leftOffset: Int, rightOffset: Int)? {
        let featLength = featureBuffer.count / config.melFeatures
        let coreFrames = config.chunkLen * config.subsamplingFactor
        let leftContextFrames = config.chunkLeftContext * config.subsamplingFactor
        let rightContextFrames = config.chunkRightContext * config.subsamplingFactor

        // Calculate end of core chunk
        let endFeat = min(startFeat + coreFrames, featLength)

        // Need at least one core frame
        guard endFeat > startFeat else { return nil }

        // While audio can still arrive, wait for the full chunk context (Core + RC)
        // so chunks aren't issued too early with less right context.
        // Alignment:
        // Chunk 0: startFeat=0. Need 48+56=104 frames. (Returns 104 frames). Matches Batch.
        // Chunk 1: startFeat=8. Need 56+56=112 frames (relative). (Returns 112 frames).
        // When finalizing, the final chunks take whatever right context is left, like offline
        // mode, so the tail isn't dropped.
        guard isFinal || endFeat + rightContextFrames <= featLength else { return nil }

        // Calculate offsets
        let leftOffset = min(leftContextFrames, startFeat)
        let rightOffset = min(rightContextFrames, featLength - endFeat)

        // Extract chunk with context
        let chunkStartFrame = startFeat - leftOffset
        let chunkEndFrame = endFeat + rightOffset
        let chunkStartIndex = chunkStartFrame * config.melFeatures
        let chunkEndIndex = chunkEndFrame * config.melFeatures

        let mel = Array(featureBuffer[chunkStartIndex..<chunkEndIndex])
        let chunkLength = chunkEndFrame - chunkStartFrame

        // Advance position
        startFeat = endFeat

        // Remove consumed frames from buffer (frames before our new startFeat - leftContext)
        // We keep leftContextFrames history for the next chunk's Left Context
        let newBufferStart = max(0, startFeat - leftContextFrames)
        let framesToRemove = newBufferStart
        if framesToRemove > 0 {
            featureBuffer.removeFirst(framesToRemove * config.melFeatures)
            startFeat -= framesToRemove
        }

        return (mel, chunkLength, leftOffset, rightOffset)
    }
}
#endif

