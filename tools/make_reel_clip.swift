// Assembles a Godot movie-maker PNG sequence (+ its WAV, if present) into an
// H.264/AAC .mp4 at the frames' native size, 30 fps — raw footage for editing.
//   swift tools/make_reel_clip.swift <frames dir> <out.mp4>
import AVFoundation
import AppKit

let args = CommandLine.arguments
let dir = URL(fileURLWithPath: args[1])
let out = URL(fileURLWithPath: args[2])
try? FileManager.default.removeItem(at: out)
let all = try FileManager.default.contentsOfDirectory(atPath: dir.path)
let files = all.filter { $0.hasSuffix(".png") }.sorted()
let wav = all.first { $0.hasSuffix(".wav") }.map { dir.appendingPathComponent($0) }

let first = NSImage(contentsOf: dir.appendingPathComponent(files[0]))!
let firstCG = first.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let size = CGSize(width: firstCG.width / 2 * 2, height: firstCG.height / 2 * 2)

let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000]])
input.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
    kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
writer.add(input)

var audioInput: AVAssetWriterInput?
var audioReader: AVAssetReader?
var audioOut: AVAssetReaderTrackOutput?
if let wav = wav {
    let asset = AVURLAsset(url: wav)
    if let track = asset.tracks(withMediaType: .audio).first {
        let r = try AVAssetReader(asset: asset)
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
        r.add(o)
        let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2,
            AVSampleRateKey: 44100, AVEncoderBitRateKey: 192_000])
        ai.expectsMediaDataInRealTime = false
        writer.add(ai)
        audioInput = ai; audioReader = r; audioOut = o
    }
}

writer.startWriting()
writer.startSession(atSourceTime: .zero)
audioReader?.startReading()

func pumpAudio(until t: Double) {
    guard let ai = audioInput, let o = audioOut else { return }
    while ai.isReadyForMoreMediaData {
        guard let sb = o.copyNextSampleBuffer() else { ai.markAsFinished(); audioInput = nil; return }
        ai.append(sb)
        if CMSampleBufferGetPresentationTimeStamp(sb).seconds > t { return }
    }
}

for (i, f) in files.enumerated() {
    autoreleasepool {
        guard let img = NSImage(contentsOf: dir.appendingPathComponent(f)),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        while !input.isReadyForMoreMediaData { pumpAudio(until: Double(i) / 30.0 + 1); usleep(500) }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
        CVPixelBufferLockBaseAddress(pb!, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb!), width: Int(size.width), height: Int(size.height),
                            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb!),
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(origin: .zero, size: size))
        CVPixelBufferUnlockBaseAddress(pb!, [])
        adaptor.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
        pumpAudio(until: Double(i) / 30.0 + 1)
    }
}
input.markAsFinished()
while audioInput != nil { pumpAudio(until: .infinity); usleep(500) }
let sem = DispatchSemaphore(value: 0)
writer.finishWriting { sem.signal() }
sem.wait()
print("wrote \(files.count) frames \(Int(size.width))x\(Int(size.height)) audio=\(wav != nil) -> \(out.path) status \(writer.status.rawValue) \(writer.error?.localizedDescription ?? "")")
