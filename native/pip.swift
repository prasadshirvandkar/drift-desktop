// Image dans l'image du système (AVKit) pour Drift : src/main/pip.js lance ce programme
// et lui envoie, sur l'entrée standard, les images de la vidéo (déjà réduites) et l'état
// de lecture. Il les montre dans la fenêtre d'image dans l'image de macOS et renvoie,
// sur la sortie standard, une ligne JSON par geste fait dans cette fenêtre.
//
// Entrée : messages [type u32][longueur u32][contenu], petit-boutiste.
//   1 image : largeur u32, hauteur u32, puis les pixels RGBA ;
//   2 état  : JSON { paused, time, duration } (duration < 0 : en direct) ;
//   3 arrêt.
// Sortie : {"ev":"started"|"play"|"pause"|"skip"|"restore"|"stopped"|"failed", ...}
// Fin de l'entrée (Drift fermé) : le programme s'arrête.
import AppKit
import AVKit
import AVFoundation
import CoreMedia
import Accelerate

func emit(_ obj: [String: Any]) {
  guard let data = try? JSONSerialization.data(withJSONObject: obj), var line = String(data: data, encoding: .utf8) else { return }
  line += "\n"
  FileHandle.standardOutput.write(line.data(using: .utf8)!)
}

final class Pip: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
  let layer = AVSampleBufferDisplayLayer()
  var controller: AVPictureInPictureController!
  var window: NSWindow!
  var possible: NSKeyValueObservation?
  var paused = false
  var time = 0.0
  var duration = -1.0
  var hasFrame = false
  var requested = false
  var stopping = false

  func setup() {
    // The source layer lives in a tiny window the user never sees; macOS draws the PiP window itself.
    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 32, height: 18), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.ignoresMouseEvents = true
    window.alphaValue = 0.01
    window.level = .normal
    let view = NSView(frame: window.contentView!.bounds)
    view.wantsLayer = true
    layer.frame = view.bounds
    layer.videoGravity = .resizeAspect
    view.layer!.addSublayer(layer)
    window.contentView = view
    window.orderBack(nil)
    let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
    controller = AVPictureInPictureController(contentSource: source)
    controller.delegate = self
    possible = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] _, _ in self?.startIfReady() }
  }

  func startIfReady() {
    guard !requested, hasFrame, controller.isPictureInPicturePossible else { return }
    requested = true
    controller.startPictureInPicture()
  }

  func frame(width w: Int, height h: Int, pixels: Data) {
    guard w > 0, h > 0, pixels.count >= w * h * 4 else { return }
    var pb: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
    guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs, &pb) == kCVReturnSuccess, let buf = pb else { return }
    CVPixelBufferLockBaseAddress(buf, [])
    pixels.withUnsafeBytes { raw in
      var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: raw.baseAddress!), height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
      var dst = vImage_Buffer(data: CVPixelBufferGetBaseAddress(buf), height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: CVPixelBufferGetBytesPerRow(buf))
      let rgbaToBgra: [UInt8] = [2, 1, 0, 3]
      vImagePermuteChannels_ARGB8888(&src, &dst, rgbaToBgra, vImage_Flags(kvImageNoFlags))
    }
    CVPixelBufferUnlockBaseAddress(buf, [])
    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buf, formatDescriptionOut: &format)
    guard let fmt = format else { return }
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buf, formatDescription: fmt, sampleTiming: &timing, sampleBufferOut: &sample)
    guard let sb = sample else { return }
    if let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(atts) > 0 {
      let dict = unsafeBitCast(CFArrayGetValueAtIndex(atts, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    if #available(macOS 14.0, *) {
      if layer.sampleBufferRenderer.status == .failed { layer.sampleBufferRenderer.flush() }
      layer.sampleBufferRenderer.enqueue(sb)
    } else {
      if layer.status == .failed { layer.flush() }
      layer.enqueue(sb)
    }
    if !hasFrame { hasFrame = true; startIfReady() }
  }

  func state(_ json: Data) {
    guard let o = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return }
    paused = (o["paused"] as? Bool) ?? paused
    time = (o["time"] as? Double) ?? time
    duration = (o["duration"] as? Double) ?? duration
    controller.invalidatePlaybackState()
  }

  func stop() {
    stopping = true
    if controller.isPictureInPictureActive { controller.stopPictureInPicture() } else { exit(0) }
  }

  // --- AVPictureInPictureSampleBufferPlaybackDelegate ---------------------------------------
  func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {
    paused = !playing
    emit(["ev": playing ? "play" : "pause"])
  }
  func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
    if duration <= 0 { return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity) }
    let now = CMClockGetTime(CMClockGetHostTimeClock()).seconds
    return CMTimeRange(start: CMTime(seconds: now - time, preferredTimescale: 600), duration: CMTime(seconds: duration, preferredTimescale: 600))
  }
  func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { paused }
  func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize size: CMVideoDimensions) {}
  func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval interval: CMTime, completion: @escaping () -> Void) {
    emit(["ev": "skip", "by": interval.seconds])
    completion()
  }

  // --- AVPictureInPictureControllerDelegate -------------------------------------------------
  func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { emit(["ev": "started"]) }
  func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
    emit(["ev": "failed", "error": error.localizedDescription])
    exit(1)
  }
  func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void) {
    if !stopping { emit(["ev": "restore"]) }
    completion(true)
  }
  func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
    emit(["ev": "stopped"])
    exit(0)
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let pip = Pip()
pip.setup()

// Lecture de l'entrée standard, hors du fil principal ; chaque message y est ensuite traité.
Thread.detachNewThread {
  let input = FileHandle.standardInput
  func read(_ n: Int) -> Data? {
    var out = Data()
    while out.count < n {
      let chunk = input.readData(ofLength: n - out.count)
      if chunk.isEmpty { return nil }
      out.append(chunk)
    }
    return out
  }
  let u32 = { (d: Data, at: Int) -> Int in Int(d.subdata(in: at..<at + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }) }
  while let head = read(8) {
    let type = u32(head, 0)
    let length = u32(head, 4)
    guard length <= 64 << 20, let body = length > 0 ? read(length) : Data() else { break }
    DispatchQueue.main.async {
      switch type {
      case 1 where body.count >= 8: pip.frame(width: u32(body, 0), height: u32(body, 4), pixels: body.subdata(in: 8..<body.count))
      case 2: pip.state(body)
      case 3: pip.stop()
      default: break
      }
    }
  }
  DispatchQueue.main.async { pip.stop() }
}

app.run()
