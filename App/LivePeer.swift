import AVFoundation
import WebRTC

/// One offer and one peer per user-approved session. The API key is used only
/// for HTTPS signaling. Media and the ordered events channel use the peer.
@MainActor
final class LivePeer: NSObject {
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        let configuration = RTCAudioSessionConfiguration.webRTC()
        configuration.categoryOptions = [.defaultToSpeaker, .allowBluetoothHFP]
        RTCAudioSessionConfiguration.setWebRTC(configuration)
        return RTCPeerConnectionFactory(encoderFactory: RTCVideoEncoderFactoryH264(),
                                        decoderFactory: RTCVideoDecoderFactoryH264())
    }()

    var onEvent: ((LiveEvent) -> Void)?
    var onFailure: (() -> Void)?
    private var peer: RTCPeerConnection?
    private var channel: RTCDataChannel?
    private var microphone: RTCAudioTrack?
    private var video: RTCVideoTrack?
    private let source = factory.videoSource(forScreenCast: true)
    private lazy var capturer = RTCVideoCapturer(delegate: source)
    private let audio = RTCAudioSession.sharedInstance()
    private(set) var enabled = false

    func makeOffer() async throws -> String {
        audio.useManualAudio = true
        audio.isAudioEnabled = false
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let factory = Self.factory
        guard let pc = factory.peerConnection(with: config, constraints: constraints, delegate: self)
        else { throw LiveFailure.connection }
        peer = pc
        let mic = factory.audioTrack(withTrackId: "voice")
        mic.isEnabled = false
        microphone = mic
        guard pc.add(mic, streamIds: ["dive"]) != nil else { throw LiveFailure.connection }
        let track = factory.videoTrack(with: source, trackId: "screen")
        video = track
        track.isEnabled = false
        let options = RTCRtpTransceiverInit()
        options.direction = .sendOnly
        options.streamIds = ["dive"]
        guard pc.addTransceiver(with: track, init: options) != nil else { throw LiveFailure.video }
        let settings = RTCDataChannelConfiguration()
        settings.isOrdered = true
        guard let events = pc.dataChannel(forLabel: "oai-events", configuration: settings)
        else { throw LiveFailure.connection }
        channel = events
        events.delegate = self
        let description = try await pc.offer(for: constraints)
        try Task.checkCancellation()
        try await pc.setLocalDescription(description)
        for _ in 0..<120 {
            if pc.iceGatheringState == .complete { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
        guard pc.iceGatheringState == .complete, let offer = pc.localDescription?.sdp, peer === pc else { throw LiveFailure.connection }
        return offer
    }

    func connect(key: String, actions: Bool) async throws {
        let offer = try await makeOffer()
        let request = try LiveAPI.request(key: key, offer: offer, actions: actions)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request, delegate: NoRedirects())
        try Task.checkCancellation()
        guard let peer, let http = response as? HTTPURLResponse else { throw LiveFailure.connection }
        let answer = try LiveAPI.answer(data: data, status: http.statusCode)
        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer))
    }

    func enableMedia() {
        guard peer != nil else { return }
        enabled = true
        video?.isEnabled = true
        microphone?.isEnabled = true
        audio.isAudioEnabled = true
    }

    func frame(_ buffer: CVPixelBuffer) {
        guard enabled else { return }
        let frame = RTCVideoFrame(buffer: RTCCVPixelBuffer(pixelBuffer: buffer), rotation: ._0,
                                  timeStampNs: Int64(DispatchTime.now().uptimeNanoseconds))
        source.capturer(capturer, didCapture: frame)
    }

    func sentVideoBytes() async -> Int {
        guard let peer else { return 0 }
        let report = await peer.statistics()
        return report.statistics.values.reduce(0) { total, stat in
            guard stat.type == "outbound-rtp", stat.values["kind"] as? String == "video",
                  let bytes = stat.values["bytesSent"] as? NSNumber else { return total }
            return total + bytes.intValue
        }
    }

    /// Loudness of the microphone and the reply, from 0 to 1, for the on-screen form only.
    func levels() async -> (microphone: Double, reply: Double) {
        guard enabled, let peer else { return (0, 0) }
        let report = await peer.statistics()
        var microphone = 0.0, reply = 0.0
        for stat in report.statistics.values where stat.values["kind"] as? String == "audio" {
            guard let level = (stat.values["audioLevel"] as? NSNumber)?.doubleValue else { continue }
            if stat.type == "media-source" { microphone = max(microphone, level) }
            if stat.type == "inbound-rtp" { reply = max(reply, level) }
        }
        return (microphone, reply)
    }

    func report(_ id: String, _ message: String) {
        if !send(["type": "session.commentary.append", "event_id": "event_\(UUID().uuidString)",
                  "delegation_id": id, "content": String(message.prefix(800))]) { onFailure?() }
    }

    private func send(_ object: [String: String]) -> Bool {
        guard let channel, channel.readyState == .open,
              let data = try? JSONSerialization.data(withJSONObject: object) else { return false }
        return channel.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    func close() {
        onFailure = nil
        onEvent = nil
        enabled = false
        microphone?.isEnabled = false
        video?.isEnabled = false
        audio.isAudioEnabled = false
        let closing = send(["type": "session.close"])
        channel?.delegate = nil
        peer?.delegate = nil
        if closing, let peer {
            // Leave the data transport time to flush after the media sources stop.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                peer.close()
            }
        } else {
            peer?.close()
        }
        peer = nil
        channel = nil
        microphone = nil
        video = nil
    }
}

extension LivePeer: RTCPeerConnectionDelegate, RTCDataChannelDelegate {
    nonisolated func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard let event = try? JSONDecoder().decode(LiveEvent.self, from: buffer.data) else { return }
        DispatchQueue.main.async { [weak self] in self?.onEvent?(event) }
    }

    nonisolated func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        if channel.readyState == .closing || channel.readyState == .closed { failed() }
    }

    nonisolated private func failed() {
        DispatchQueue.main.async { [weak self] in self?.onFailure?() }
    }

    nonisolated func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCIceConnectionState) {
        if state == .failed || state == .closed || state == .disconnected { failed() }
    }
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCSignalingState) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCIceGatheringState) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    nonisolated func peerConnectionShouldNegotiate(_ pc: RTCPeerConnection) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    nonisolated func peerConnection(_ pc: RTCPeerConnection, didOpen channel: RTCDataChannel) {}
}
