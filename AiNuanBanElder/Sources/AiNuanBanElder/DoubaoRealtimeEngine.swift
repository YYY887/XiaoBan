@preconcurrency import AVFoundation
import Combine
import Foundation

@MainActor
final class DoubaoRealtimeEngine: ObservableObject {
    @Published var isActive = false
    @Published var isMuted = false
    @Published var statusText = "未连接"
    @Published var liveUserText = ""
    @Published var liveAgentText = ""

    private var wsTask: URLSessionWebSocketTask?
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var playFormat: AVAudioFormat?
    private var receiveTask: Task<Void, Never>?

    func start(baseURL: String, elderId: String, onTurnDone: @escaping @MainActor (String, String) -> Void) {
        stop()

        let wsBase = baseURL
            .replacingOccurrences(of: "https://", with: "wss://")
            .replacingOccurrences(of: "http://", with: "ws://")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        guard let url = URL(string: "\(wsBase)/ws/doubao-realtime/\(elderId)") else { return }

        isActive = true
        statusText = "正在接通豆包实时语音…"
        liveUserText = ""
        liveAgentText = ""

        let task = URLSession.shared.webSocketTask(with: url)
        wsTask = task
        task.resume()

        setupAudio()
        receiveLoop(onTurnDone: onTurnDone)
    }

    func stop() {
        isActive = false
        statusText = "未连接"
        receiveTask?.cancel()
        receiveTask = nil

        if let task = wsTask {
            let msg = "{\"type\":\"stop\"}"
            task.send(.string(msg)) { _ in }
            task.cancel(with: .normalClosure, reason: nil)
        }
        wsTask = nil

        engine?.inputNode.removeTap(onBus: 0)
        try? engine?.inputNode.setVoiceProcessingEnabled(false)
        playerNode?.stop()
        engine?.stop()
        engine = nil
        playerNode = nil
        playFormat = nil

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func setupAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try? session.setActive(true)

        let eng = AVAudioEngine()
        let pNode = AVAudioPlayerNode()
        eng.attach(pNode)

        let inputNode = eng.inputNode
        // 开启 iOS 硬件回声消除 (AEC)，防止扬声器播报的 AI 声音被麦克风拾取回传造成自我打断与转写
        try? inputNode.setVoiceProcessingEnabled(true)

        guard let targetPlayFmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false),
              let capFmt = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true) else {
            return
        }

        eng.connect(pNode, to: eng.mainMixerNode, format: targetPlayFmt)

        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: hwFormat, to: capFmt) else { return }

        inputNode.installTap(onBus: 0, bufferSize: 1600, format: hwFormat) { [weak self] buffer, _ in
            let ratio = 16000.0 / hwFormat.sampleRate
            let outCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 128
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: capFmt, frameCapacity: outCapacity) else { return }
            var err: NSError?
            var consumed = false
            converter.convert(to: outBuf, error: &err) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }
            guard err == nil, outBuf.frameLength > 0, let ptr = outBuf.int16ChannelData?[0] else { return }
            let byteCount = Int(outBuf.frameLength) * 2
            let pcmData = Data(bytes: ptr, count: byteCount)
            let b64 = pcmData.base64EncodedString()
            Task { @MainActor [weak self] in
                guard let self, self.isActive, !self.isMuted else { return }
                self.sendJSON(["type": "audio_chunk", "data": b64])
            }
        }

        do {
            try eng.start()
            pNode.play()
            engine = eng
            playerNode = pNode
            playFormat = targetPlayFmt
        } catch {
            stop()
        }
    }

    private func receiveLoop(onTurnDone: @escaping @MainActor (String, String) -> Void) {
        receiveTask = Task { [weak self] in
            while let self, let task = self.wsTask, !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    if case .string(let text) = message,
                       let data = text.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let type = obj["type"] as? String {
                        if type == "ready" {
                            self.statusText = "豆包实时语音通话中（甜美桃子音色）"
                        } else if type == "audio_chunk", let b64 = obj["data"] as? String {
                            self.playPcm24k(base64: b64)
                        } else if type == "interrupt" {
                            self.playerNode?.stop()
                            self.playerNode?.play()
                        } else if type == "asr_text", let t = obj["text"] as? String {
                            self.liveUserText = t
                        } else if type == "ai_text", let t = obj["text"] as? String {
                            self.liveAgentText = t
                        } else if type == "ai_done", let t = obj["text"] as? String {
                            self.liveAgentText = t
                            onTurnDone(self.liveUserText, t)
                        } else if type == "error", let msg = obj["message"] as? String {
                            self.statusText = "连接异常：\(msg)"
                        }
                    }
                } catch {
                    break
                }
            }
        }
    }

    private func playPcm24k(base64: String) {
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

    func toggleMute() {
        isMuted.toggle()
    }

    private func sendJSON(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let str = String(data: data, encoding: .utf8) else { return }
        wsTask?.send(.string(str)) { _ in }
    }
}
