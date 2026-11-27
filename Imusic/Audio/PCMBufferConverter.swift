import AVFoundation
import Foundation

/// Converts an AVAssetReader CMSampleBuffer into a non-interleaved float32 PCM buffer.
enum PCMBufferConverter {
    static func buffer(from sampleBuffer: CMSampleBuffer, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return nil }

        let channels = Int(format.channelCount)
        let listSize = MemoryLayout<AudioBufferList>.size + (channels - 1) * MemoryLayout<AudioBuffer>.size
        let raw = UnsafeMutableRawPointer.allocate(byteCount: listSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        let list = raw.assumingMemoryBound(to: AudioBufferList.self)
        list.pointee.mNumberBuffers = UInt32(channels)

        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: list,
            bufferListSize: listSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr, blockBuffer != nil, let data = pcm.floatChannelData else { return nil }

        let buffers = UnsafeMutableAudioBufferListPointer(list)
        for channel in 0..<min(channels, buffers.count) {
            guard let source = buffers[channel].mData else { continue }
            let count = min(Int(frames), Int(buffers[channel].mDataByteSize) / MemoryLayout<Float>.size)
            memcpy(data[channel], source, count * MemoryLayout<Float>.size)
        }
        pcm.frameLength = AVAudioFrameCount(frames)
        return pcm
    }
}
