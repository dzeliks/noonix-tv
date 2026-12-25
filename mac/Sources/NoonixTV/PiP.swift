#if os(iOS)
import Accelerate
import AVKit
import CoreMedia
import Libmpv
import UIKit

/// picture in picture: leaving the app with a video on keeps it in the system's small window. the system
/// floats only its own video layers, and an app out of sight may not use the gpu: while the window is up mpv
/// draws in software (its render api, subtitles included) into sample buffers of the window's size, and
/// goes back to its own picture when the app comes back
@MainActor
final class PiP: NSObject {
    static let shared = PiP()

    /// sits behind the video in the phone's player view, in front only around the switch
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
        var video: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    }
    let surface: Surface = {
        let v = Surface()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .black
        v.video.videoGravity = .resizeAspect
        v.layer.zPosition = -1
        return v
    }()

    private weak var player: MPVPlayer?
    private var controller: AVPictureInPictureController?
    private var suspended: NSKeyValueObservation?
    private var clock: CMTimebase?
    private var drawer: Drawer?
    /// the small window is up (or on its way)
    private(set) var active = false
    /// mpv draws in software for it
    private(set) var soft = false
    /// closed with its x, not opened back into the app
    private var restoring = false

    static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    /// the player's view: the layer has to be on screen for the system to float it
    func attach(_ home: UIView, _ p: MPVPlayer) {
        player = p
        surface.frame = home.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if surface.superview !== home { home.insertSubview(surface, at: 0) }
        guard controller == nil, Self.supported else { return }
        var tb: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &tb)
        clock = tb
        surface.video.controlTimebase = tb
        let c = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: surface.video, playbackDelegate: self))
        c.delegate = self
        controller = c
        // the screen locked with the window up: the sound alone, the picture again once it's seen
        suspended = c.observe(\.isPictureInPictureSuspended, options: [.new]) { [weak self] _, ch in
            let off = ch.newValue ?? false
            Task { @MainActor in
                guard let self, self.active else { return }
                if off { self.player?.hidePicture() } else { self.player?.showPicture() }
            }
        }
        sync()
    }

    /// what plays changed (play, pause, a jump, the end): the window's clock and buttons follow
    func sync() {
        guard let controller, let player else { return }
        let on = player.state == .playing && !player.trailer
        // a tv screen has the picture: nothing to float
        let auto = on && !player.paused && !Cast.shared.screen
        if controller.canStartPictureInPictureAutomaticallyFromInline != auto { controller.canStartPictureInPictureAutomaticallyFromInline = auto }
        if let clock {
            CMTimebaseSetTime(clock, time: CMTime(seconds: max(0, player.exactPosition), preferredTimescale: 1000))
            CMTimebaseSetRate(clock, rate: on && !player.paused ? 1 : 0)
        }
        // something in the layer, at the video's shape: the system won't float an empty one
        if on, !primed { prime() }
        if !on { primed = false }
        controller.invalidatePlaybackState()
        if !on, active, player.state != .opening { controller.stopPictureInPicture() }
    }
    private var primed = false
    private func prime() {
        guard let size = player?.videoShape(), let b = Drawer.buffer(size.width, size.height) else { return }
        primed = true
        CVPixelBufferLockBaseAddress(b, [])
        if let p = CVPixelBufferGetBaseAddress(b) { memset(p, 0, CVPixelBufferGetDataSize(b)) }
        CVPixelBufferUnlockBaseAddress(b, [])
        Drawer.show(b, on: surface.video)
    }

    /// the app is leaving the screen: the window may be coming, and the gpu goes in a moment. true: mpv
    /// draws for the window now (background() leaves the picture on)
    func leaving() -> Bool {
        guard let controller, let player, player.state == .playing, !player.trailer, !Cast.shared.screen else { return false }
        guard active || (controller.canStartPictureInPictureAutomaticallyFromInline && controller.isPictureInPicturePossible) else { return false }
        toSoft()
        return true
    }

    /// back in the app: the window folds into it
    func returned() {
        if active { restoring = true; controller?.stopPictureInPicture() } else { toGPU() }
    }

    private func toSoft() {
        guard !soft, let player, let m = player.mpv else { return }
        if drawer?.mpv != m { drawer = Drawer(m, surface.video) }
        guard let drawer, let shape = player.videoShape() else { return }
        soft = true
        drawer.resize(shape.width, shape.height)
        surface.layer.zPosition = 1
        player.draw(soft: true)
    }

    private func toGPU() {
        guard soft else { return }
        soft = false
        player?.draw(soft: false)
        // the last soft picture covers until mpv's own is there
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            if !soft { surface.layer.zPosition = -1 }
        }
    }

    /// mpv is going away: its render context first
    func drop() { drawer?.close(); drawer = nil; soft = false; surface.layer.zPosition = -1 }
}

extension PiP: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) {
        active = true
        restoring = false
        toSoft()
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        active = false
        Dev.log.info("pip failed: \(error.localizedDescription, privacy: .public)")
        if UIApplication.shared.applicationState == .active { toGPU() } else { player?.hidePicture() }
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        restoring = true
        done(true)
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        active = false
        if restoring || UIApplication.shared.applicationState == .active { restoring = false; toGPU(); return }
        // closed with its x: the video waits where it is
        player?.setPaused(true)
        player?.hidePicture()
    }
}

