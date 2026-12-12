import AVFoundation
import AudioToolbox
import SwiftUI
import UIKit

private let cachedAvatarImage: UIImage? = {
    guard let url = Bundle.module.url(forResource: "xiaoban-avatar", withExtension: "jpg") else { return nil }
    return UIImage(contentsOfFile: url.path)
}()

private func loadElderPortrait(_ resourceName: String) -> UIImage? {
    guard let url = Bundle.module.url(forResource: resourceName, withExtension: "jpg") else { return nil }
    return UIImage(contentsOfFile: url.path)
}

struct AvatarOrbView: View {
    let isRecording: Bool
    let isSpeaking: Bool
    let isThinking: Bool
    var isConnecting: Bool = false

    private var ringColor: Color {
        if isConnecting { return .indigo }
        if isRecording { return .green }
        if isThinking { return .cyan }
        if isSpeaking { return .orange }
        return .blue
    }

    var body: some View {
        let active = isRecording || isSpeaking || isThinking || isConnecting
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let outerScale = active ? (1.0 + 0.07 * sin(t * 4.2)) : 1.0
            let innerScale = active ? (1.0 + 0.04 * sin(t * 4.2 + 1.0)) : 1.0
            let thinkBobY: CGFloat = isThinking ? CGFloat(4.5 * sin(t * 4.0)) : 0
            let thinkTilt: Double = isThinking ? 3.5 * sin(t * 2.8) : 0

            ZStack {
                if isConnecting {
                    // 连接中：柔和流光光环与呼吸光晕
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.cyan.opacity(0.28), Color.blue.opacity(0.08), .clear],
                                center: .center,
                                startRadius: 50,
                                endRadius: 96
                            )
                        )
                        .frame(width: 192, height: 192)
                        .scaleEffect(1.0 + 0.09 * sin(t * 3.2))

                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [.clear, .cyan, .blue, .orange.opacity(0.6), .clear],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                        )
                        .frame(width: 160, height: 160)
                        .rotationEffect(.degrees(t * 180))
                } else if isThinking {
                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [.blue, .cyan, .teal, .blue.opacity(0.2)],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [14, 8])
                        )
                        .frame(width: 162, height: 162)
                        .rotationEffect(.degrees(t * 140))
                } else {
                    Circle()
                        .stroke(ringColor.opacity(active ? 0.24 : 0.14), lineWidth: 2)
                        .frame(width: 170, height: 170)
                        .scaleEffect(outerScale)

                    Circle()
                        .stroke(ringColor.opacity(active ? 0.38 : 0.25), lineWidth: 3)
                        .frame(width: 152, height: 152)
                        .scaleEffect(innerScale)
                }

                Group {
                    if let uiImg = cachedAvatarImage {
                        Image(uiImage: uiImg)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.blue.opacity(0.2)
                    }
                }
                .frame(width: 136, height: 136)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white, lineWidth: 3.5))
                .shadow(color: ringColor.opacity(0.25), radius: 14, y: 5)
                .offset(y: thinkBobY)
                .rotationEffect(.degrees(thinkTilt))
            }
            .frame(width: 184, height: 184)
        }
    }
}

