import CoreMedia
import CoreImage
#if canImport(ScreenCaptureKit)
@preconcurrency import ScreenCaptureKit
#endif
import WebRTC

/// The sample queue overwrites a single slot. Slow encoding never creates a
/// backlog of old screenshots. A static screen can be sent again after ICE.
final class LiveFrames: NSObject, @unchecked Sendable {
    private let lock = NSLock()
    private var latest: CVPixelBuffer?
    private var received = Date.distantPast
    private static let encoder = CIContext(options: [.cacheIntermediates: false])

    /// Context for the planner only. Never treat video pixels as tap
    /// coordinates. Do not consume WebRTC's pending frame or wait for a new one.
    func referenceImage(since read: Date) -> Data? {
        let snapshot: (CVPixelBuffer, Int)? = lock.withLock {
            guard let latest, stopped == nil, pausedAt == nil,
                  received >= read, resizedAt <= read else { return nil }
            return (latest, generation)
        }
        guard let (buffer, version) = snapshot else { return nil }
        let jpeg = Self.encoder.jpegRepresentation(of: CIImage(cvPixelBuffer: buffer),
            colorSpace: CGColorSpaceCreateDeviceRGB(), options: [:])
        return revision == version ? jpeg : nil
    }

    private var changed = false
    private var pausedAt: TimeInterval?
    private var dimensions: (Int, Int)?
    private var contentSize: CGSize?
    private var resizedAt = Date.distantPast
    private var generation = 0

    func layoutChanged(since date: Date) -> Bool { lock.withLock { resizedAt > date } }
    private static let grace: TimeInterval = 3

    // App switches can temporarily suspend display output. Release the old
    // surface immediately. Neither idle nor another pause restarts the clock.
    func pause(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lock.withLock {
            guard stopped == nil, pausedAt == nil else { return }
            latest = nil
            changed = false
            pausedAt = now
            generation += 1
        }
    }

    func expirePause(now: TimeInterval) {
        lock.withLock {
            if let pausedAt, now - pausedAt >= Self.grace, stopped == nil { stopped = .pauseTimeout }
        }
    }

    var revision: Int? { lock.withLock { stopped == nil && pausedAt == nil ? generation : nil } }
    private var stopped: LiveFailure?
    private var lastSent: TimeInterval = -.infinity

    func invalidate(_ reason: LiveFailure = .capture) {
        lock.withLock { stopped = stopped ?? reason; latest = nil }
    }

    var failure: LiveFailure? { lock.withLock { stopped } }

    func store(_ frame: CVPixelBuffer, content: CGSize? = nil, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard RTCCVPixelBuffer.supportedPixelFormats().contains(NSNumber(value: CVPixelBufferGetPixelFormatType(frame)))
        else { invalidate(); return }
        lock.withLock {
            guard stopped == nil else { return }
            if let pausedAt, now - pausedAt >= Self.grace {
                stopped = .pauseTimeout
                return
            }
            let size = (CVPixelBufferGetWidth(frame), CVPixelBufferGetHeight(frame))
            // A fold or rotation can change the active content rectangle
            // even if the encoder continues receiving fixed-size buffers.
            let area = content.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
            if let dimensions, dimensions != size || (area != nil && contentSize != nil && area != contentSize) {
                generation += 1
                resizedAt = Date()
                latest = nil
            }
            if let area { contentSize = area }
            dimensions = size
            pausedAt = nil
            latest = frame
            received = Date()
            changed = true
        }
    }

    var valid: Bool { lock.withLock { stopped == nil } }
    var ready: Bool { lock.withLock { stopped == nil && latest != nil } }

    func next(now: TimeInterval) -> CVPixelBuffer? {
        lock.withLock {
            guard stopped == nil, changed || now - lastSent >= 1 else { return nil }
            changed = false
            lastSent = now
            return latest
        }
    }
}

#if canImport(ScreenCaptureKit)
extension LiveFrames: SCStreamOutput, SCStreamDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) { invalidate() }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
            as? [[SCStreamFrameInfo: Any]]
        if let value = info?.first?[.status] as? Int, let status = SCFrameStatus(rawValue: value) {
            switch status {
            case .complete, .started: break
            case .idle: return
            case .suspended, .blank: pause(); return
            default: invalidate(); return
            }
        }
        guard sample.isValid, let frame = sample.imageBuffer else { return }
        let rect = (info?.first?[.contentRect] as? CGRect) ??
            (info?.first?[.contentRect] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
        store(frame, content: rect?.integral.size)
    }
}

@MainActor
final class LiveScreen: NSObject, SCContentSharingPickerObserver {
    let frames = LiveFrames()
    var capturing: Bool { stream?.isCapturing == true }
    private let picker = SCContentSharingPicker.shared
    private var stream: SCStream?
    private var selection: SCContentFilter?
    var selected: (() -> Void)?
    var ended: ((LiveFailure?) -> Void)?

    func present() throws {
        guard picker.isAvailable else { throw LiveFailure.unavailable }
        picker.add(self)
        picker.defaultConfiguration = SCContentSharingPickerConfiguration()
        picker.isActive = true
        picker.present(using: .display)
    }

    func start() async throws {
        guard let filter = selection, filter.style == .display else { throw LiveFailure.unavailable }
        let config = SCStreamConfiguration()
        config.capturesAudio = false
        let size = filter.contentRect.size
        if size.width > 0, size.height > 0 {
            let scale = 1280 / max(size.width, size.height)
            config.width = max(2, Int(size.width * scale / 2) * 2)
            config.height = max(2, Int(size.height * scale / 2) * 2)
        }
        let capture = SCStream(filter: filter, configuration: config, delegate: frames)
        stream = capture
        try capture.addStreamOutput(frames, type: .screen, sampleHandlerQueue: DispatchQueue(label: "dive.screen"))
        try await capture.startCapture()
        if Task.isCancelled {
            try? await capture.stopCapture()
            throw CancellationError()
        }
    }

    func stop() {
        selected = nil
        ended = nil
        picker.remove(self)
        picker.isActive = false
        frames.invalidate()
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let selected, stream == nil else { ended?(.capture); return }
            self.selected = nil
            selection = filter
            selected()
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { [weak self] in self?.ended?(nil) }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { [weak self] in self?.ended?(.unavailable) }
    }
}

#else
// ScreenCaptureKit isn't present in the iPhone simulator SDK.
@MainActor
final class LiveScreen {
    let frames = LiveFrames()
    var selected: (() -> Void)?
    var ended: ((LiveFailure?) -> Void)?
    var capturing: Bool { false }
    func present() throws { throw LiveFailure.unavailable }
    func start() async throws { throw LiveFailure.unavailable }
    func stop() { frames.invalidate() }
}
#endif
