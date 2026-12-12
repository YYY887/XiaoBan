import AudioToolbox
import AVFoundation
import SwiftUI
import UIKit

struct ContentView: View {
    @State private var elders: [ElderProfile] = []
    @State private var selectedElderId = "elder_zhang"
    @State private var elderState: ElderStateResponse?
    @State private var report: FamilyReportResponse?
    @StateObject private var liveCall = LiveCallEngine()

    @State private var senderName = "外孙小宇（家属）"
    @State private var messageText = ""
    @State private var remTitle = ""
    @State private var remTime = "16:00"
    @State private var toastMsg: String?

    @State private var showSettings = false
    @State private var serverURL = APIClient.shared.baseURL

    var body: some View {
        ZStack {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 16) {
                        // 顶部老人亲情卡 + 在线通话
                        VStack(spacing: 14) {
                            HStack(spacing: 12) {
                                Text(elderState?.elder.avatar_text ?? "张")
                                    .font(.title2.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 52, height: 52)
                                    .background(LinearGradient(colors: [.orange, .red.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(elderState?.elder.name ?? "加载中") · \(elderState?.elder.age ?? 78)岁")
                                        .font(.headline)
                                    Text("\(elderState?.elder.room ?? "") · \(elderState?.live_state.location ?? "")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }

                            Button {
                                Task {
                                    try? await APIClient.shared.callElder(elderId: selectedElderId, caller: senderName)
                                    await refreshAll()
                                }
                            } label: {
                                Label("在线给\(elderState?.elder.name ?? "老人")打音视频电话", systemImage: "phone.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 46)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.green)
                            .clipShape(Capsule())
                        }
                        .padding()
                        .background(LinearGradient(colors: [Color.orange.opacity(0.08), .white], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)

                        if let toastMsg {
                            Text(toastMsg)
                                .font(.caption.bold())
                                .foregroundStyle(.green)
                                .padding(8)
                                .frame(maxWidth: .infinity)
                                .background(Color.green.opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }

                        // 给老人说些话
                        VStack(alignment: .leading, spacing: 10) {
                            Label("给老人说些话（自动语音播报）", systemImage: "heart.fill")
                                .font(.subheadline.bold())
                                .foregroundStyle(.orange)

                            TextField("输入亲情留言（如：外婆周末来看您）", text: $messageText)
                                .textFieldStyle(.roundedBorder)

                            Button("发送亲情留言") {
                                let txt = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !txt.isEmpty else { return }
                                messageText = ""
                                Task {
                                    try? await APIClient.shared.sendFamilyMessage(elderId: selectedElderId, senderName: senderName, message: txt)
                                    toastMsg = "已发送，老人端将自动语音播报"
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .padding()
                        .background(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(color: .black.opacity(0.04), radius: 6, y: 2)

                        // 为老人设置提醒
                        VStack(alignment: .leading, spacing: 10) {
                            Label("为老人设置生活提醒", systemImage: "bell.fill")
                                .font(.subheadline.bold())
                                .foregroundStyle(.blue)

                            HStack {
                                TextField("16:00", text: $remTime)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 82)
                                TextField("提醒内容（如：晒太阳）", text: $remTitle)
                                    .textFieldStyle(.roundedBorder)
                            }

                            Button("添加提醒") {
                                let t = remTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !t.isEmpty else { return }
                                remTitle = ""
                                Task {
                                    try? await APIClient.shared.addReminder(elderId: selectedElderId, title: t, timeStr: remTime)
                                    toastMsg = "已为老人添加生活提醒"
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .padding()
                        .background(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(color: .black.opacity(0.04), radius: 6, y: 2)

                        // 今日关怀日报
                        if let r = report {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("今日脱敏关怀日报")
                                    .font(.subheadline.bold())
                                Text(r.mood_summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ForEach(r.highlights, id: \.self) { h in
                                    Text("• \(h)").font(.caption)
                                }
                                Text(r.pending_notice)
                                    .font(.caption2)
                                    .foregroundStyle(.blue)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.blue.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .padding()
                            .background(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
                        }
                    }
                    .padding()
                }
                .background(Color(.systemGroupedBackground))
                .navigationTitle("AI暖伴 · 家人端")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showSettings = true } label: {
                            Image(systemName: "gearshape.fill")
                        }
                    }
                }
            }

            // 全屏音视频通话覆盖层
            if let callStatus = elderState?.live_state.call_status,
               callStatus == "calling_family" || callStatus == "ringing_elder_family" || callStatus == "in_call_family" {
                FamilyCallOverlay(
                    elderName: elderState?.elder.name ?? "老人",
                    isIncoming: callStatus == "calling_family",
                    isRingingOut: callStatus == "ringing_elder_family",
                    isMuted: liveCall.isMuted,
                    isVideoEnabled: liveCall.isVideoEnabled,
                    remoteVideoImage: liveCall.remoteVideoImage,
                    localCaptureSession: liveCall.captureSession,
                    onToggleMute: { liveCall.toggleMute() },
                    onToggleVideo: { liveCall.toggleVideo() },
                    onAnswer: {
                        FamilyRingtonePlayer.shared.stopRinging()
                        Task {
                            try? await APIClient.shared.answerCall(elderId: selectedElderId)
                            liveCall.start(baseURL: APIClient.shared.baseURL, elderId: selectedElderId) {
                                Task { await refreshAll() }
                            }
                            await refreshAll()
                        }
                    },
                    onHangup: {
                        liveCall.sendHangupAndStop()
                        Task {
                            try? await APIClient.shared.hangupCall(elderId: selectedElderId)
                            await refreshAll()
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                Form {
                    Section("后端服务地址") {
                        TextField("https://xiaoban.qianqiu.dev", text: $serverURL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                    }
                    Section("家人身份与关心老人") {
                        TextField("我的称呼", text: $senderName)
                        Picker("关心老人", selection: $selectedElderId) {
                            ForEach(elders) { e in
                                Text("\(e.name) · \(e.room)").tag(e.id)
                            }
                        }
                    }
                }
                .navigationTitle("家人端设置")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            APIClient.shared.baseURL = serverURL
                            showSettings = false
                            Task { await refreshAll() }
                        }
                    }
                }
            }
        }
        .task {
            restoreCached()
            await refreshAll()
            while !Task.isCancelled {
                let isRinging = (elderState?.live_state.call_status ?? "idle") != "idle"
                try? await Task.sleep(for: isRinging ? .milliseconds(500) : .seconds(2.5))
                await refreshAll()
            }
        }
    }

    private func restoreCached() {
        if let d = UserDefaults.standard.data(forKey: "cached_fm_elders"),
           let list = try? JSONDecoder().decode([ElderProfile].self, from: d), !list.isEmpty {
            elders = list
        }
        if let d = UserDefaults.standard.data(forKey: "cached_fm_state_\(selectedElderId)"),
           let st = try? JSONDecoder().decode(ElderStateResponse.self, from: d) {
            elderState = st
        }
        if let d = UserDefaults.standard.data(forKey: "cached_fm_report_\(selectedElderId)"),
           let rep = try? JSONDecoder().decode(FamilyReportResponse.self, from: d) {
            report = rep
        }
    }

    private func refreshAll() async {
        do {
            elders = try await APIClient.shared.fetchElders()
            if let d = try? JSONEncoder().encode(elders) {
                UserDefaults.standard.set(d, forKey: "cached_fm_elders")
            }
            let state = try await APIClient.shared.fetchElderState(elderId: selectedElderId)
            elderState = state
            if let d = try? JSONEncoder().encode(state) {
                UserDefaults.standard.set(d, forKey: "cached_fm_state_\(selectedElderId)")
            }
            report = try? await APIClient.shared.fetchReport(elderId: selectedElderId)
            if let rep = report, let d = try? JSONEncoder().encode(rep) {
                UserDefaults.standard.set(d, forKey: "cached_fm_report_\(selectedElderId)")
            }
            if state.live_state.call_status == "in_call_family" && !liveCall.isConnected {
                FamilyRingtonePlayer.shared.stopRinging()
                liveCall.start(baseURL: APIClient.shared.baseURL, elderId: selectedElderId) {
                    Task { await refreshAll() }
                }
            } else if state.live_state.call_status == "idle" && liveCall.isConnected {
                liveCall.stop()
            }
        } catch {
            // ignore
        }
    }
}

struct FamilyCallOverlay: View {
    let elderName: String
    let isIncoming: Bool
    let isRingingOut: Bool
    let isMuted: Bool
    let isVideoEnabled: Bool
    let remoteVideoImage: UIImage?
    let localCaptureSession: AVCaptureSession?
    let onToggleMute: () -> Void
    let onToggleVideo: () -> Void
    let onAnswer: () -> Void
    let onHangup: () -> Void

    @State private var callSeconds = 0

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.12, green: 0.19, blue: 0.28), .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            if let remoteImg = remoteVideoImage {
                Image(uiImage: remoteImg).resizable().scaledToFill().ignoresSafeArea()
            }

            if isVideoEnabled, let session = localCaptureSession {
                VStack {
                    HStack {
                        Spacer()
                        LocalCameraPreview(session: session)
                            .frame(width: 100, height: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .padding(.top, 54)
                            .padding(.trailing, 16)
                    }
                    Spacer()
                }
            }

            VStack {
                Text(isIncoming ? "\(elderName) 来电" : (isRingingOut ? "正在呼叫\(elderName)…" : String(format: "亲情通话中 %02d:%02d", callSeconds / 60, callSeconds % 60)))
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .padding(.top, 54)

                Spacer()

                if remoteVideoImage == nil {
                    Text(elderName).font(.largeTitle.bold()).foregroundStyle(.white)
                }

                Spacer()

                HStack(spacing: 36) {
                    if !isIncoming {
                        Button(action: onToggleMute) {
                            Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                                .font(.title2).foregroundStyle(isMuted ? .black : .white)
                                .frame(width: 64, height: 64)
                                .background(isMuted ? .white : .white.opacity(0.2)).clipShape(Circle())
                        }
                    }

                    Button(action: onHangup) {
                        Image(systemName: "phone.down.fill")
                            .font(.title2).foregroundStyle(.white)
                            .frame(width: 68, height: 68)
                            .background(Color.red).clipShape(Circle())
                    }

                    if isIncoming {
                        Button(action: onAnswer) {
                            Image(systemName: "phone.fill")
                                .font(.title2).foregroundStyle(.white)
                                .frame(width: 68, height: 68)
                                .background(Color.green).clipShape(Circle())
                        }
                    } else {
                        Button(action: onToggleVideo) {
                            Image(systemName: isVideoEnabled ? "video.fill" : "video.slash.fill")
                                .font(.title2).foregroundStyle(isVideoEnabled ? .black : .white)
                                .frame(width: 64, height: 64)
                                .background(isVideoEnabled ? .white : .white.opacity(0.2)).clipShape(Circle())
                        }
                    }
                }
                .padding(.bottom, 50)
            }
        }
        .onDisappear {
            FamilyRingtonePlayer.shared.stopRinging()
        }
        .task(id: "\(isIncoming)-\(isRingingOut)") {
            if isIncoming {
                FamilyRingtonePlayer.shared.startRinging()
                while !Task.isCancelled {
                    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                    try? await Task.sleep(for: .seconds(2.0))
                }
                FamilyRingtonePlayer.shared.stopRinging()
            } else if isRingingOut {
                FamilyRingtonePlayer.shared.startRinging()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.2))
                }
                FamilyRingtonePlayer.shared.stopRinging()
            } else {
                FamilyRingtonePlayer.shared.stopRinging()
                callSeconds = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.0))
                    callSeconds += 1
                }
            }
        }
    }
}