struct VoiceWaveformView: View {
    let micLevel: Double
    private let waveWeights: [Double] = [0.45, 0.72, 0.9, 0.65, 1.0, 0.85, 0.55, 0.95, 0.78, 0.6, 0.92, 0.7, 0.5, 0.88, 0.64, 0.42]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<waveWeights.count, id: \.self) { idx in
                let h = 6 + micLevel * waveWeights[idx] * 28
                RoundedRectangle(cornerRadius: 4)
                    .fill(micLevel > 0.06 ? Color.blue : Color.blue.opacity(0.25))
                    .frame(maxWidth: .infinity)
                    .frame(height: h)
            }
        }
        .frame(height: 34)
        .animation(.linear(duration: 0.06), value: micLevel)
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var audio = AudioManager()
    @StateObject private var liveCall = LiveCallAudioEngine()
    @StateObject private var doubaoCall = DoubaoRealtimeEngine()
    @StateObject private var fallDetector = FallDetector()
    @State private var elders: [ElderProfile] = []
    @State private var selectedElderId: String = UserDefaults.standard.string(forKey: "selected_elder_id") ?? "elder_zhang"
    @State private var elderState: ElderStateResponse?
    @State private var isSending = false
    @State private var currentVoiceTask: Task<Void, Never>?
    @State private var statusBanner: String?
    @State private var serverURL: String = APIClient.shared.baseURL
    @State private var autoPlayVoice: Bool = true
    @State private var fontSize: Double = 20

    @State private var showSettings = false
    @State private var showHistory = false
    @State private var showCallPicker = false
    @State private var showVisionChoice = false
    @State private var showVisionPicker = false
    @State private var visionSource: UIImagePickerController.SourceType = .camera
    @State private var textInput = ""
    @State private var playedIds: Set<String> = []
    @State private var activeAudioMsgId: String?
    @State private var initializedElderId = ""
    @State private var isPressingHold = false
    @State private var pressStartedAt: Date = .now
    @State private var lastMusicUpdatedAt = ""
    @State private var showElderBubble = false
    @State private var currentTurnUserText: String?
    @State private var bubbleFadeTask: Task<Void, Never>?

    var latestAgentMsg: ChatMessage? {
        elderState?.messages.last(where: { $0.role == "agent" })
    }

    var latestElderMsg: ChatMessage? {
        elderState?.messages.last(where: { $0.role == "elder" })
    }

    var pendingReminderCount: Int {
        elderState?.reminders.filter { $0.status == "pending" || $0.status == "notified" }.count ?? 0
    }

    var body: some View {
        ZStack {
            // 柔和蓝杏渐变背景
            LinearGradient(
                colors: [Color(red: 0.93, green: 0.96, blue: 1.0), .white, Color(red: 1.0, green: 0.98, blue: 0.95)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 12) {
                // 顶部状态栏（紧贴顶部安全区）
                HStack {
                    HStack(spacing: 8) {
                        Text(elderState?.elder.avatar_text ?? "张")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(LinearGradient(colors: [.orange, .red.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .clipShape(Circle())

                        Text("\(elderState?.elder.name ?? "加载中") · \(elderState?.elder.room ?? "")")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.9))
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.04), radius: 4, y: 2)

                    Spacer()

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        showVisionChoice = true
                    } label: {
                        Image(systemName: "camera.viewfinder")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.blue)
                            .clipShape(Circle())
                            .shadow(color: .blue.opacity(0.28), radius: 4, y: 2)
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        showCallPicker = true
                    } label: {
                        Image(systemName: "phone.fill")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.green)
                            .clipShape(Circle())
                            .shadow(color: .green.opacity(0.3), radius: 4, y: 2)
                    }

                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.subheadline)
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.9))
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.04), radius: 4, y: 2)
                    }
                    .tint(.secondary)

                    Button {
                        showHistory = true
                    } label: {
                        Image(systemName: "text.bubble.fill")
                            .font(.subheadline)
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.9))
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.04), radius: 4, y: 2)
                    }
                    .tint(.secondary)
                }
                .padding(.horizontal)
                .padding(.top, 4)

                // 顶部紧贴的小伴人物 Hero 区
                VStack(spacing: -14) {
                    AvatarOrbView(
                        isRecording: audio.isRecording,
                        isSpeaking: audio.isSpeaking,
                        isThinking: isSending,
                        isConnecting: elderState == nil
                    )

                    HStack(spacing: 6) {
                        Circle()
                            .fill(ringColor)
                            .frame(width: 8, height: 8)
                        Text(statusText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(.white)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                }

                // 实时大字字幕卡
                VStack(alignment: .leading, spacing: 10) {
                    if audio.isRecording {
                        HStack {
                            Text("正在录音，松开即发送…")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.green)
                            Spacer()
                            Text(audio.micLevel > 0.08 ? "收音正常" : "请说话")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(audio.micLevel > 0.08 ? Color.green.opacity(0.15) : Color.gray.opacity(0.15))
                                .foregroundStyle(audio.micLevel > 0.08 ? .green : .secondary)
                                .clipShape(Capsule())
                        }

                        // 16 段实时音量闪动声波柱（独立子视图仅局部刷新）
                        VoiceWaveformView(micLevel: audio.micLevel)
                    } else if let statusBanner {
                        Text(statusBanner)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.blue)
                    }

                    // 音乐播放卡片（支持暂停、快进/快退15秒、停止）
                    if audio.isPlayingMusic, let mTitle = elderState?.live_state.music_title {
                        MusicPlayerCard(
                            title: mTitle,
                            artist: elderState?.live_state.music_artist ?? "落雪音源",
                            coverURL: elderState?.live_state.music_cover,
                            isPaused: audio.isMusicPaused,
                            currentTime: audio.musicCurrentTime,
                            duration: audio.musicDuration,
                            onRewind: { audio.seekMusic(by: -15) },
                            onTogglePlay: { audio.toggleMusicPlayPause() },
                            onForward: { audio.seekMusic(by: 15) },
                            onStop: {
                                audio.stopMusic()
                                Task {
                                    try? await APIClient.shared.stopMusic(elderId: selectedElderId)
                                    await refreshState()
                                }
                            }
                        )
                    }

                    if let spokenText = currentTurnUserText, !audio.isRecording, showElderBubble {
                        HStack {
                            Spacer(minLength: 44)
                            Text(spokenText)
                                .font(.subheadline)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(
                                    LinearGradient(
                                        colors: [Color(red: 0.24, green: 0.50, blue: 0.98), Color(red: 0.16, green: 0.65, blue: 0.96)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                )
                                .shadow(color: .blue.opacity(0.18), radius: 6, y: 2)
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .trailing)))
                    }

                    if isSending {
                        HStack(spacing: 8) {
                            ProgressView().tint(.blue)
                            Text("小伴正在认真思考中…")
                                .font(.system(size: fontSize - 2, weight: .medium))
                                .foregroundStyle(.blue)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    } else if doubaoCall.isActive && !doubaoCall.isPTTMode {
                        HStack(spacing: 6) {
                            Circle().fill(Color.green).frame(width: 8, height: 8)
                            Text(doubaoCall.statusText)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.green)
                            Spacer()
                        }
                        if !doubaoCall.liveUserText.isEmpty {
                            Text("我说：\(doubaoCall.liveUserText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text(doubaoCall.liveAgentText.isEmpty ? "小伴正在聆听，请随时开口说话…" : doubaoCall.liveAgentText)
                            .font(.system(size: fontSize, weight: .regular))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if doubaoCall.isPTTMode && !doubaoCall.liveAgentText.isEmpty {
                        Text(doubaoCall.liveAgentText)
                            .font(.system(size: fontSize, weight: .regular))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineSpacing(4)
                    } else if let msg = latestAgentMsg {
                        HStack {
                            let label = intentLabel(msg.intent)
                            if !label.isEmpty {
                                Text(label)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(msg.safety_triggered ? Color.red.opacity(0.15) : Color.blue.opacity(0.12))
                                    .foregroundStyle(msg.safety_triggered ? .red : .blue)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                            Button {
                                Task { await playMessage(msg) }
                            } label: {
                                Label("再听一遍", systemImage: "speaker.wave.2.fill")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color(.systemGray6))
                                    .clipShape(Capsule())
                            }
                            .tint(.primary)
                        }

                        ScrollView {
                            Text(msg.content)
                                .font(.system(size: fontSize, weight: .medium))
                                .lineSpacing(6)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: 80, maxHeight: 225)

                        if msg.safety_triggered {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                                Text("已通知护理员当面核实，请勿自行调药")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    } else {
                        Text("小伴已准备好，按住下方按钮就能跟我说话啦~")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
                .background(.white)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .shadow(color: Color.blue.opacity(0.06), radius: 18, y: 8)
                .padding(.horizontal)

                Spacer(minLength: 4)

                // 快捷关怀按钮
                HStack(spacing: 10) {
                    Button {
                        Task { await triggerProactive("idle") }
                    } label: {
                        Label("主动聊两句", systemImage: "heart.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(.white)
                            .clipShape(Capsule())
                            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
                    }
                    .tint(.orange)
                    .disabled(isSending)

                    Button {
                        Task { await triggerProactive("schedule") }
                    } label: {
                        Label("播报提醒 (\(pendingReminderCount))", systemImage: "bell.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(.white)
                            .clipShape(Capsule())
                            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
                    }
                    .tint(.blue)
                    .disabled(isSending)

                    Button {
                        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                        fallDetector.triggerFallCountdown(gForce: 2.9)
                    } label: {
                        Label("SOS求救", systemImage: "sos")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.red.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    .tint(.red)
                }

                // 底部超大「按住说话」按钮（全区域命中 + 避开底部手势条）
                HStack(spacing: 12) {
                    Image(systemName: audio.isRecording ? "waveform" : "mic.fill")
                        .font(.title3.bold())
                    Text(audio.isRecording ? "正在听… 松开发送" : "按住说话")
                        .font(.title3.bold())
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 64)
                .background(
                    LinearGradient(
                        colors: audio.isRecording ? [.red, .orange] : [Color(red: 0.30, green: 0.53, blue: 1.0), Color(red: 0.20, green: 0.44, blue: 1.0)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .clipShape(Capsule())
                .contentShape(Capsule())
                .shadow(color: (audio.isRecording ? Color.red : Color.blue).opacity(0.32), radius: 12, y: 6)
                .scaleEffect(isPressingHold ? 0.96 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isPressingHold)
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { _ in
                            if !isPressingHold {
                                isPressingHold = true
                                pressStartedAt = .now
                                // 随时打断小伴当前思考请求或语音播报，立即重新录音
                                currentVoiceTask?.cancel()
                                currentVoiceTask = nil
                                isSending = false
                                audio.stopPlayback()
                                statusBanner = nil
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                _ = audio.startRecording()
                            }
                        }
                        .onEnded { _ in
                            guard isPressingHold else { return }
                            isPressingHold = false
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            let held = Date.now.timeIntervalSince(pressStartedAt)
                            let wav = audio.stopRecording()
                            if held < 0.3 {
                                statusBanner = "按住按钮不放再说话，说完松手就行"
                                return
                            }
                            if let wav {
                                currentVoiceTask?.cancel()
                                currentVoiceTask = Task { await processVoiceWav(wav) }
                            }
                        }
                )
                .padding(.horizontal)
                .padding(.bottom, 22)
            }

            // 护工/老人/家人全屏通话覆盖层
            if let callStatus = elderState?.live_state.call_status, callStatus != "idle" {
                let isFamilyState = callStatus == "calling_family" || callStatus == "ringing_elder_family" || callStatus == "in_call_family"
                let rawCaller = elderState?.live_state.caller_name ?? ""
                let elderSelfName = elderState?.elder.name ?? ""
                let resolvedCaller = isFamilyState
                    ? "外孙小宇"
                    : (callStatus == "calling_caregiver" || rawCaller.isEmpty || rawCaller == elderSelfName ? "小李护理员" : rawCaller)
                IncomingCallOverlay(
                    callerName: resolvedCaller,
                    elderSubtitle: "\(elderSelfName) · \(elderState?.elder.room ?? "")",
                    isFamilyCall: isFamilyState,
                    isRinging: callStatus == "ringing_elder" || callStatus == "ringing_elder_family",
                    isOutgoing: callStatus == "calling_caregiver" || callStatus == "calling_family",
                    isMuted: liveCall.isMuted,
                    isVideoEnabled: liveCall.isVideoEnabled,
                    remoteVideoImage: liveCall.remoteVideoImage,
                    localCaptureSession: liveCall.captureSession,
                    onToggleMute: {
                        liveCall.toggleMute()
                    },
                    onToggleVideo: {
                        liveCall.toggleVideo()
                    },
                    onAnswer: {
                        ElderRingtonePlayer.shared.stopRinging()
                        Task {
                            try? await APIClient.shared.answerCall(elderId: selectedElderId)
                            liveCall.start(baseURL: APIClient.shared.baseURL, elderId: selectedElderId) {
                                Task { await refreshState() }
                            }
                            await refreshState()
                        }
                    },
                    onHangup: {
                        liveCall.sendHangupAndStop()
                        Task {
                            try? await APIClient.shared.hangupCall(elderId: selectedElderId)
                            await refreshState()
                        }
                    }
                )
            }
            // 豆包实时语音电话全屏界面（类电话样式）
            if doubaoCall.isActive {
                DoubaoCallOverlay(
                    statusText: doubaoCall.statusText,
                    liveUserText: doubaoCall.liveUserText,
                    liveAgentText: doubaoCall.liveAgentText,
                    isMuted: doubaoCall.isMuted,
                    onToggleMute: { doubaoCall.toggleMute() },
                    onHangup: {
                        doubaoCall.stop()
                        Task { await refreshState() }
                    }
                )
            }

            // 摔倒紧急检测 15 秒倒计时确认覆盖层
            if fallDetector.fallAlertActive {
                FallAlertOverlay(
                    secondsRemaining: fallDetector.countdownSeconds,
                    onCancel: {
                        fallDetector.cancelFall()
                    },
                    onConfirmNow: {
                        fallDetector.confirmFallNow()
                    }
                )
            }
        }
        .task {
            restoreCachedState()
            ElderRingtonePlayer.shared.requestNotificationPermission()
            audio.configureAudioSession()
            fallDetector.startMonitoring { gForce in
                Task {
                    try? await APIClient.shared.reportFall(elderId: selectedElderId, gForce: gForce)
                    liveCall.start(baseURL: APIClient.shared.baseURL, elderId: selectedElderId) {
                        Task { await refreshState() }
                    }
                    await refreshState()
                }
            }
            await loadInitial()
            while !Task.isCancelled {
                let isRingingOrCalling = (elderState?.live_state.call_status ?? "idle") != "idle"
                try? await Task.sleep(for: isRingingOrCalling ? .milliseconds(500) : .seconds(2.5))
                await refreshState()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                Task { await refreshState() }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(
                serverURL: $serverURL,
                selectedElderId: $selectedElderId,
                autoPlayVoice: $autoPlayVoice,
                fontSize: $fontSize,
                fallDetectionEnabled: $fallDetector.isEnabled,
                elders: elders,
                onTestFall: {
                    showSettings = false
                    fallDetector.triggerFallCountdown(gForce: 2.9)
                },
                onSave: {
                    APIClient.shared.baseURL = serverURL
                    UserDefaults.standard.set(selectedElderId, forKey: "selected_elder_id")
                    Task {
                        await loadInitial()
                    }
                    showSettings = false
                }
            )
        }
        .sheet(isPresented: $showCallPicker) {
            CallTargetDrawerSheet(
                isDoubaoActive: doubaoCall.isActive,
                onCallDoubao: {
                    showCallPicker = false
                    if doubaoCall.isActive {
                        doubaoCall.stop()
                        Task { await refreshState() }
                    } else {
                        audio.stopPlayback()
                        audio.pauseMusicForSpeech()
                        doubaoCall.start(baseURL: APIClient.shared.baseURL, elderId: selectedElderId) { _, _ in
                            Task { await refreshState() }
                        }
                    }
                },
                onCallCaregiver: {
                    showCallPicker = false
                    audio.stopPlayback()
                    audio.pauseMusicForSpeech()
                    statusBanner = "正在呼叫护理员…"
                    Task {
                        do {
                            try await APIClient.shared.callCaregiver(elderId: selectedElderId)
                        } catch {
                            try? await APIClient.shared.callCaregiver(elderId: selectedElderId)
                        }
                        await refreshState()
                    }
                },
                onCallFamily: {
                    showCallPicker = false
                    audio.stopPlayback()
                    audio.pauseMusicForSpeech()
                    statusBanner = "正在呼叫外孙小宇…"
                    Task {
                        do {
                            try await APIClient.shared.callFamily(elderId: selectedElderId)
                        } catch {
                            try? await APIClient.shared.callFamily(elderId: selectedElderId)
                        }
                        await refreshState()
                    }
                }
            )
            .presentationDetents([.height(390)])
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog("拍照识图", isPresented: $showVisionChoice, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("立即拍照识别") {
                    visionSource = .camera
                    showVisionPicker = true
                }
            }
            Button("从相册选择照片") {
                visionSource = .photoLibrary
                showVisionPicker = true
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showVisionPicker) {
            CameraImagePicker(sourceType: visionSource) { image in
                Task { await handlePickedVisionImage(image) }
            }
        }
        .sheet(isPresented: $showHistory) {
            HistorySheet(
                messages: elderState?.messages ?? [],
                textInput: $textInput,
                isSending: isSending,
                onSendText: {
                    let msg = textInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !msg.isEmpty else { return }
                    textInput = ""
                    Task { await sendTextMessage(msg) }
                },
                onReplay: { msg in
                    Task { await playMessage(msg) }
                }
            )
        }
    }

    private var ringColor: Color {
        if elderState == nil { return .cyan }
        if audio.isRecording { return .green }
        if audio.isSpeaking { return .orange }
        return .blue
    }

    private var statusText: String {
        if elderState == nil { return "连接中…" }
        if audio.isRecording { return "我在听，松手立即发送…" }
        if isSending { return "小伴正在思考…" }
        if audio.isSpeaking { return "小伴正在轻声播报…" }
        return "按住下方按钮跟小伴说话"
    }

    private func intentLabel(_ intent: String) -> String {
        switch intent {
        case "proactive_care": return "主动关怀"
        case "memory_correct": return "已更正记忆"
        case "memory_create": return "已记住偏好"
        case "memory_recall": return "记忆回忆"
        case "life_request": return "已转告护理员"
        case "high_risk_medical": return "安全拦截 · 需确认"
        default: return ""
        }
    }

    private func restoreCachedState() {
        if let listData = UserDefaults.standard.data(forKey: "cached_elders_list"),
           let list = try? JSONDecoder().decode([ElderProfile].self, from: listData),
           !list.isEmpty {
            elders = list
        }
        if let stateData = UserDefaults.standard.data(forKey: "cached_elder_state_\(selectedElderId)"),
           let cached = try? JSONDecoder().decode(ElderStateResponse.self, from: stateData) {
            elderState = cached
            initializedElderId = cached.elder.id
            cached.messages.forEach { playedIds.insert($0.id) }
            if let mAt = cached.live_state.music_updated_at {
                lastMusicUpdatedAt = mAt
            }
        }
    }

    private func loadInitial() async {
        do {
            elders = try await APIClient.shared.fetchElders()
            if let d = try? JSONEncoder().encode(elders) {
                UserDefaults.standard.set(d, forKey: "cached_elders_list")
            }
            await refreshState()
        } catch {
            if elderState == nil {
                statusBanner = "无法连接后端：\(APIClient.shared.baseURL)"
            }
        }
    }

    private func refreshState() async {
        do {
            if elders.isEmpty {
                if let list = try? await APIClient.shared.fetchElders(), !list.isEmpty {
                    elders = list
                    if let d = try? JSONEncoder().encode(list) {
                        UserDefaults.standard.set(d, forKey: "cached_elders_list")
                    }
                }
            }
            let state = try await APIClient.shared.fetchElderState(elderId: selectedElderId)
            elderState = state
            if let d = try? JSONEncoder().encode(state) {
                UserDefaults.standard.set(d, forKey: "cached_elder_state_\(selectedElderId)")
            }
            syncLocalMemories(from: state)
            if statusBanner?.hasPrefix("无法连接") == true {
                statusBanner = nil
            }
            let cs = state.live_state.call_status
            if (cs == "in_call" || cs == "in_call_family") && !liveCall.isConnected {
                ElderRingtonePlayer.shared.stopRinging()
                liveCall.start(baseURL: APIClient.shared.baseURL, elderId: selectedElderId) {
                    Task { await refreshState() }
                }
            } else if cs == "idle" && liveCall.isConnected {
                liveCall.stop()
            }
            if let mUrl = state.live_state.music_url,
               let mAt = state.live_state.music_updated_at,
               !mAt.isEmpty,
               mAt != lastMusicUpdatedAt {
                lastMusicUpdatedAt = mAt
                let fullURL = mUrl.hasPrefix("http") ? mUrl : "\(APIClient.shared.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))\(mUrl)"
                audio.playMusic(urlString: fullURL)
            } else if state.live_state.music_url == nil && audio.isPlayingMusic {
                audio.stopMusic()
            }
            if initializedElderId != state.elder.id {
                initializedElderId = state.elder.id
                state.messages.forEach { playedIds.insert($0.id) }
                statusBanner = nil
                return
            }
            if let latest = state.messages.last(where: { $0.role == "agent" }),
               !playedIds.contains(latest.id),
               !isSending {
                playedIds.insert(latest.id)
                if !doubaoCall.isActive && state.live_state.call_status == "idle" {
                    ElderRingtonePlayer.shared.playMessageChime()
                    ElderRingtonePlayer.shared.postLocalNotification(title: "小伴新消息", body: latest.content)
                    if autoPlayVoice {
                        await playMessage(latest)
                    }
                }
            }
        } catch {
            // 静默忽略轮询偶发超时
        }
    }

    private func processVoiceWav(_ wav: Data) async {
        showElderBubble = false
        currentTurnUserText = nil
        isSending = true
        statusBanner = "正在识别您说的话…"
        do {
            let asr = try await APIClient.shared.uploadASR(wavData: wav)
            guard !Task.isCancelled else { return }
            if asr.ok, !asr.text.isEmpty {
                statusBanner = "您说：「\(asr.text)」"
                await sendTextMessage(asr.text)
            } else {
                statusBanner = asr.message ?? "未识别到清晰语音，请再试一次"
                isSending = false
            }
        } catch {
            guard !Task.isCancelled else { return }
            statusBanner = "语音识别请求失败，请检查网络连接"
            isSending = false
        }
    }

    private func handlePickedVisionImage(_ image: UIImage) async {
        guard let jpeg = image.jpegData(compressionQuality: 0.7) else { return }
        isSending = true
        statusBanner = "小伴正在帮您看照片识图…"
        defer {
            isSending = false
            statusBanner = nil
        }
        do {
            let res = try await APIClient.shared.uploadVision(elderId: selectedElderId, imageData: jpeg)
            playedIds.insert(res.message.id)
            await refreshState()
            if autoPlayVoice {
                await playMessage(res.message)
            }
        } catch {
            statusBanner = "识图失败，请检查网络连接"
        }
    }

    private func scheduleElderBubbleFade() {
        bubbleFadeTask?.cancel()
        bubbleFadeTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 1.2)) {
                    showElderBubble = false
                }
            }
        }
    }

    private func loadLocalMemories() -> [String] {
        UserDefaults.standard.stringArray(forKey: "elder_local_memories_\(selectedElderId)") ?? []
    }

    private func syncLocalMemories(from state: ElderStateResponse) {
        let vals = (state.memories ?? []).filter { $0.status == "active" }.map { $0.value }
        if !vals.isEmpty {
            UserDefaults.standard.set(vals, forKey: "elder_local_memories_\(selectedElderId)")
        }
    }

    private func updateLocalMemoryFromSpeech(_ text: String) {
        let triggers = ["最喜欢听的歌是", "喜欢听的歌是", "最喜欢的歌是", "最喜欢听的是", "喜欢听的是", "最爱的歌是", "爱听的是", "最喜欢听", "喜欢听"]
        for t in triggers {
            if let range = text.range(of: t) {
                let raw = String(text[range.upperBound...])
                    .trimmingCharacters(in: CharacterSet(charactersIn: " ：:《》\"'，。！？"))
                if !raw.isEmpty && raw.count <= 24 {
                    var mems = loadLocalMemories().filter { !$0.contains("喜欢听") && !$0.contains("最爱的歌") }
                    mems.insert("最喜欢听《\(raw)》", at: 0)
                    UserDefaults.standard.set(mems, forKey: "elder_local_memories_\(selectedElderId)")
                    return
                }
            }
        }
    }

    private func sendTextMessage(_ text: String) async {
        isSending = true
        currentTurnUserText = text
        withAnimation(.easeIn(duration: 0.2)) {
            showElderBubble = true
        }
        bubbleFadeTask?.cancel()
        defer {
            isSending = false
            scheduleElderBubbleFade()
        }
        do {
            updateLocalMemoryFromSpeech(text)
            let localMems = loadLocalMemories()
            let res = try await APIClient.shared.sendChat(elderId: selectedElderId, message: text, localMemories: localMems)
            guard !Task.isCancelled else { return }
            playedIds.insert(res.message.id)
            statusBanner = nil
            await refreshState()
            guard !Task.isCancelled else { return }
            if res.call_caregiver == true || res.call_family == true {
                liveCall.start(baseURL: APIClient.shared.baseURL, elderId: selectedElderId) {
                    Task { await refreshState() }
                }
            } else {
                if autoPlayVoice {
                    await playMessage(res.message)
                }
                if res.open_camera == true {
                    visionSource = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
                    showVisionPicker = true
                }
            }
        } catch {
            statusBanner = "发送失败，请检查内网后端"
        }
    }

    private func triggerProactive(_ type: String) async {
        guard !isSending else { return }
        isSending = true
        statusBanner = type == "schedule" ? "正在播报日程提醒…" : "小伴正在组织语言…"
        defer {
            isSending = false
            if statusBanner == "正在播报日程提醒…" || statusBanner == "小伴正在组织语言…" {
                statusBanner = nil
            }
        }
        do {
            let res = try await APIClient.shared.triggerProactive(elderId: selectedElderId, triggerType: type)
            playedIds.insert(res.message.id)
            statusBanner = nil
            await refreshState()
            if autoPlayVoice {
                await playMessage(res.message)
            }
        } catch {
            statusBanner = "请求超时或失败，请检查内网连接"
        }
    }

    private func playMessage(_ msg: ChatMessage) async {
        // 防止轮询与主动请求并发导致同一条语音播放两次
        if activeAudioMsgId == msg.id { return }
        activeAudioMsgId = msg.id
        playedIds.insert(msg.id)
        var path = msg.audio_url
        if path == nil {
            if let tts = try? await APIClient.shared.fetchTTS(text: msg.content), tts.ok {
                path = tts.audio_url
            }
        }
        guard activeAudioMsgId == msg.id,
              let audioPath = path,
              let data = try? await APIClient.shared.downloadAudioData(audioPath: audioPath) else {
            if activeAudioMsgId == msg.id { activeAudioMsgId = nil }
            return
        }
        audio.playWAVData(data)
        activeAudioMsgId = nil
    }
}

struct IncomingCallOverlay: View {
    let callerName: String
    let elderSubtitle: String
    let isFamilyCall: Bool
    let isRinging: Bool
    let isOutgoing: Bool
    let isMuted: Bool
    let isVideoEnabled: Bool
    let remoteVideoImage: UIImage?
    let localCaptureSession: AVCaptureSession?
    let onToggleMute: () -> Void
    let onToggleVideo: () -> Void
    let onAnswer: () -> Void
    let onHangup: () -> Void

    @State private var callSeconds = 0
    @State private var pulse = false
    @State private var pipOffset: CGSize = .zero
    @GestureState private var pipDrag: CGSize = .zero

    private var formattedTime: String {
        String(format: "%02d:%02d", callSeconds / 60, callSeconds % 60)
    }

    var body: some View {
        ZStack {
            // 高级深空蓝紫渐变背景
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.19, blue: 0.34), Color(red: 0.07, green: 0.09, blue: 0.16), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            // 对方实时视频画面（全屏铺底）
            if let remoteImg = remoteVideoImage {
                Image(uiImage: remoteImg)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                    .overlay(
                        LinearGradient(
                            colors: [.black.opacity(0.45), .clear, .black.opacity(0.65)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()
                    )
            } else {
                Circle()
                    .fill(Color.blue.opacity(0.18))
                    .frame(width: 340, height: 340)
                    .blur(radius: 60)
                    .offset(y: -160)
            }

            // 右上角可自由拖拽的本地画中画摄像头预览
            if isVideoEnabled, let session = localCaptureSession {
                VStack {
                    HStack {
                        Spacer()
                        LocalCameraPreview(session: session)
                            .frame(width: 108, height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.75), lineWidth: 2))
                            .shadow(radius: 12)
                            .offset(
                                x: pipOffset.width + pipDrag.width,
                                y: pipOffset.height + pipDrag.height
                            )
                            .gesture(
                                DragGesture()
                                    .updating($pipDrag) { value, state, _ in
                                        state = value.translation
                                    }
                                    .onEnded { value in
                                        pipOffset.width += value.translation.width
                                        pipOffset.height += value.translation.height
                                    }
                            )
                            .padding(.top, 54)
                            .padding(.trailing, 16)
                    }
                    Spacer()
                }
            }

            VStack {
                // 顶部来源标签
                HStack(spacing: 6) {
                    Image(systemName: isVideoEnabled || remoteVideoImage != nil ? "video.fill" : "phone.badge.waveform.fill")
                        .foregroundStyle(.green)
                    Text(isRinging ? (isFamilyCall ? "家人亲情来电" : "养老院内部呼叫") : (isOutgoing ? (isFamilyCall ? "正在呼叫家人…" : "正在呼叫护理员…") : "通话中 \(formattedTime)"))
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.black.opacity(0.35))
                .clipShape(Capsule())
                .padding(.top, 56)

                Spacer()

                // 对方未开视频时显示头像与波纹
                if remoteVideoImage == nil {
                    VStack(spacing: 18) {
                        ZStack {
                            if isRinging {
                                Circle()
                                    .stroke(Color.green.opacity(0.28), lineWidth: 2)
                                    .frame(width: 170, height: 170)
                                    .scaleEffect(pulse ? 1.25 : 0.9)
                                    .opacity(pulse ? 0 : 0.9)
                                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)

                                Circle()
                                    .stroke(Color.green.opacity(0.35), lineWidth: 2)
                                    .frame(width: 142, height: 142)
                                    .scaleEffect(pulse ? 1.15 : 0.95)
                                    .opacity(pulse ? 0.1 : 0.8)
                                    .animation(.easeOut(duration: 1.6).delay(0.4).repeatForever(autoreverses: false), value: pulse)
                            }

                            if let pImg = loadElderPortrait(isFamilyCall ? "family_xiaoyu" : "caregiver_li") {
                                Image(uiImage: pImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 112, height: 112)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.65), lineWidth: 3))
                                    .shadow(color: .blue.opacity(0.45), radius: 20, y: 8)
                            } else {
                                Text("护")
                                    .font(.system(size: 44, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 112, height: 112)
                                    .background(
                                        LinearGradient(colors: [Color(red: 0.32, green: 0.55, blue: 1.0), .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    )
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 3))
                                    .shadow(color: .blue.opacity(0.45), radius: 20, y: 8)
                            }
                        }

                        Text(isFamilyCall ? "外孙小宇" : callerName)
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)

                        Text(elderSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.65))

                        Text(isRinging ? "正在呼叫您，请点击下方绿色按钮接听" : (isOutgoing ? (isFamilyCall ? "正在为您接通外孙小宇…" : "正在为您接通当班护理员…") : "语音通话中 \(formattedTime)"))
                            .font(.callout.weight(.medium))
                            .foregroundStyle(isRinging ? .green : .white.opacity(0.85))
                            .padding(.top, 2)
                    }
                }

                Spacer()

                // 底部大号圆形按钮组
                HStack(spacing: isRinging ? 64 : 34) {
                    if !isRinging {
                        Button(action: onToggleMute) {
                            VStack(spacing: 8) {
                                Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                                    .font(.title2.bold())
                                    .foregroundStyle(isMuted ? .black : .white)
                                    .frame(width: 66, height: 66)
                                    .background(isMuted ? Color.white : Color.white.opacity(0.2))
                                    .clipShape(Circle())
                                Text(isMuted ? "已静音" : "静音")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }
                    }

                    Button(action: onHangup) {
                        VStack(spacing: 8) {
                            Image(systemName: "phone.down.fill")
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                                .frame(width: 72, height: 72)
                                .background(Color.red)
                                .clipShape(Circle())
                                .shadow(color: .red.opacity(0.45), radius: 14, y: 6)
                            Text(isRinging ? "拒绝" : "挂断")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }

                    if isRinging {
                        Button(action: onAnswer) {
                            VStack(spacing: 8) {
                                Image(systemName: "phone.fill")
                                    .font(.title2.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 72, height: 72)
                                    .background(Color.green)
                                    .clipShape(Circle())
                                    .shadow(color: .green.opacity(0.45), radius: 14, y: 6)
                                Text("接听")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }
                    } else {
                        Button(action: onToggleVideo) {
                            VStack(spacing: 8) {
                                Image(systemName: isVideoEnabled ? "video.fill" : "video.slash.fill")
                                    .font(.title2.bold())
                                    .foregroundStyle(isVideoEnabled ? .black : .white)
                                    .frame(width: 66, height: 66)
                                    .background(isVideoEnabled ? Color.white : Color.white.opacity(0.2))
                                    .clipShape(Circle())
                                Text(isVideoEnabled ? "关摄像头" : "开摄像头")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }
                    }
                }
                .padding(.bottom, 52)
            }
        }
        .onAppear {
            pulse = true
        }
        .onDisappear {
            ElderRingtonePlayer.shared.stopRinging()
        }
        .task(id: "\(isRinging)-\(isOutgoing)") {
            if isRinging {
                ElderRingtonePlayer.shared.startRinging()
                while !Task.isCancelled {
                    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                    try? await Task.sleep(for: .seconds(2.0))
                }
                ElderRingtonePlayer.shared.stopRinging()
            } else if isOutgoing {
                ElderRingtonePlayer.shared.startRinging()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.2))
                }
                ElderRingtonePlayer.shared.stopRinging()
            } else {
                ElderRingtonePlayer.shared.stopRinging()
                callSeconds = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.0))
                    callSeconds += 1
                }
            }
        }
    }
}