extension PiP: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) { player?.setPaused(!playing); sync() }
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        guard let d = player?.duration, d > 0 else { return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity) }
        return CMTimeRange(start: .zero, duration: CMTime(seconds: d, preferredTimescale: 1000))
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { player?.paused ?? true }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize s: CMVideoDimensions) {
        guard let shape = player?.videoShape(), s.width > 0 else { return }
        // the window's own size: a 4k film shrunk no further than it's looked at
        let w = min(1280, max(480, Int(s.width)))
        drawer?.resize(w, w * shape.height / max(1, shape.width))
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval by: CMTime, completion: @escaping () -> Void) {
        player?.seek(by: by.seconds)
        completion()
    }
    func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(_ c: AVPictureInPictureController) -> Bool { false }
}

/// mpv's software pictures into the layer, on a queue of their own
private final class Drawer: @unchecked Sendable {
    let mpv: OpaquePointer
    private var ctx: OpaquePointer?
    private let layer: AVSampleBufferDisplayLayer
    private let queue = DispatchQueue(label: "noonix.pip", qos: .userInitiated)
    private var width = 960, height = 540
    private var pool: CVPixelBufferPool?

    init?(_ m: OpaquePointer, _ l: AVSampleBufferDisplayLayer) {
        mpv = m
        layer = l
        var made: OpaquePointer?
        let ok = "sw".withCString { api -> Int32 in
            var p = [mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(mutating: api)), mpv_render_param()]
            return mpv_render_context_create(&made, m, &p)
        }
        guard ok >= 0, let made else { return nil }
        ctx = made
        mpv_render_context_set_update_callback(made, { p in
            guard let p else { return }
            let me = Unmanaged<Drawer>.fromOpaque(p).takeUnretainedValue()
            me.queue.async { me.draw() }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    func resize(_ w: Int, _ h: Int) {
        queue.async {
            let w = max(2, w / 2 * 2), h = max(2, h / 2 * 2)
            guard w != self.width || h != self.height || self.pool == nil else { return }
            self.width = w; self.height = h
            self.pool = Self.pool(w, h)
        }
    }

    /// on the queue, waited for: no picture is being drawn once this is back
    func close() {
        guard let c = ctx else { return }
        mpv_render_context_set_update_callback(c, nil, nil)
        queue.sync { ctx = nil }
        mpv_render_context_free(c)
    }

    private func draw() {
        guard let ctx, mpv_render_context_update(ctx) & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0 else { return }
        var out: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) }
        guard let b = out ?? Self.buffer(width, height) else { return }
        CVPixelBufferLockBaseAddress(b, [])
        var size = [Int32(width), Int32(height)]
        var stride = CVPixelBufferGetBytesPerRow(b)
        let base = CVPixelBufferGetBaseAddress(b)
        let ok = "bgr0".withCString { f in
            size.withUnsafeMutableBufferPointer { s in
                withUnsafeMutablePointer(to: &stride) { st in
                    var p = [mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: UnsafeMutableRawPointer(s.baseAddress)),
                             mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: UnsafeMutableRawPointer(mutating: f)),
                             mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: UnsafeMutableRawPointer(st)),
                             mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: base), mpv_render_param()]
                    return mpv_render_context_render(ctx, &p)
                }
            }
        }
        // the fourth byte is left as it was: a see-through picture in the layer
        var v = vImage_Buffer(data: base, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: stride)
        vImageOverwriteChannelsWithScalar_ARGB8888(255, &v, &v, 0x1, vImage_Flags(kvImageNoFlags))
        CVPixelBufferUnlockBaseAddress(b, [])
        if ok >= 0 { Self.show(b, on: layer) }
    }

    private static let attributes: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:] as [CFString: Any]]
    private static func pool(_ w: Int, _ h: Int) -> CVPixelBufferPool? {
        var p: CVPixelBufferPool?
        let a: [CFString: Any] = attributes.merging([kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey: w,
                                                     kCVPixelBufferHeightKey: h, kCVPixelBufferBytesPerRowAlignmentKey: 64]) { a, _ in a }
        CVPixelBufferPoolCreate(nil, nil, a as CFDictionary, &p)
        return p
    }
    static func buffer(_ w: Int, _ h: Int) -> CVPixelBuffer? {
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &b)
        return b
    }

    static func show(_ b: CVPixelBuffer, on layer: AVSampleBufferDisplayLayer) {
        var f: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: b, formatDescriptionOut: &f)
        guard let f else { return }
        var t = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var s: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: b, formatDescription: f, sampleTiming: &t, sampleBufferOut: &s)
        guard let s else { return }
        // mpv keeps the time: each one shows as it comes
        if let a = CMSampleBufferGetSampleAttachmentsArray(s, createIfNecessary: true), CFArrayGetCount(a) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(a, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let r = layer.sampleBufferRenderer
        if r.status == .failed || r.requiresFlushToResumeDecoding { r.flush() }
        r.enqueue(s)
    }
}
#endif
