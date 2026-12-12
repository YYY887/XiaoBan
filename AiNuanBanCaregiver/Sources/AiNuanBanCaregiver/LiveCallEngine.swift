import AudioToolbox
@preconcurrency import AVFoundation
import Combine
import CoreImage
import CoreVideo
import Foundation
import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class LiveCallEngine: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var isConnected = false
    @Published var isMuted = false
    @Published var isVideoEnabled = false
    @Published var remoteVideoImage: UIImage?
    @Published var captureSession: AVCaptureSession?

    private var wsTask: URLSessionWebSocketTask?
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var playFormat: AVAudioFormat?
    private var receiveTask: Task<Void, Never>?

    private let videoQueue = DispatchQueue(label: "ai.nuanban.cg.video")
    private let audioSetupQueue = DispatchQueue(label: "ai.nuanban.cg.audioSetup")
    nonisolated(unsafe) private var lastFrameSentAt: CFAbsoluteTime = 0
    nonisolated(unsafe) private var isSendingVideoFrame = false
    private let ciContext = CIContext()

    func start(baseURL: String, elderId: String, onRemoteHangup: @escaping @MainActor () -> Void) {
        stop()

        let wsBase = baseURL
            .replacingOccurrences(of: "https://", with: "wss://")
            .replacingOccurrences(of: "http://", with: "ws://")
        let cleanBase = wsBase.hasSuffix("/") ? String(wsBase.dropLast()) : wsBase
        guard let url = URL(string: "\(cleanBase)/ws/call/\(elderId)/caregiver") else { return }

        let task = URLSession.shared.webSocketTask(with: url)
        task.resume()
        wsTask = task
        isConnected = true

        sendJSON(["type": "callee-ready"])
        startReceiving(onRemoteHangup: onRemoteHangup)

        audioSetupQueue.async { [weak self] in
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try? session.setActive(true)
            Task { @MainActor [weak self] in
                guard let self, self.isConnected else { return }
                self.setupAudioEngine()
            }
        }
    }

    private func setupAudioEngine() {
        let eng = AVAudioEngine()
        let pNode = AVAudioPlayerNode()
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false) else {
            return
        }
        eng.attach(pNode)
        eng.connect(pNode, to: eng.mainMixerNode, format: targetFormat)

        let inputNode = eng.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard let int16Format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: hwFormat, to: int16Format) else {
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: hwFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let frameCap = AVAudioFrameCount(Double(buffer.frameLength) * (16000.0 / hwFormat.sampleRate)) + 1
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: int16Format, frameCapacity: frameCap) else { return }

            var error: NSError?
            var consumed = false
            converter.convert(to: outBuf, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }

            if error == nil, let ch = outBuf.int16ChannelData?[0], outBuf.frameLength > 0 {
                let data = Data(bytes: ch, count: Int(outBuf.frameLength) * 2)
                let b64 = data.base64EncodedString()
                Task { @MainActor in
                    guard !self.isMuted else { return }
                    self.sendJSON(["type": "audio_chunk", "data": b64])
                }
            }
        }

        do {
            try eng.start()
            pNode.play()
            engine = eng
            playerNode = pNode
            playFormat = targetFormat
        } catch {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.isConnected, self.engine == nil else { return }
                try? eng.start()
                pNode.play()
                self.engine = eng
                self.playerNode = pNode
                self.playFormat = targetFormat
            }
        }
    }

    func toggleVideo() {
        if isVideoEnabled {
            stopVideoCapture()
        } else {
            startVideoCapture()
        }
    }

    private func startVideoCapture() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted {
                    Task { @MainActor in
                        self.startVideoCapture()
                    }
                }
            }
            return
        }
        guard status == .authorized else { return }

        let session = AVCaptureSession()
        session.sessionPreset = .vga640x480

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(output) { session.addOutput(output) }
        if let conn = output.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if conn.isVideoRotationAngleSupported(90) {
                    conn.videoRotationAngle = 90
                }
            } else if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
            conn.isVideoMirrored = true
        }

        captureSession = session
        isVideoEnabled = true
        videoQueue.async { session.startRunning() }
        sendJSON(["type": "video_state", "enabled": true])
    }

    private func stopVideoCapture() {
        let session = captureSession
        captureSession = nil
        isVideoEnabled = false
        videoQueue.async { session?.stopRunning() }
        sendJSON(["type": "video_state", "enabled": false])
    }

    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CFAbsoluteTimeGetCurrent()
        guard !isSendingVideoFrame, now - lastFrameSentAt >= 0.075 else { return }
        guard let pixelBuf = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var ciImage = CIImage(cvPixelBuffer: pixelBuf)
        let w = ciImage.extent.width
        if w > 320 {
            let s = 320.0 / w
            ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: s, y: s))
        }
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        let uiImage = UIImage(cgImage: cgImage)
        guard let jpeg = uiImage.jpegData(compressionQuality: 0.28) else { return }

        lastFrameSentAt = now
        isSendingVideoFrame = true
        let b64 = jpeg.base64EncodedString()
        Task { @MainActor in
            defer { self.isSendingVideoFrame = false }
            guard self.isVideoEnabled, let task = self.wsTask else { return }
            if let data = try? JSONSerialization.data(withJSONObject: ["type": "video_frame", "data": b64]),
               let str = String(data: data, encoding: .utf8) {
                try? await task.send(.string(str))
            }
        }
    }

    private func startReceiving(onRemoteHangup: @escaping @MainActor () -> Void) {
        receiveTask = Task { [weak self] in
            while let self, let task = self.wsTask, !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    if case .string(let text) = message,
                       let data = text.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let type = obj["type"] as? String {
                        if type == "audio_chunk", let b64 = obj["data"] as? String {
                            self.playIncomingPcm16(base64: b64)
                        } else if type == "video_frame", let b64 = obj["data"] as? String,
                                  let imgData = Data(base64Encoded: b64),
                                  let img = UIImage(data: imgData) {
                            self.remoteVideoImage = img
                        } else if type == "video_state", let enabled = obj["enabled"] as? Bool, !enabled {
                            self.remoteVideoImage = nil
                        } else if type == "hangup" {
                            self.stop()
                            onRemoteHangup()
                            break
                        }
                    }
                } catch {
                    break
                }
            }
        }
    }

    private func playIncomingPcm16(base64: String) {
        guard let raw = Data(base64Encoded: base64),
              let fmt = playFormat,
              let pNode = playerNode else { return }
        let sampleCount = raw.count / 2
        guard sampleCount > 0,
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(sampleCount)),
              let floatPtr = buf.floatChannelData?[0] else { return }

        buf.frameLength = AVAudioFrameCount(sampleCount)
        raw.withUnsafeBytes { ptr in
            guard let int16Ptr = ptr.bindMemory(to: Int16.self).baseAddress else { return }
            for i in 0..<sampleCount {
                floatPtr[i] = Float(int16Ptr[i]) / 32768.0
            }
        }
        pNode.scheduleBuffer(buf, completionHandler: nil)
    }

    private func sendJSON(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else { return }
        wsTask?.send(.string(str)) { _ in }
    }

    func toggleMute() { isMuted.toggle() }

    func sendHangupAndStop() {
        sendJSON(["type": "hangup"])
        stop()
    }

    func stop() {
        stopVideoCapture()
        remoteVideoImage = nil
        receiveTask?.cancel()
        receiveTask = nil
        engine?.inputNode.removeTap(onBus: 0)
        playerNode?.stop()
        engine?.stop()
        engine = nil
        playerNode = nil
        playFormat = nil
        wsTask?.cancel(with: .normalClosure, reason: nil)
        wsTask = nil
        isConnected = false
        isMuted = false

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}