struct FallAlertOverlay: View {
    let secondsRemaining: Int
    let onCancel: () -> Void
    let onConfirmNow: () -> Void

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.72, green: 0.08, blue: 0.12), Color(red: 0.35, green: 0.03, blue: 0.06)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                Image(systemName: "figure.fall")
                    .font(.system(size: 70))
                    .foregroundStyle(.white)
                    .padding(28)
                    .background(.white.opacity(0.18))
                    .clipShape(Circle())

                Text("检测到疑似摔倒！")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)

                Text("若您安全无碍，请点击下方取消；\n\(secondsRemaining) 秒后将自动紧急呼叫护理员")
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal)

                Text("\(secondsRemaining)")
                    .font(.system(size: 64, weight: .heavy, design: .rounded))
                    .foregroundStyle(.yellow)

                Spacer()

                VStack(spacing: 14) {
                    Button(action: onCancel) {
                        Text("我没事，取消警报")
                            .font(.title3.bold())
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 60)
                            .background(.white)
                            .clipShape(Capsule())
                    }

                    Button(action: onConfirmNow) {
                        Text("立即呼叫护理员救援")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 58)
                            .background(Color.orange)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 44)
            }
        }
    }
}

struct SettingsSheet: View {
    @Binding var serverURL: String
    @Binding var selectedElderId: String
    @Binding var autoPlayVoice: Bool
    @Binding var fontSize: Double
    @Binding var fallDetectionEnabled: Bool
    let elders: [ElderProfile]
    let onTestFall: () -> Void
    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("后端服务地址") {
                    TextField("https://xiaoban.qianqiu.dev", text: $serverURL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                }

                Section("当前服务老人") {
                    Picker("选择老人", selection: $selectedElderId) {
                        ForEach(elders) { e in
                            Text("\(e.name) · \(e.room)").tag(e.id)
                        }
                    }
                }

                Section("AI 模型引擎（全套切换）") {
                    Button("切换为全套豆包（对话 + 甜美桃子语音）") {
                        Task { try? await APIClient.shared.switchProviderPreset("doubao") }
                    }
                    Button("切换为全套小米 MiMo（对话 + 语音）") {
                        Task { try? await APIClient.shared.switchProviderPreset("mimo") }
                    }
                }

                Section("安全守护与跌倒检测") {
                    Toggle("开启加速度摔倒检测", isOn: $fallDetectionEnabled)
                    Button("测试摔倒警报倒计时", role: .destructive, action: onTestFall)
                }

                Section("适老化偏好") {
                    Toggle("自动语音播报", isOn: $autoPlayVoice)
                    Picker("字幕字号", selection: $fontSize) {
                        Text("标准 (18pt)").tag(18.0)
                        Text("大字 (20pt)").tag(20.0)
                        Text("特大字 (24pt)").tag(24.0)
                    }
                }
            }
            .navigationTitle("老人端设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: onSave)
                }
            }
        }
    }
}

