@preconcurrency import AVFoundation
import Combine
import Foundation

@MainActor
final class DoubaoRealtimeEngine: ObservableObject {
    @Published var isActive = false
    @Published var isMuted = false
    @Published var isPTTMode = false
    @Published var isRecordingPTT = false
    @Published var isThinkingPTT = false
    @Published var isSpeakingPTT = false
    @Published var pttMicLevel: Double = 0.0
    @Published var statusText = "未连接"
    @Published var liveUserText = ""
    @Published var liveAgentText = ""

    private var wsTask: URLSessionWebSocketTask?
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var playFormat: AVAudioFormat?
    private var receiveTask: Task<Void, Never>?
    private var pttStopTimer: Task<Void, Never>?

    struct PTTCommand {
        let callCaregiver: Bool
        let callFamily: Bool
        let openCamera: Bool
        let musicURL: String?
        let musicTitle: String?
    }

    func start(baseURL: String, elderId: String, onTurnDone: @escaping @MainActor (String, String) -> Void) {
        stop()

        let wsBase = baseURL
            .replacingOccurrences(of: "https://", with: "wss://")
            .replacingOccurrences(of: "http://", with: "ws://")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        guard let url = URL(string: "\(wsBase)/ws/doubao-realtime/\(elderId)") else { return }

        isPTTMode = false
        isActive = true
        statusText = "正在接通豆包实时语音…"
        liveUserText = ""
        liveAgentText = ""

        let task = URLSession.shared.webSocketTask(with: url)
        wsTask = task
        task.resume()

        setupAudio()
        receiveLoop(onAsrUpdate: nil, onAiUpdate: nil, onCommand: nil, onTurnDone: onTurnDone)
    }

    func startPTT(
        baseURL: String,
        elderId: String,
        onAsrUpdate: @escaping @MainActor (String) -> Void,
        onAiUpdate: @escaping @MainActor (String) -> Void,
        onCommand: @escaping @MainActor (PTTCommand) -> Void,
        onTurnDone: @escaping @MainActor (String, String) -> Void
    ) {
        stop()

        let wsBase = baseURL
            .replacingOccurrences(of: "https://", with: "wss://")
            .replacingOccurrences(of: "http://", with: "ws://")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        guard let url = URL(string: "\(wsBase)/ws/doubao-realtime/\(elderId)?mode=ptt") else { return }

        isPTTMode = true
        isRecordingPTT = true
        isThinkingPTT = false
        isSpeakingPTT = false
        pttMicLevel = 0.1
        isActive = true
        statusText = "正在聆听…"
        liveUserText = ""
        liveAgentText = ""

        let task = URLSession.shared.webSocketTask(with: url)
        wsTask = task
        task.resume()

        setupAudio()
        receiveLoop(onAsrUpdate: onAsrUpdate, onAiUpdate: onAiUpdate, onCommand: onCommand, onTurnDone: onTurnDone)
    }

    func finishPTT() {
        guard isPTTMode, isRecordingPTT else { return }
        isRecordingPTT = false
        isThinkingPTT = true
        pttMicLevel = 0
        statusText = "小伴正在回应…"
        sendJSON(["type": "end_turn"])
        // 安全兜底：如果 18 秒后仍未结束则自动释放
        pttStopTimer?.cancel()
        pttStopTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(18))
            guard let self, self.isPTTMode else { return }
            self.stop()
        }
    }

    func stop() {
        pttStopTimer?.cancel()
        pttStopTimer = nil
        isActive = false
        isPTTMode = false
        isRecordingPTT = false
        isThinkingPTT = false
        isSpeakingPTT = false
        pttMicLevel = 0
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
        try? session.overrideOutputAudioPort(.speaker)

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
            let count = Int(outBuf.frameLength)
            var sumSq: Double = 0
            for i in 0..<count {
                let s = Double(ptr[i]) / 32768.0
                sumSq += s * s
            }
            let rms = sqrt(sumSq / max(1.0, Double(count)))
            let normLevel = min(1.0, max(0.05, rms * 5.5))
            let byteCount = count * 2
            let pcmData = Data(bytes: ptr, count: byteCount)
            let b64 = pcmData.base64EncodedString()
            Task { @MainActor [weak self] in
                guard let self, self.isActive, !self.isMuted else { return }
                if self.isPTTMode && !self.isRecordingPTT { return }
                self.pttMicLevel = normLevel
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

    private func receiveLoop(
        onAsrUpdate: (@MainActor (String) -> Void)?,
        onAiUpdate: (@MainActor (String) -> Void)?,
        onCommand: (@MainActor (PTTCommand) -> Void)?,
        onTurnDone: @escaping @MainActor (String, String) -> Void
    ) {
        receiveTask = Task { [weak self] in
            while let self, let task = self.wsTask, !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    if case .string(let text) = message,
                       let data = text.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let type = obj["type"] as? String {
                        if type == "ready" {
                            if !self.isPTTMode {
                                self.statusText = "豆包实时语音通话中（甜美桃子音色）"
                            }
                        } else if type == "audio_chunk", let b64 = obj["data"] as? String {
                            self.isThinkingPTT = false
                            self.isSpeakingPTT = true
                            self.playPcm24k(base64: b64)
                        } else if type == "interrupt" {
                            self.playerNode?.stop()
                            self.playerNode?.play()
                        } else if type == "asr_text", let t = obj["text"] as? String {
                            self.liveUserText = t
                            onAsrUpdate?(t)
                        } else if type == "ai_text", let t = obj["text"] as? String {
                            self.isThinkingPTT = false
                            self.liveAgentText = t
                            onAiUpdate?(t)
                        } else if type == "command" {
                            let cmd = PTTCommand(
                                callCaregiver: (obj["call_caregiver"] as? Bool) ?? false,
                                callFamily: (obj["call_family"] as? Bool) ?? false,
                                openCamera: (obj["open_camera"] as? Bool) ?? false,
                                musicURL: obj["music_url"] as? String,
                                musicTitle: obj["music_title"] as? String
                            )
                            onCommand?(cmd)
                        } else if type == "ai_done", let t = obj["text"] as? String {
                            self.liveAgentText = t
                            self.isThinkingPTT = false
                            onTurnDone(self.liveUserText, t)
                            if self.isPTTMode {
                                // 留出尾部音频播放缓冲后自动收尾复位
                                Task { @MainActor [weak self] in
                                    try? await Task.sleep(for: .seconds(1.8))
                                    guard let self, self.isPTTMode, !self.isRecordingPTT else { return }
                                    self.stop()
                                }
                            }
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