struct LocalCameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.previewLayer.session = session
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

@MainActor
final class CaregiverVoiceRecorder: ObservableObject {
    @Published var isRecording = false
    private var recorder: AVAudioRecorder?
    private var recordURL: URL?

    func start() {
        guard !isRecording else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cg_voice_\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        if let rec = try? AVAudioRecorder(url: url, settings: settings) {
            rec.prepareToRecord()
            rec.record()
            recorder = rec
            recordURL = url
            isRecording = true
        }
    }

    func stopAndReadData() -> Data? {
        guard isRecording else { return nil }
        recorder?.stop()
        recorder = nil
        isRecording = false
        guard let url = recordURL else { return nil }
        let data = try? Data(contentsOf: url)
        try? FileManager.default.removeItem(at: url)
        recordURL = nil
        return data
    }
}

@MainActor
final class RingtonePlayer {
    static let shared = RingtonePlayer()
    private var player: AVAudioPlayer?

    func startRinging() {
        if player?.isPlaying == true { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setActive(true)
        if let url = Bundle.module.url(forResource: "ringtone", withExtension: "mp3"),
           let p = try? AVAudioPlayer(contentsOf: url) {
            p.volume = 1.0
            p.numberOfLoops = -1
            p.prepareToPlay()
            p.play()
            player = p
        } else {
            AudioServicesPlaySystemSound(1005)
        }
    }

    func stopRinging() {
        player?.stop()
        player = nil
    }

    func playMessageChime() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setActive(true)
        if let url = Bundle.module.url(forResource: "msg_chime", withExtension: "mp3"),
           let p = try? AVAudioPlayer(contentsOf: url) {
            p.volume = 0.85
            p.prepareToPlay()
            p.play()
            player = p
        } else {
            AudioServicesPlaySystemSound(1007)
        }
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func postLocalNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