struct CallTargetDrawerSheet: View {
    let isDoubaoActive: Bool
    let onCallDoubao: () -> Void
    let onCallCaregiver: () -> Void
    let onCallFamily: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text("您想给谁打电话？")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Text("点击头像即可直接发起实时通话")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 10)

            // 豆包 AI 实时语音电话横条卡片
            Button(action: onCallDoubao) {
                HStack(spacing: 12) {
                    if let avImg = cachedAvatarImage {
                        Image(uiImage: avImg)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 48, height: 48)
                            .clipShape(Circle())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isDoubaoActive ? "挂断小伴 AI 实时电话" : "跟小伴打语音电话")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.primary)
                        Text("豆包实时语音 · 甜美桃子音色，可随时打断")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: isDoubaoActive ? "phone.down.fill" : "waveform.circle.fill")
                        .font(.title2)
                        .foregroundStyle(isDoubaoActive ? .red : .purple)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke((isDoubaoActive ? Color.red : Color.purple).opacity(0.28), lineWidth: 1.5)
                )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)

            HStack(spacing: 14) {
                Button(action: onCallCaregiver) {
                    VStack(spacing: 10) {
                        ZStack(alignment: .bottomTrailing) {
                            if let cgImg = loadElderPortrait("caregiver_li") {
                                Image(uiImage: cgImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 72, height: 72)
                                    .clipShape(Circle())
                            } else {
                                Circle()
                                    .fill(Color.blue)
                                    .frame(width: 72, height: 72)
                            }
                            Image(systemName: "cross.case.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(Color.green, in: Circle())
                                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        }

                        VStack(spacing: 2) {
                            Text("小李护理员")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.primary)
                            Text("当班护工 · 24h值守")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Label("立即呼叫", systemImage: "phone.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.green, in: Capsule())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.green.opacity(0.25), lineWidth: 1.5)
                    )
                }
                .buttonStyle(.plain)

                Button(action: onCallFamily) {
                    VStack(spacing: 10) {
                        ZStack(alignment: .bottomTrailing) {
                            if let fmImg = loadElderPortrait("family_xiaoyu") {
                                Image(uiImage: fmImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 72, height: 72)
                                    .clipShape(Circle())
                            } else {
                                Circle()
                                    .fill(Color.orange)
                                    .frame(width: 72, height: 72)
                            }
                            Image(systemName: "heart.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(Color.pink, in: Circle())
                                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        }

                        VStack(spacing: 2) {
                            Text("外孙小宇")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.primary)
                            Text("绑定家人 · 亲情连线")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Label("立即呼叫", systemImage: "phone.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.orange, in: Capsule())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.orange.opacity(0.25), lineWidth: 1.5)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            Spacer(minLength: 0)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

struct HistorySheet: View {
    let messages: [ChatMessage]
    @Binding var textInput: String
    let isSending: Bool
    let onSendText: () -> Void
    let onReplay: (ChatMessage) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(messages) { msg in
                            if msg.role == "elder" {
                                HStack {
                                    Spacer()
                                    Text(msg.content)
                                        .padding(12)
                                        .background(Color.blue.opacity(0.14))
                                        .clipShape(RoundedRectangle(cornerRadius: 16))
                                }
                            } else {
                                HStack(alignment: .top, spacing: 10) {
                                    Text("伴")
                                        .font(.caption.bold())
                                        .foregroundStyle(.white)
                                        .frame(width: 28, height: 28)
                                        .background(Color.blue)
                                        .clipShape(Circle())
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(msg.content)
                                            .font(.body)
                                        Button {
                                            onReplay(msg)
                                        } label: {
                                            Label("重听", systemImage: "speaker.wave.2")
                                                .font(.caption)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                        }
                    }
                    .padding()
                }

                HStack(spacing: 8) {
                    TextField("输入想说的话…", text: $textInput)
                        .textFieldStyle(.roundedBorder)
                    Button("发送", action: onSendText)
                        .buttonStyle(.borderedProminent)
                        .disabled(isSending || textInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
            }
            .navigationTitle("对话记录")
        }
    }
}

struct MusicPlayerCard: View {
    let title: String
    let artist: String
    let coverURL: String?
    let isPaused: Bool
    let currentTime: Double
    let duration: Double
    let onRewind: () -> Void
    let onTogglePlay: () -> Void
    let onForward: () -> Void
    let onStop: () -> Void

    private func fmt(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Group {
                    if let cStr = coverURL, let cURL = URL(string: cStr) {
                        AsyncImage(url: cURL) { phase in
                            if let img = phase.image {
                                img.resizable().scaledToFill()
                            } else {
                                LinearGradient(colors: [.blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    .overlay(Image(systemName: "music.note").font(.system(size: 16, weight: .bold)).foregroundStyle(.white))
                            }
                        }
                    } else {
                        LinearGradient(colors: [.blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(Image(systemName: "music.note").font(.system(size: 16, weight: .bold)).foregroundStyle(.white))
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text("《\(title)》")
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                    Text(artist)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(action: onStop) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }

            if duration > 0 {
                VStack(spacing: 2) {
                    ProgressView(value: min(currentTime, duration), total: duration)
                        .tint(.blue)
                    HStack {
                        Text(fmt(currentTime)).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        Spacer()
                        Text(fmt(duration)).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 26) {
                Button(action: onRewind) {
                    Image(systemName: "gobackward.15")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                }
                Button(action: onTogglePlay) {
                    Image(systemName: isPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.blue)
                }
                Button(action: onForward) {
                    Image(systemName: "goforward.15")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
        }
        .padding(12)
        .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.blue.opacity(0.2), lineWidth: 1))
    }
}

struct DoubaoCallOverlay: View {
    let statusText: String
    let liveUserText: String
    let liveAgentText: String
    let isMuted: Bool
    let onToggleMute: () -> Void
    let onHangup: () -> Void

    @State private var callSeconds = 0
    @State private var pulse = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.16, blue: 0.32),
                    Color(red: 0.11, green: 0.24, blue: 0.42),
                    Color(red: 0.06, green: 0.11, blue: 0.20),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            // 顶部柔光晕（海蓝暖光，无紫色）
            Circle()
                .fill(Color.cyan.opacity(0.16))
                .frame(width: 320, height: 320)
                .blur(radius: 70)
                .offset(x: -80, y: -220)

            Circle()
                .fill(Color.blue.opacity(0.2))
                .frame(width: 300, height: 300)
                .blur(radius: 75)
                .offset(x: 90, y: 180)

            VStack(spacing: 0) {
                // 顶部通话状态胶囊
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                    Text(String(format: "通话中  %02d:%02d", callSeconds / 60, callSeconds % 60))
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.14), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                .padding(.top, 20)

                Spacer()

                // 中央小伴头像 + 双层呼吸光环
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.14), lineWidth: 1.5)
                            .frame(width: 184, height: 184)
                            .scaleEffect(pulse ? 1.12 : 0.96)
                            .opacity(pulse ? 0.25 : 0.65)
                            .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: pulse)

                        Circle()
                            .fill(Color.cyan.opacity(0.2))
                            .frame(width: 154, height: 154)
                            .scaleEffect(pulse ? 1.07 : 0.98)
                            .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: pulse)

                        if let img = cachedAvatarImage {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 130, height: 130)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 3))
                                .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                        }
                    }

                    VStack(spacing: 4) {
                        Text("小伴")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                        Text(isMuted ? "麦克风已静音" : "正在陪您聊天 · 随时可插话")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }

                Spacer()

                // 无边框悬浮实时字幕区
                VStack(spacing: 12) {
                    if !liveUserText.isEmpty {
                        Text("我说：\(liveUserText)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .lineLimit(2)
                    }

                    Text(liveAgentText.isEmpty ? "我在听，您想聊什么直接说就行呀…" : liveAgentText)
                        .font(.system(size: 20, weight: .medium))
                        .lineSpacing(5)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                }
                .padding(.horizontal, 28)

                Spacer()

                // 底部极简大号圆形通话控制键（无厚重灰框）
                HStack(spacing: 64) {
                    Button(action: onToggleMute) {
                        VStack(spacing: 10) {
                            Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(isMuted ? .black : .white)
                                .frame(width: 70, height: 70)
                                .background(isMuted ? Color.white : Color.white.opacity(0.18), in: Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                            Text(isMuted ? "已静音" : "静音")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }

                    Button(action: onHangup) {
                        VStack(spacing: 10) {
                            Image(systemName: "phone.down.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(.white)
                                .frame(width: 72, height: 72)
                                .background(
                                    LinearGradient(colors: [Color(red: 1.0, green: 0.28, blue: 0.28), Color(red: 0.88, green: 0.14, blue: 0.22)], startPoint: .top, endPoint: .bottom),
                                    in: Circle()
                                )
                                .shadow(color: .red.opacity(0.45), radius: 14, y: 6)
                            Text("挂断")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                }
                .padding(.bottom, 44)
            }
        }
        .onAppear { pulse = true }
        .task {
            callSeconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.0))
                callSeconds += 1
            }
        }
    }
}

struct CameraImagePicker: UIViewControllerRepresentable {
    let sourceType: UIImagePickerController.SourceType
    let onImagePicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = sourceType
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraImagePicker
        init(_ parent: CameraImagePicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onImagePicked(img)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
