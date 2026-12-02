// Cuts a Reel from a JSON edit list: real gameplay (fit inside 1080×1920 on the
// game's background colour), AI shots (native 1080×1920), burned-in captions and
// an end card image. Audio of every segment is kept.
//   swift tools/assemble_reel.swift <edit.json> <out.mp4>
// edit.json: {"segments":[{"file","start","dur","zoom"?,"zoomY"?}],
//             "captions":[{"text","t","dur","pos":"top|mid|bottom","style":"line|card"}],
//             "endCard":{"image","t","dur"}}
import AVFoundation
import AppKit
import QuartzCore

struct Seg: Decodable { let file: String; let start: Double; let dur: Double; let zoom: Double?; let zoomY: Double? }
struct Cap: Decodable { let text: String; let t: Double; let dur: Double; let pos: String; let style: String?; let y: Double?; let size: Double? }
struct End: Decodable { let image: String; let t: Double; let dur: Double }
struct Edit: Decodable { let segments: [Seg]; let captions: [Cap]; let endCard: End? }

let args = CommandLine.arguments
let edit = try JSONDecoder().decode(Edit.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let out = URL(fileURLWithPath: args[2])
try? FileManager.default.removeItem(at: out)

let W: CGFloat = 1080, H: CGFloat = 1920
let bg = CGColor(red: 0.043, green: 0.027, blue: 0.086, alpha: 1)
let comp = AVMutableComposition()
let vTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
let aTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
var instructions: [AVMutableVideoCompositionInstruction] = []
var cursor = CMTime.zero
let ts: CMTimeScale = 600

for s in edit.segments {
    let asset = AVURLAsset(url: URL(fileURLWithPath: s.file))
    let src = asset.tracks(withMediaType: .video)[0]
    let range = CMTimeRange(start: CMTime(seconds: s.start, preferredTimescale: ts), duration: CMTime(seconds: s.dur, preferredTimescale: ts))
    try vTrack.insertTimeRange(range, of: src, at: cursor)
    if let a = asset.tracks(withMediaType: .audio).first { try aTrack.insertTimeRange(range, of: a, at: cursor) }
    let size = src.naturalSize.applying(src.preferredTransform)
    let sw = abs(size.width), sh = abs(size.height)
    var k = min(W / sw, H / sh) * CGFloat(s.zoom ?? 1)
    if s.zoom == nil && abs(sw / sh - W / H) < 0.01 { k = W / sw }
    let fy = CGFloat(s.zoomY ?? 0.5)  // which part of the source stays centred when zoomed
    let tx = (W - sw * k) / 2
    // render coordinates are top-left based: fy = fraction from the top of the source
    let ty = sh * k <= H ? (H - sh * k) / 2 : min(0, max(H - sh * k, H / 2 - sh * k * fy))
    let li = AVMutableVideoCompositionLayerInstruction(assetTrack: vTrack)
    li.setTransform(src.preferredTransform.concatenating(CGAffineTransform(scaleX: k, y: k)).concatenating(CGAffineTransform(translationX: tx, y: ty)), at: cursor)
    let ins = AVMutableVideoCompositionInstruction()
    ins.timeRange = CMTimeRange(start: cursor, duration: range.duration)
    ins.backgroundColor = bg
    ins.layerInstructions = [li]
    instructions.append(ins)
    cursor = cursor + range.duration
}

let vc = AVMutableVideoComposition()
vc.renderSize = CGSize(width: W, height: H)
vc.frameDuration = CMTime(value: 1, timescale: 30)
vc.instructions = instructions

// --- overlays (Core Animation: origin bottom-left) ---
let parent = CALayer(); parent.frame = CGRect(x: 0, y: 0, width: W, height: H)
let videoLayer = CALayer(); videoLayer.frame = parent.frame
parent.addSublayer(videoLayer)

func rounded(_ size: CGFloat, _ w: NSFont.Weight) -> NSFont {
    let f = NSFont.systemFont(ofSize: size, weight: w)
    return NSFont(descriptor: f.fontDescriptor.withDesign(.rounded) ?? f.fontDescriptor, size: size) ?? f
}
func show(_ l: CALayer, _ t: Double, _ d: Double) {
    l.opacity = 0
    let a = CAKeyframeAnimation(keyPath: "opacity")
    a.values = [0, 1, 1, 0]; a.keyTimes = [0, 0.04, 0.96, 1]
    a.beginTime = AVCoreAnimationBeginTimeAtZero + t; a.duration = d
    a.isRemovedOnCompletion = false; a.fillMode = .both
    l.add(a, forKey: "op")
}
for c in edit.captions {
    let card = c.style == "card"
    let font = rounded(CGFloat(c.size ?? (card ? 74 : 64)), .heavy)
    let para = NSMutableParagraphStyle(); para.alignment = .center
    let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.9); shadow.shadowBlurRadius = 10
    let attr = NSAttributedString(string: c.text, attributes: [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: para, .strokeColor: NSColor.black, .strokeWidth: -3.0, .shadow: shadow])
    let maxW = W - 120
    let box = attr.boundingRect(with: CGSize(width: maxW, height: 1000), options: [.usesLineFragmentOrigin])
    let h = ceil(box.height) + 40, w = min(maxW, ceil(box.width)) + 60
    let y: CGFloat = c.y.map { CGFloat($0) } ?? (c.pos == "top" ? H - 330 - h : (c.pos == "mid" ? (H - h) / 2 : 600))  // y: distance from the bottom edge; default bottom clears the Reels UI
    // CATextLayer does not draw during offline export; render the caption to a bitmap.
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w), pixelsHigh: Int(h), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    if card {
        NSColor(white: 0, alpha: 0.55).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w, height: h), xRadius: 26, yRadius: 26).fill()
    }
    attr.draw(with: NSRect(x: 30, y: 20, width: w - 60, height: h - 40), options: [.usesLineFragmentOrigin])
    NSGraphicsContext.restoreGraphicsState()
    let holder = CALayer(); holder.frame = CGRect(x: (W - w) / 2, y: y, width: w, height: h)
    holder.contents = rep.cgImage
    show(holder, c.t, c.dur)
    parent.addSublayer(holder)
}
if let e = edit.endCard, let img = NSImage(contentsOfFile: e.image) {
    let l = CALayer(); l.frame = parent.frame
    l.contents = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
    l.opacity = 0
    let a = CAKeyframeAnimation(keyPath: "opacity")
    a.values = [0, 1, 1]; a.keyTimes = [0, 0.12, 1]
    a.beginTime = AVCoreAnimationBeginTimeAtZero + e.t; a.duration = e.dur
    a.isRemovedOnCompletion = false; a.fillMode = .both
    l.add(a, forKey: "op")
    parent.addSublayer(l)
}
vc.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)

let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality)!
ex.outputURL = out; ex.outputFileType = .mp4; ex.videoComposition = vc
let sem = DispatchSemaphore(value: 0)
ex.exportAsynchronously { sem.signal() }
sem.wait()
print("export status \(ex.status.rawValue) \(ex.error?.localizedDescription ?? "") duration \(cursor.seconds)s -> \(out.path)")
