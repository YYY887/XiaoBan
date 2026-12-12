import AudioToolbox
import AVFoundation
import SwiftUI
import UIKit

private let cgCachedAvatar: UIImage? = {
    guard let url = Bundle.module.url(forResource: "xiaoban-avatar", withExtension: "jpg") else { return nil }
    return UIImage(contentsOfFile: url.path)
}()

private func cgPortraitImage(for key: String) -> UIImage? {
    let res: String
    switch key {
    case "elder_zhang", "张阿姨": res = "elder_zhang"
    case "elder_wang", "王爷爷": res = "elder_wang"
    case "elder_li", "李奶奶": res = "elder_li"
    case "caregiver", "小李护理员": res = "caregiver_li"
    case "family", "外孙小宇": res = "family_xiaoyu"
    default: res = key
    }
    guard let url = Bundle.module.url(forResource: res, withExtension: "jpg") else { return nil }
    return UIImage(contentsOfFile: url.path)
}

struct CaregiverChatItem: Identifiable, Codable {
    let id: String
    let isCaregiver: Bool
    let content: String
    let actions: [String]
    let ticketId: String?
    let isRisk: Bool
}

private let cgChatStorageKey = "cg_chat_history_v1"

private func cgDefaultGreeting() -> CaregiverChatItem {
    CaregiverChatItem(
        id: "init",
        isCaregiver: false,
        content: "小李护理员您好！我是协同总管小伴。点输入框左边 + 号可 @指定老人 或 @全部老人 发布提醒，也可以直接问我“全部老人情况怎么样”。",
        actions: [],
        ticketId: nil,
        isRisk: false
    )
}

private func loadSavedCaregiverChat() -> [CaregiverChatItem] {
    if let data = UserDefaults.standard.data(forKey: cgChatStorageKey),
       let items = try? JSONDecoder().decode([CaregiverChatItem].self, from: data),
       !items.isEmpty {
        return items
    }
    return [cgDefaultGreeting()]
}

private func saveCaregiverChat(_ items: [CaregiverChatItem]) {
    let trimmed = Array(items.suffix(80))
    if let data = try? JSONEncoder().encode(trimmed) {
        UserDefaults.standard.set(data, forKey: cgChatStorageKey)
    }
}

struct ContentView: View {
    @AppStorage("app_role_mode") private var roleMode: String = "caregiver" // caregiver | family
    @State private var selectedTab = 0
    @State private var overview: OverviewResponse?
    @State private var selectedElderId = "elder_zhang"
    @State private var elderState: ElderStateResponse?
    @StateObject private var liveCall = LiveCallEngine()
    @StateObject private var voiceRecorder = CaregiverVoiceRecorder()
    @State private var isTranscribing = false
    @State private var familyMsgText = ""
    @State private var familyRemTitle = ""
    @State private var familyRemTime = "18:00"
    @State private var familyReport: FamilyReportResponse?
    @State private var familySentTip: String?

    @State private var chatHistory: [CaregiverChatItem] = loadSavedCaregiverChat()
    @State private var commandText = ""
    @State private var isExecuting = false
    @State private var showMentionPicker = false

    @State private var workspaceFilter = 0 // 0 待处理, 1 已归档
    @State private var showAddReminder = false
    @State private var newRemTitle = ""
    @State private var newRemTime = "15:30"

    @State private var selectedDetailElderId: String?
    @State private var showAddElder = false
    @State private var newElderName = ""
    @State private var newElderAge = "78"
    @State private var newElderRoom = "C区 302室"

    @State private var vitalAnalysis: VitalAnalysisResponse?
    @State private var isAnalyzingVital = false

    @State private var serverURL = APIClient.shared.baseURL
    @State private var seenTicketIds: Set<String> = []
    @State private var seenInquiryIds: Set<String> = []
    @State private var initialized = false
    @State private var topAlertBanner: String?

    var globalPendingCount: Int {
        overview?.global_pending_tickets.count ?? 0
    }

    var body: some View {
        ZStack {
            if roleMode == "family" {
                TabView(selection: $selectedTab) {
                    familyHomeTab
                        .tabItem {
                            Label("亲情关怀", systemImage: "heart.circle.fill")
                        }
                        .tag(0)

                    familyReportTab
                        .tabItem {
                            Label("关怀日报", systemImage: "doc.text.fill")
                        }
                        .tag(1)

                    profileTab
                        .tabItem {
                            Label("个人设置", systemImage: "person.crop.circle.fill")
                        }
                        .tag(2)
                }
                .tint(.orange)
            } else {
                TabView(selection: $selectedTab) {
                    // 1. 小助手
                    assistantTab
                        .tabItem {
                            Label("小助手", systemImage: "bubble.left.and.bubble.right.fill")
                        }
                        .tag(0)

                    // 2. 工作台
                    workspaceTab
                        .tabItem {
                            Label("工作台", systemImage: "checklist")
                        }
                        .badge(globalPendingCount)
                        .tag(1)

                    // 3. 老人管理
                    elderManagementTab
                        .tabItem {
                            Label("老人管理", systemImage: "person.2.fill")
                        }
                        .tag(2)

                    // 4. 个人中心
                    profileTab
                        .tabItem {
                            Label("个人中心", systemImage: "person.crop.circle.fill")
                        }
                        .tag(3)
                }
            }

            // 全屏音视频通话覆盖层（按当前角色隔离）
            if let callStatus = elderState?.live_state.call_status,
               (roleMode == "caregiver" && (callStatus == "calling_caregiver" || callStatus == "ringing_elder" || callStatus == "in_call"))
               || (roleMode == "family" && (callStatus == "calling_family" || callStatus == "ringing_elder_family" || callStatus == "in_call_family")) {
                CaregiverCallOverlay(
                    elderId: elderState?.elder.id ?? selectedElderId,
                    elderName: elderState?.elder.name ?? "老人",
                    elderRoom: elderState?.elder.room ?? "",
                    isIncoming: callStatus == "calling_caregiver" || callStatus == "calling_family",
                    isRingingOut: callStatus == "ringing_elder" || callStatus == "ringing_elder_family",
                    isMuted: liveCall.isMuted,
                    isVideoEnabled: liveCall.isVideoEnabled,
                    remoteVideoImage: liveCall.remoteVideoImage,
                    localCaptureSession: liveCall.captureSession,
                    onToggleMute: { liveCall.toggleMute() },
                    onToggleVideo: { liveCall.toggleVideo() },
                    onAnswer: {
                        RingtonePlayer.shared.stopRinging()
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
            // 顶部实时消息提醒横幅（全页面可见）
            if let alertText = topAlertBanner {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(.white)
                        Text(alertText)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            withAnimation { topAlertBanner = nil }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.bold())
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.orange, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task {
            RingtonePlayer.shared.requestNotificationPermission()
            await refreshAll()
            while !Task.isCancelled {
                let isRinging = (elderState?.live_state.call_status ?? "idle") != "idle"
                try? await Task.sleep(for: isRinging ? .milliseconds(500) : .seconds(2.5))
                await refreshAll()
            }
        }
    }

    // MARK: - 主题色板
    private let bgSurface = Color(red: 0.955, green: 0.965, blue: 0.985)
    private let brandBlue = Color(red: 0.16, green: 0.43, blue: 0.96)
    private let brandCyan = Color(red: 0.12, green: 0.67, blue: 0.95)

    // MARK: - Tab 1: 小助手（豆包风协同对话）
    private var assistantTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 顶部精致协同状态条
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        if let img = cgCachedAvatar {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 40, height: 40)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        }
                        Circle()
                            .fill(Color.green)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("小伴协同总管")
                                .font(.system(size: 16, weight: .bold))
                            Text("AI 在线")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.12), in: Capsule())
                        }
                        Text("当前协同：\(elderState?.elder.name ?? "张阿姨") · \(elderState?.elder.room ?? "A区 203室")")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Menu {
                        ForEach(overview?.residents ?? []) { r in
                            Button {
                                selectedElderId = r.elder.id
                                Task { await refreshAll() }
                            } label: {
                                HStack {
                                    Text("\(r.elder.name)（\(r.elder.room)）")
                                    if r.elder.id == selectedElderId {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("切换")
                                .font(.system(size: 12, weight: .semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(brandBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(brandBlue.opacity(0.1), in: Capsule())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.white)
                .overlay(alignment: .bottom) { Divider().opacity(0.4) }

                // 消息流
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            ForEach(chatHistory) { item in
                                if item.isCaregiver {
                                    HStack {
                                        Spacer(minLength: 48)
                                        Text(item.content)
                                            .font(.system(size: 15))
                                            .lineSpacing(3)
                                            .padding(.horizontal, 15)
                                            .padding(.vertical, 11)
                                            .foregroundStyle(.white)
                                            .background(
                                                LinearGradient(colors: [brandBlue, brandCyan], startPoint: .topLeading, endPoint: .bottomTrailing),
                                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            )
                                            .shadow(color: brandBlue.opacity(0.18), radius: 6, y: 3)
                                    }
                                } else {
                                    HStack(alignment: .top, spacing: 10) {
                                        if let img = cgCachedAvatar {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 34, height: 34)
                                                .clipShape(Circle())
                                                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                                        }
                                        VStack(alignment: .leading, spacing: 8) {
                                            Text(item.isRisk ? "🚨 紧急预警" : "小伴协同助手")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(item.isRisk ? .red : .secondary)

                                            Text(item.content)
                                                .font(.system(size: 15))
                                                .lineSpacing(4)
                                                .foregroundStyle(.primary)
                                                .padding(14)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                        .fill(item.isRisk ? Color.red.opacity(0.06) : Color.white)
                                                )
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                        .stroke(item.isRisk ? Color.red.opacity(0.25) : Color.black.opacity(0.05), lineWidth: 1)
                                                )
                                                .shadow(color: .black.opacity(0.04), radius: 6, y: 2)

                                            if !item.actions.isEmpty {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    ForEach(item.actions, id: \.self) { act in
                                                        HStack(spacing: 5) {
                                                            Image(systemName: "checkmark.circle.fill")
                                                                .font(.system(size: 11))
                                                                .foregroundStyle(.green)
                                                            Text(act)
                                                                .font(.system(size: 12, weight: .medium))
                                                                .foregroundStyle(Color(red: 0.1, green: 0.55, blue: 0.3))
                                                        }
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(Color.green.opacity(0.1), in: Capsule())
                                                    }
                                                }
                                            }

                                            if let tid = item.ticketId {
                                                Button {
                                                    Task {
                                                        try? await APIClient.shared.confirmTicket(ticketId: tid)
                                                        await refreshAll()
                                                    }
                                                } label: {
                                                    Label("立即核实处理", systemImage: "checkmark.shield.fill")
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(.white)
                                                        .padding(.horizontal, 14)
                                                        .padding(.vertical, 8)
                                                        .background(item.isRisk ? Color.red : brandBlue, in: Capsule())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        Spacer(minLength: 28)
                                    }
                                }
                            }

                            if isExecuting {
                                HStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.85)
                                    Text("小伴正在思考并同步老人端…")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.leading, 44)
                            }
                        }
                        .padding(16)
                        .onChange(of: chatHistory.count) { _ in
                            saveCaregiverChat(chatHistory)
                            if let last = chatHistory.last?.id {
                                withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                            }
                        }
                    }
                    .background(bgSurface)
                }

                // 快捷指令条
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["全部老人情况怎么样？", "问问张阿姨今天吃了什么", "@全部老人 下午三点大厅做手指操"], id: \.self) { tip in
                            Button {
                                commandText = tip
                                sendAssistantCommand()
                            } label: {
                                Text(tip)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(brandBlue)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.white, in: Capsule())
                                    .overlay(Capsule().stroke(brandBlue.opacity(0.2), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .background(bgSurface)

                // ➕ @人员选择抽屉栏
                if showMentionPicker {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            Button {
                                commandText = "@全部老人 " + commandText
                                showMentionPicker = false
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "person.3.fill")
                                        .font(.system(size: 12))
                                    Text("@全部老人")
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(brandBlue, in: Capsule())
                            }
                            .buttonStyle(.plain)

                            ForEach(overview?.residents ?? []) { r in
                                Button {
                                    commandText = "@\(r.elder.name) " + commandText
                                    showMentionPicker = false
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(r.elder.avatar_text)
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 22, height: 22)
                                            .background(Color.orange, in: Circle())
                                        Text("@\(r.elder.name)")
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(.primary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.white, in: Capsule())
                                    .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    .background(Color.white)
                    .overlay(alignment: .top) { Divider().opacity(0.4) }
                }

                // 豆包风胶囊输入栏
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.spring(duration: 0.25)) {
                            showMentionPicker.toggle()
                        }
                    } label: {
                        Image(systemName: showMentionPicker ? "xmark" : "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(showMentionPicker ? .white : brandBlue)
                            .frame(width: 34, height: 34)
                            .background(showMentionPicker ? Color.gray : brandBlue.opacity(0.12), in: Circle())
                    }

                    TextField(
                        voiceRecorder.isRecording ? "正在录音，再次点击麦克风发送…" : (isTranscribing ? "正在语音识别…" : "发消息给小伴，或点 + @老人…"),
                        text: $commandText
                    )
                        .font(.system(size: 15))
                        .disabled(voiceRecorder.isRecording || isTranscribing)
                        .submitLabel(.send)
                        .onSubmit { sendAssistantCommand() }

                    Button {
                        toggleVoiceInput()
                    } label: {
                        Image(systemName: voiceRecorder.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(voiceRecorder.isRecording ? .white : brandBlue)
                            .frame(width: 34, height: 34)
                            .background(voiceRecorder.isRecording ? Color.red : brandBlue.opacity(0.12), in: Circle())
                    }
                    .disabled(isExecuting || isTranscribing)

                    Button {
                        sendAssistantCommand()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(
                                commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isExecuting
                                    ? Color.gray.opacity(0.35)
                                    : brandBlue,
                                in: Circle()
                            )
                    }
                    .disabled(commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isExecuting)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.black.opacity(0.07), lineWidth: 1))
                .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(bgSurface)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Tab 2: 工作台（卡片化待办与归档）
    private var workspaceTab: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 顶部统计概览卡
                    let pendingTickets = (elderState?.tickets ?? []).filter { $0.status == "pending" }
                    let activeRems = (elderState?.reminders ?? []).filter { $0.status != "completed" }
                    let doneTickets = (elderState?.tickets ?? []).filter { $0.status == "confirmed" }

                    HStack(spacing: 10) {
                        WorkspaceStatPill(title: "待确认工单", value: "\(pendingTickets.count)", color: pendingTickets.isEmpty ? .green : .red)
                        WorkspaceStatPill(title: "进行中提醒", value: "\(activeRems.count)", color: brandBlue)
                        WorkspaceStatPill(title: "已归档记录", value: "\(doneTickets.count)", color: .teal)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    // 分段胶囊切换
                    HStack(spacing: 0) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { workspaceFilter = 0 }
                        } label: {
                            Text("待处理 (\(pendingTickets.count + activeRems.count))")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .foregroundStyle(workspaceFilter == 0 ? .white : .secondary)
                                .background(workspaceFilter == 0 ? brandBlue : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { workspaceFilter = 1 }
                        } label: {
                            Text("已归档 (\(doneTickets.count))")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .foregroundStyle(workspaceFilter == 1 ? .white : .secondary)
                                .background(workspaceFilter == 1 ? brandBlue : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(4)
                    .background(Color.white, in: Capsule())
                    .shadow(color: .black.opacity(0.04), radius: 4, y: 1)
                    .padding(.horizontal, 16)

                    if workspaceFilter == 0 {
                        // 待处理工单
                        VStack(alignment: .leading, spacing: 10) {
                            Text("待人工确认工单")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 16)

                            if pendingTickets.isEmpty {
                                HStack(spacing: 10) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.title2)
                                        .foregroundStyle(.green)
                                    Text("暂无待处理工单，已处理的均已归档入库")
                                        .font(.system(size: 14))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(16)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .padding(.horizontal, 16)
                            } else {
                                ForEach(pendingTickets) { t in
                                    let isMedical = t.ticket_type == "high_risk_medical"
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack {
                                            Label(isMedical ? "医疗红线" : "生活便签", systemImage: isMedical ? "exclamationmark.triangle.fill" : "note.text")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundStyle(isMedical ? .red : brandBlue)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .background((isMedical ? Color.red : brandBlue).opacity(0.1), in: Capsule())
                                            Spacer()
                                            Text(String(t.created_at.suffix(8).prefix(5)))
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }

                                        Text(t.summary)
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(.primary)

                                        Text("原话：「\(t.original_quote)」")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.secondary)
                                            .padding(10)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(bgSurface, in: RoundedRectangle(cornerRadius: 10))

                                        Button {
                                            Task {
                                                try? await APIClient.shared.confirmTicket(ticketId: t.id)
                                                await refreshAll()
                                            }
                                        } label: {
                                            Label("标记已协助处理（归档）", systemImage: "checkmark.circle.fill")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 10)
                                                .background(isMedical ? Color.red : brandBlue, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(16)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .stroke(isMedical ? Color.red.opacity(0.25) : Color.black.opacity(0.05), lineWidth: 1)
                                    )
                                    .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
                                    .padding(.horizontal, 16)
                                }
                            }
                        }

                        // 进行中日程与提醒
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("进行中日程与提醒")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    showAddReminder = true
                                } label: {
                                    Label("新增提醒", systemImage: "plus.circle.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(brandBlue)
                                }
                            }
                            .padding(.horizontal, 16)

                            ForEach(activeRems) { r in
                                HStack(spacing: 12) {
                                    Text(r.time_str)
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundStyle(brandBlue)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .background(brandBlue.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(r.title)
                                            .font(.system(size: 15, weight: .semibold))
                                        Text("来源：\(r.created_by == "caregiver" ? "护理员" : "老人")")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("归档") {
                                        Task {
                                            try? await APIClient.shared.completeReminder(id: r.id)
                                            await refreshAll()
                                        }
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(brandBlue)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(brandBlue.opacity(0.1), in: Capsule())
                                }
                                .padding(14)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .shadow(color: .black.opacity(0.03), radius: 5, y: 2)
                                .padding(.horizontal, 16)
                            }
                        }
                    } else {
                        // 已归档视图
                        VStack(alignment: .leading, spacing: 10) {
                            Text("已核实归档工单")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 16)

                            ForEach(doneTickets) { t in
                                HStack(spacing: 12) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                        .font(.title3)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(t.summary).font(.system(size: 14, weight: .medium))
                                        Text("核实人：\(t.confirmed_by ?? "小李护理员")")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.green)
                                    }
                                    Spacer()
                                }
                                .padding(14)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .padding(.horizontal, 16)
                            }

                            Text("已完成归档提醒")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 16)
                                .padding(.top, 6)

                            ForEach((elderState?.reminders ?? []).filter { $0.status == "completed" }) { r in
                                HStack {
                                    Image(systemName: "checkmark.square.fill").foregroundStyle(.secondary)
                                    Text("\(r.time_str) · \(r.title)")
                                        .font(.system(size: 14))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(14)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .background(bgSurface)
            .navigationTitle("护工工作台")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAddReminder = true } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(brandBlue)
                    }
                }
            }
            .sheet(isPresented: $showAddReminder) {
                NavigationStack {
                    Form {
                        TextField("提醒内容", text: $newRemTitle)
                        TextField("时间（如 15:30）", text: $newRemTime)
                    }
                    .navigationTitle("新增提醒")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                Task {
                                    try? await APIClient.shared.addReminder(elderId: selectedElderId, title: newRemTitle, timeStr: newRemTime)
                                    newRemTitle = ""
                                    showAddReminder = false
                                    await refreshAll()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: 老人管理（高颜值网格卡片 -> 体征仪表盘详情页）
    private var elderManagementTab: some View {
        NavigationStack {
            Group {
                if selectedDetailElderId == nil {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(overview?.residents ?? []) { item in
                                Button {
                                    selectedElderId = item.elder.id
                                    selectedDetailElderId = item.elder.id
                                    vitalAnalysis = nil
                                    Task { await refreshAll() }
                                } label: {
                                    ResidentGridCard(item: item, bgSurface: bgSurface, brandBlue: brandBlue)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }
                    .background(bgSurface)
                    .navigationTitle("老人管理")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { showAddElder = true } label: {
                                Image(systemName: "person.badge.plus")
                                    .foregroundStyle(brandBlue)
                            }
                        }
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            // 老人名片 + 一键通话卡
                            VStack(spacing: 14) {
                                HStack(spacing: 14) {
                                    if let eImg = cgPortraitImage(for: elderState?.elder.id ?? selectedElderId) {
                                        Image(uiImage: eImg)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 60, height: 60)
                                            .clipShape(Circle())
                                    } else {
                                        Text(elderState?.elder.avatar_text ?? "张")
                                            .font(.system(size: 26, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 60, height: 60)
                                            .background(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                                    }

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(elderState?.elder.name ?? "张阿姨") · \(elderState?.elder.age ?? 78)岁")
                                            .font(.system(size: 19, weight: .bold))
                                        Text(elderState?.elder.room ?? "")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.secondary)
                                        Label(elderState?.live_state.location ?? "定位获取中…", systemImage: "location.fill")
                                            .font(.system(size: 12))
                                            .foregroundStyle(brandBlue)
                                    }
                                    Spacer()
                                }

                                Button {
                                    Task {
                                        try? await APIClient.shared.callElder(elderId: selectedElderId)
                                        await refreshAll()
                                    }
                                } label: {
                                    Label("直接音视频呼叫 \(elderState?.elder.name ?? "")", systemImage: "video.fill")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(LinearGradient(colors: [.green, Color(red: 0.1, green: 0.72, blue: 0.45)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(16)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)

                            // 2x2 实时体征仪表盘
                            VStack(alignment: .leading, spacing: 12) {
                                Text("实时体征采集（穿戴设备模拟）")
                                    .font(.system(size: 15, weight: .bold))

                                if let v = elderState?.latest_vital {
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                        VitalMetricTile(title: "空腹血糖", value: String(format: "%.1f", v.blood_sugar), unit: "mmol/L", icon: "drop.fill", tint: .orange)
                                        VitalMetricTile(title: "总胆固醇血脂", value: String(format: "%.1f", v.blood_lipid), unit: "mmol/L", icon: "waveform.path.ecg", tint: .purple)
                                        VitalMetricTile(title: "收缩/舒张压", value: "\(v.systolic_bp)/\(v.diastolic_bp)", unit: "mmHg", icon: "heart.text.square.fill", tint: .red)
                                        VitalMetricTile(title: "实时心率", value: "\(v.heart_rate)", unit: "bpm", icon: "heart.fill", tint: .pink)
                                    }
                                }

                                HStack(spacing: 10) {
                                    Button {
                                        Task {
                                            _ = try? await APIClient.shared.simulateVitals(elderId: selectedElderId)
                                            vitalAnalysis = nil
                                            await refreshAll()
                                        }
                                    } label: {
                                        Label("采集最新数据", systemImage: "arrow.triangle.2.circlepath")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(brandBlue)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .background(brandBlue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        Task {
                                            isAnalyzingVital = true
                                            vitalAnalysis = try? await APIClient.shared.analyzeVitals(elderId: selectedElderId)
                                            isAnalyzingVital = false
                                        }
                                    } label: {
                                        Label(isAnalyzingVital ? "AI 解析中…" : "AI 一键解析", systemImage: "sparkles")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .background(LinearGradient(colors: [brandBlue, brandCyan], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isAnalyzingVital)
                                }

                                if let va = vitalAnalysis {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(va.summary)
                                            .font(.system(size: 14, weight: .bold))
                                        ForEach(va.precautions, id: \.self) { p in
                                            Text("• \(p)")
                                                .font(.system(size: 13))
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(va.disclaimer)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.red)
                                    }
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(bgSurface, in: RoundedRectangle(cornerRadius: 14))
                                }
                            }
                            .padding(16)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
                            .padding(.horizontal, 16)

                            // 生效记忆库
                            VStack(alignment: .leading, spacing: 10) {
                                Text("当前生效记忆库")
                                    .font(.system(size: 15, weight: .bold))
                                ForEach((elderState?.memories ?? []).filter { $0.status == "active" }) { m in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(m.category)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(brandBlue)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(brandBlue.opacity(0.1), in: Capsule())
                                        Text(m.value)
                                            .font(.system(size: 13))
                                        Spacer()
                                    }
                                    .padding(.vertical, 3)
                                }
                            }
                            .padding(16)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 24)
                        }
                    }
                    .background(bgSurface)
                    .navigationTitle(elderState?.elder.name ?? "老人详情")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                selectedDetailElderId = nil
                            } label: {
                                Label("返回", systemImage: "chevron.left")
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showAddElder) {
                NavigationStack {
                    Form {
                        TextField("老人称呼（脱敏）", text: $newElderName)
                        TextField("年龄", text: $newElderAge).keyboardType(.numberPad)
                        TextField("房间床位", text: $newElderRoom)
                    }
                    .navigationTitle("新增入住老人")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                Task {
                                    _ = try? await APIClient.shared.createElder(
                                        name: newElderName,
                                        age: Int(newElderAge) ?? 78,
                                        room: newElderRoom,
                                        persona: "性格温和，喜欢日常陪伴聊天"
                                    )
                                    newElderName = ""
                                    showAddElder = false
                                    await refreshAll()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 4: 个人中心（值班卡片化）
    private var profileTab: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 角色身份名片（支持护工端 / 家人端实时切换）
                    HStack(spacing: 14) {
                        if let pImg = cgPortraitImage(for: roleMode == "family" ? "family" : "caregiver") {
                            Image(uiImage: pImg)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 64)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(roleMode == "family" ? "外孙小宇（家人端）" : "小李护理员（护工端）")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(.white)
                            Text(roleMode == "family" ? "绑定亲属 · 随时关爱家中长辈" : "A区资深照护师 · 在岗值班中")
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        Spacer()
                    }
                    .padding(20)
                    .background(
                        LinearGradient(
                            colors: roleMode == "family" ? [.orange, .pink] : [brandBlue, brandCyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                    .shadow(color: (roleMode == "family" ? Color.orange : brandBlue).opacity(0.25), radius: 10, y: 4)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    // 身份模式切换卡片（护工端 <-> 家人端）
                    VStack(alignment: .leading, spacing: 10) {
                        Text("切换使用身份")
                            .font(.system(size: 14, weight: .bold))
                        Picker("身份", selection: $roleMode) {
                            Text("护工端").tag("caregiver")
                            Text("家人端").tag("family")
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: roleMode) { _ in
                            selectedTab = 0
                            Task {
                                familyReport = try? await APIClient.shared.fetchFamilyReport(elderId: selectedElderId)
                            }
                        }
                        Text("单台手机可随时在护工协同与家人亲情两个端之间切换")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
                    .padding(.horizontal, 16)

                    // 班次统计
                    HStack(spacing: 10) {
                        WorkspaceStatPill(title: "在住老人数", value: "\(overview?.residents.count ?? 0)", color: brandBlue)
                        WorkspaceStatPill(title: "待处理工单", value: "\(globalPendingCount)", color: globalPendingCount > 0 ? .red : .green)
                    }
                    .padding(.horizontal, 16)

                    // 后端地址配置
                    VStack(alignment: .leading, spacing: 12) {
                        Text("后端服务地址")
                            .font(.system(size: 14, weight: .bold))
                        TextField("https://xiaoban.qianqiu.dev", text: $serverURL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .padding(12)
                            .background(bgSurface, in: RoundedRectangle(cornerRadius: 12))
                        Button {
                            APIClient.shared.baseURL = serverURL
                            Task { await refreshAll() }
                        } label: {
                            Text("保存地址并刷新")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(brandBlue, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
                    .padding(.horizontal, 16)
                }
            }
            .background(bgSurface)
            .navigationTitle(roleMode == "family" ? "个人设置" : "个人中心")
        }
    }

    // MARK: - 家人端 Tab 1: 亲情关怀主页（温暖高颜值重构）
    private var familyBg: Color { Color(red: 0.99, green: 0.97, blue: 0.945) }

    private var familyHomeTab: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 1. 温暖亲情 Hero 卡片（老人真人头像 + 实时体征速览 + 视频/语音双呼叫）
                    VStack(spacing: 14) {
                        HStack(spacing: 14) {
                            ZStack(alignment: .bottomTrailing) {
                                if let eImg = cgPortraitImage(for: elderState?.elder.id ?? selectedElderId) {
                                    Image(uiImage: eImg)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 70, height: 70)
                                        .clipShape(Circle())
                                        .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
                                        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                                }
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 14, height: 14)
                                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(elderState?.elder.name ?? "张阿姨")
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text("\(elderState?.elder.age ?? 78)岁")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.9))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(Color.white.opacity(0.22), in: Capsule())
                                }
                                Text(elderState?.elder.room ?? "A区 203室")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.9))
                                Label(elderState?.live_state.location ?? "定位更新中", systemImage: "location.fill")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.95))
                            }

                            Spacer()

                            Menu {
                                ForEach(overview?.residents ?? []) { r in
                                    Button {
                                        selectedElderId = r.elder.id
                                        Task {
                                            await refreshAll()
                                            familyReport = try? await APIClient.shared.fetchFamilyReport(elderId: selectedElderId)
                                        }
                                    } label: {
                                        Text("\(r.elder.name)（\(r.elder.room)）")
                                    }
                                }
                            } label: {
                                Image(systemName: "arrow.left.arrow.right.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }

                        if let v = elderState?.latest_vital {
                            HStack(spacing: 8) {
                                FamilyMiniStat(label: "血压", value: "\(v.systolic_bp)/\(v.diastolic_bp)")
                                FamilyMiniStat(label: "心率", value: "\(v.heart_rate) bpm")
                                FamilyMiniStat(label: "血糖", value: String(format: "%.1f", v.blood_sugar))
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                Task {
                                    try? await APIClient.shared.callElder(elderId: selectedElderId, caller: "外孙小宇（家人）")
                                    await refreshAll()
                                }
                            } label: {
                                Label("视频看望", systemImage: "video.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Color(red: 0.92, green: 0.35, blue: 0.22))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button {
                                Task {
                                    try? await APIClient.shared.callElder(elderId: selectedElderId, caller: "外孙小宇（家人）")
                                    await refreshAll()
                                }
                            } label: {
                                Label("语音通话", systemImage: "phone.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.35), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.98, green: 0.48, blue: 0.26), Color(red: 0.94, green: 0.31, blue: 0.45)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                    )
                    .shadow(color: Color.orange.opacity(0.28), radius: 14, y: 6)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    // 2. 亲情语音留言卡片（含快捷暖心语）
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("传话给\(elderState?.elder.name ?? "长辈")", systemImage: "heart.text.square.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("自动语音播报")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange.opacity(0.12), in: Capsule())
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(["明天下午来看您", "今天记得按时喝水", "降温了注意添衣"], id: \.self) { quick in
                                    Button {
                                        familyMsgText = quick
                                    } label: {
                                        Text(quick)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(.orange)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(Color.orange.opacity(0.1), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            TextField("写一句关心的话…", text: $familyMsgText)
                                .font(.system(size: 14))
                                .padding(11)
                                .background(familyBg, in: RoundedRectangle(cornerRadius: 12))

                            Button {
                                let msg = familyMsgText.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !msg.isEmpty else { return }
                                familyMsgText = ""
                                Task {
                                    try? await APIClient.shared.sendFamilyMessage(elderId: selectedElderId, senderName: "外孙小宇", message: msg)
                                    familySentTip = "✓ 已发送，小伴正在为您播报给\(elderState?.elder.name ?? "老人")"
                                    await refreshAll()
                                }
                            } label: {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 42, height: 42)
                                    .background(Color.orange, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }

                        if let tip = familySentTip {
                            Text(tip)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.green)
                        }
                    }
                    .padding(16)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
                    .padding(.horizontal, 16)

                    // 3. 远程生活提醒与日程清单
                    VStack(alignment: .leading, spacing: 12) {
                        Label("远程设置生活提醒", systemImage: "bell.badge.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.primary)

                        HStack(spacing: 8) {
                            TextField("事项（如：晚饭后散步）", text: $familyRemTitle)
                                .font(.system(size: 14))
                                .padding(11)
                                .background(familyBg, in: RoundedRectangle(cornerRadius: 12))
                            TextField("20:00", text: $familyRemTime)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .frame(width: 72)
                                .multilineTextAlignment(.center)
                                .padding(11)
                                .background(familyBg, in: RoundedRectangle(cornerRadius: 12))
                        }

                        Button {
                            let t = familyRemTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !t.isEmpty else { return }
                            familyRemTitle = ""
                            Task {
                                try? await APIClient.shared.addReminder(elderId: selectedElderId, title: t, timeStr: familyRemTime)
                                familySentTip = "✓ 已添加 \(familyRemTime) 生活提醒"
                                await refreshAll()
                            }
                        } label: {
                            Label("添加到长辈今日提醒", systemImage: "plus.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(LinearGradient(colors: [.orange, Color(red: 0.95, green: 0.58, blue: 0.2)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)

                        let activeRems = (elderState?.reminders ?? []).filter { $0.status != "completed" }
                        if !activeRems.isEmpty {
                            Divider().padding(.vertical, 2)
                            ForEach(activeRems) { r in
                                HStack(spacing: 10) {
                                    Text(r.time_str)
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(.orange)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                    Text(r.title)
                                        .font(.system(size: 14))
                                    Spacer()
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(familyBg)
            .navigationTitle("亲情关怀")
        }
    }

    // MARK: - 家人端 Tab 2: 今日关怀日报（卡片化美化）
    private var familyReportTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let rep = familyReport {
                        // 1. 顶部暖心英雄卡片（老人状态 + 定位 + 互动次数 + 服药状态）
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 12) {
                                ZStack(alignment: .bottomTrailing) {
                                    if let eImg = cgPortraitImage(for: elderState?.elder.id ?? selectedElderId) {
                                        Image(uiImage: eImg)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 56, height: 56)
                                            .clipShape(Circle())
                                            .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 2))
                                    }
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 14, height: 14)
                                        .overlay(Circle().stroke(.white, lineWidth: 2))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(rep.elder_name) · 今日关怀日报")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.white)
                                    Label(rep.location ?? rep.room ?? elderState?.live_state.location ?? "房间内", systemImage: "location.fill")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.9))
                                }
                                Spacer()
                            }

                            HStack(spacing: 8) {
                                Label("互动 \(rep.interaction_count ?? 0) 次", systemImage: "bubble.left.and.bubble.right.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.white.opacity(0.2))
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())

                                Label(rep.med_status ?? "按计划照护中", systemImage: "pills.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(.white.opacity(0.2))
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(18)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.96, green: 0.45, blue: 0.34), Color(red: 0.92, green: 0.32, blue: 0.44)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                        )
                        .shadow(color: Color.orange.opacity(0.22), radius: 12, y: 6)

                        // 2. 实时体征状态 2x2 卡片
                        if let v = rep.vital ?? elderState?.latest_vital {
                            VStack(alignment: .leading, spacing: 10) {
                                Label("长辈实时健康体征", systemImage: "heart.text.square.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.primary)

                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                    familyVitalTile(title: "血压", value: "\(v.systolic_bp)/\(v.diastolic_bp)", unit: "mmHg", color: .red)
                                    familyVitalTile(title: "心率", value: "\(v.heart_rate)", unit: "bpm", color: .pink)
                                    familyVitalTile(title: "血糖", value: String(format: "%.1f", v.blood_sugar), unit: "mmol/L", color: .orange)
                                    familyVitalTile(title: "血脂", value: String(format: "%.1f", v.blood_lipid), unit: "mmol/L", color: .blue)
                                }
                            }
                            .padding(16)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
                        }

                        // 3. AI 每日总结卡片
                        VStack(alignment: .leading, spacing: 10) {
                            Label("AI 今日照护总结", systemImage: "sparkles")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.orange)

                            Text(rep.summary ?? rep.mood_summary ?? "今日长辈状态平稳，各项生活照护正常。")
                                .font(.system(size: 15))
                                .lineSpacing(5)
                                .foregroundStyle(.primary)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(familyBg, in: RoundedRectangle(cornerRadius: 14))

                            if let notice = rep.pending_notice, !notice.isEmpty {
                                Label(notice, systemImage: "checkmark.shield.fill")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.green)
                            }
                        }
                        .padding(16)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.04), radius: 8, y: 2)

                        // 4. 护理员已协助处理事项
                        if let confirmed = rep.care_confirmed, !confirmed.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Label("护工今日已确认照护", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.green)

                                ForEach(confirmed, id: \.self) { item in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "checkmark.circle")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.green)
                                            .padding(.top, 2)
                                        Text(item)
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                    }
                                    .padding(10)
                                    .background(Color.green.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                                }
                            }
                            .padding(16)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
                        }

                        // 5. 长辈今日原话摘录
                        if let quotes = rep.elder_quotes, !quotes.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Label("长辈今日原话摘录", systemImage: "quote.opening")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.primary)

                                ForEach(quotes, id: \.self) { q in
                                    HStack(spacing: 10) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.orange)
                                            .frame(width: 4)
                                        Text("「\(q)」")
                                            .font(.system(size: 14))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                    }
                                    .padding(12)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .shadow(color: .black.opacity(0.03), radius: 4, y: 1)
                                }
                            }
                        }
                    } else {
                        VStack(spacing: 12) {
                            ProgressView("正在生成今日关怀日报…")
                            Button("点击重新加载") {
                                Task { familyReport = try? await APIClient.shared.fetchFamilyReport(elderId: selectedElderId) }
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.orange)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                    }
                }
                .padding(16)
            }
            .background(familyBg)
            .navigationTitle("今日关怀日报")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { familyReport = try? await APIClient.shared.fetchFamilyReport(elderId: selectedElderId) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .task {
                familyReport = try? await APIClient.shared.fetchFamilyReport(elderId: selectedElderId)
            }
        }
    }

    private func familyVitalTile(title: String, value: String, unit: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                Text(unit)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func toggleVoiceInput() {
        if voiceRecorder.isRecording {
            guard let wavData = voiceRecorder.stopAndReadData() else { return }
            isTranscribing = true
            Task {
                let recognized = (try? await APIClient.shared.speechToText(audioData: wavData)) ?? ""
                isTranscribing = false
                let clean = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    commandText = (commandText.isEmpty ? "" : commandText + " ") + clean
                    sendAssistantCommand()
                }
            }
        } else {
            voiceRecorder.start()
        }
    }

    private func sendAssistantCommand() {
        let cmd = commandText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty, !isExecuting else { return }
        commandText = ""
        isExecuting = true
        chatHistory.append(CaregiverChatItem(id: UUID().uuidString, isCaregiver: true, content: cmd, actions: [], ticketId: nil, isRisk: false))

        Task {
            do {
                let res = try await APIClient.shared.sendCommand(elderId: selectedElderId, command: cmd)
                chatHistory.append(CaregiverChatItem(
                    id: UUID().uuidString,
                    isCaregiver: false,
                    content: res.ack,
                    actions: res.actions_taken ?? [],
                    ticketId: nil,
                    isRisk: res.ok == false
                ))
                await refreshAll()
            } catch {
                chatHistory.append(CaregiverChatItem(id: UUID().uuidString, isCaregiver: false, content: "执行失败，请检查内网连接", actions: [], ticketId: nil, isRisk: true))
            }
            isExecuting = false
        }
    }

    private func showTopAlert(_ text: String) {
        withAnimation(.spring(duration: 0.3)) {
            topAlertBanner = text
        }
        Task {
            try? await Task.sleep(for: .seconds(4.5))
            await MainActor.run {
                if topAlertBanner == text {
                    withAnimation(.easeOut) { topAlertBanner = nil }
                }
            }
        }
    }

    private func restoreCached() {
        if let ovData = UserDefaults.standard.data(forKey: "cached_cg_overview"),
           let ov = try? JSONDecoder().decode(OverviewResponse.self, from: ovData) {
            overview = ov
        }
        if let stData = UserDefaults.standard.data(forKey: "cached_cg_state_\(selectedElderId)"),
           let st = try? JSONDecoder().decode(ElderStateResponse.self, from: stData) {
            elderState = st
        }
    }

    private func refreshAll() async {
        if overview == nil {
            restoreCached()
        }
        do {
            let ov = try await APIClient.shared.fetchOverview()
            overview = ov
            if let d = try? JSONEncoder().encode(ov) {
                UserDefaults.standard.set(d, forKey: "cached_cg_overview")
            }
            let state = try await APIClient.shared.fetchElderState(elderId: selectedElderId)
            elderState = state
            if let d = try? JSONEncoder().encode(state) {
                UserDefaults.standard.set(d, forKey: "cached_cg_state_\(selectedElderId)")
            }

            if !initialized {
                initialized = true
                ov.global_pending_tickets.forEach { seenTicketIds.insert($0.id) }
                ov.answered_inquiries?.forEach { seenInquiryIds.insert($0.id) }
            } else {
                for t in ov.global_pending_tickets where !seenTicketIds.contains(t.id) {
                    seenTicketIds.insert(t.id)
                    let isRisk = t.ticket_type == "high_risk_medical"
                    let title = "\(isRisk ? "🚨 紧急医疗/跌倒提醒" : "🔔 老人新需求")（\(t.elder_name)）"
                    RingtonePlayer.shared.playMessageChime()
                    RingtonePlayer.shared.postLocalNotification(title: title, body: t.summary)
                    showTopAlert("\(title)：\(t.summary)")
                    chatHistory.append(CaregiverChatItem(
                        id: "push_\(t.id)",
                        isCaregiver: false,
                        content: "\(title)：\n\(t.summary)",
                        actions: [],
                        ticketId: t.id,
                        isRisk: isRisk
                    ))
                }
                for iq in ov.answered_inquiries ?? [] where !seenInquiryIds.contains(iq.id) {
                    seenInquiryIds.insert(iq.id)
                    let body = "\(iq.elder_name)回复：\(iq.answer ?? "")"
                    RingtonePlayer.shared.playMessageChime()
                    RingtonePlayer.shared.postLocalNotification(title: "📩 确认结果反馈", body: body)
                    showTopAlert("📩 \(body)")
                    chatHistory.append(CaregiverChatItem(
                        id: "inq_\(iq.id)",
                        isCaregiver: false,
                        content: "📩 【确认结果反馈 · \(iq.elder_name)】\n问题：「\(iq.question)」\n回复：「\(iq.answer ?? "")」",
                        actions: [],
                        ticketId: nil,
                        isRisk: false
                    ))
                }
            }

            let cs = state.live_state.call_status
            let shouldConnect = (roleMode == "caregiver" && cs == "in_call") || (roleMode == "family" && cs == "in_call_family")
            if shouldConnect && !liveCall.isConnected {
                RingtonePlayer.shared.stopRinging()
                liveCall.start(baseURL: APIClient.shared.baseURL, elderId: selectedElderId) {
                    Task { await refreshAll() }
                }
            } else if cs == "idle" && liveCall.isConnected {
                liveCall.stop()
            }
        } catch {
            // ignore
        }
    }
}

struct CaregiverCallOverlay: View {
    let elderId: String
    let elderName: String
    let elderRoom: String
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
            RadialGradient(
                colors: [Color(red: 0.12, green: 0.24, blue: 0.52), Color(red: 0.06, green: 0.09, blue: 0.16), .black],
                center: .top,
                startRadius: 20,
                endRadius: 680
            )
            .ignoresSafeArea()

            if let remoteImg = remoteVideoImage {
                Image(uiImage: remoteImg)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                LinearGradient(
                    colors: [Color.black.opacity(0.45), .clear, .clear, Color.black.opacity(0.65)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }

            if isVideoEnabled, let session = localCaptureSession {
                VStack {
                    HStack {
                        Spacer()
                        LocalCameraPreview(session: session)
                            .frame(width: 104, height: 144)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.white.opacity(0.45), lineWidth: 1.5)
                            )
                            .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
                            .padding(.top, 96)
                            .padding(.trailing, 16)
                    }
                    Spacer()
                }
            }

            VStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isIncoming || isRingingOut ? Color.orange : Color.green)
                        .frame(width: 8, height: 8)
                    Text(isIncoming ? "老人主动来电" : (isRingingOut ? "正在呼叫老人…" : String(format: "实时通话 %02d:%02d", callSeconds / 60, callSeconds % 60)))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                .padding(.top, 54)

                Spacer()

                if remoteVideoImage == nil {
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.1))
                                .frame(width: 128, height: 128)
                                .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
                            if let eImg = cgPortraitImage(for: elderId) {
                                Image(uiImage: eImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 106, height: 106)
                                    .clipShape(Circle())
                                    .shadow(color: .orange.opacity(0.4), radius: 16, y: 6)
                            } else {
                                Circle()
                                    .fill(LinearGradient(colors: [.orange, Color(red: 1, green: 0.37, blue: 0.23)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 102, height: 102)
                                    .overlay {
                                        Text(String(elderName.prefix(1)))
                                            .font(.system(size: 40, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                    .shadow(color: .orange.opacity(0.4), radius: 16, y: 6)
                            }
                        }
                        Text(elderName)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                        Text("\(elderRoom) · \(isIncoming ? "等待您接听…" : (isRingingOut ? "响铃中…" : "音视频已连接"))")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }

                Spacer()

                HStack(spacing: 28) {
                    if !isIncoming {
                        Button(action: onToggleMute) {
                            VStack(spacing: 6) {
                                Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                                    .font(.system(size: 22))
                                    .foregroundStyle(isMuted ? .black : .white)
                                    .frame(width: 58, height: 58)
                                    .background(isMuted ? Color.white : Color.white.opacity(0.18), in: Circle())
                                Text(isMuted ? "已静音" : "静音")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                        }
                    }

                    Button(action: onHangup) {
                        VStack(spacing: 6) {
                            Image(systemName: "phone.down.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(.white)
                                .frame(width: 66, height: 66)
                                .background(Color.red, in: Circle())
                                .shadow(color: .red.opacity(0.45), radius: 12, y: 4)
                            Text(isIncoming ? "拒绝" : "挂断")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }

                    if isIncoming {
                        Button(action: onAnswer) {
                            VStack(spacing: 6) {
                                Image(systemName: "phone.fill")
                                    .font(.system(size: 24))
                                    .foregroundStyle(.white)
                                    .frame(width: 66, height: 66)
                                    .background(Color.green, in: Circle())
                                    .shadow(color: .green.opacity(0.45), radius: 12, y: 4)
                                Text("接听")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                        }
                    } else {
                        Button(action: onToggleVideo) {
                            VStack(spacing: 6) {
                                Image(systemName: isVideoEnabled ? "video.fill" : "video.slash.fill")
                                    .font(.system(size: 22))
                                    .foregroundStyle(isVideoEnabled ? .black : .white)
                                    .frame(width: 58, height: 58)
                                    .background(isVideoEnabled ? Color.white : Color.white.opacity(0.18), in: Circle())
                                Text(isVideoEnabled ? "关画面" : "开视频")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                        }
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 1))
                .padding(.bottom, 36)
            }
        }
        .onDisappear {
            RingtonePlayer.shared.stopRinging()
        }
        .task(id: "\(isIncoming)-\(isRingingOut)") {
            if isIncoming {
                RingtonePlayer.shared.startRinging()
                while !Task.isCancelled {
                    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
                    try? await Task.sleep(for: .seconds(2.0))
                }
                RingtonePlayer.shared.stopRinging()
            } else if isRingingOut {
                RingtonePlayer.shared.startRinging()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.2))
                }
                RingtonePlayer.shared.stopRinging()
            } else {
                RingtonePlayer.shared.stopRinging()
                callSeconds = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.0))
                    callSeconds += 1
                }
            }
        }
    }
}

struct WorkspaceStatPill: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 5, y: 2)
    }
}

struct VitalMetricTile: View {
    let title: String
    let value: String
    let unit: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text(unit)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ResidentGridCard: View {
    let item: ResidentOverviewItem
    let bgSurface: Color
    let brandBlue: Color

    private var statusText: String {
        if item.high_risk_count > 0 { return "有高风险工单" }
        if item.pending_tickets > 0 { return "待办 \(item.pending_tickets) 项" }
        return "状态平稳"
    }

    private var statusColor: Color {
        if item.high_risk_count > 0 { return .red }
        if item.pending_tickets > 0 { return brandBlue }
        return .green
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("\(item.elder.age)岁")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(bgSurface, in: Capsule())
                Spacer()
                Circle()
                    .fill(item.high_risk_count > 0 ? Color.red : Color.green)
                    .frame(width: 9, height: 9)
            }

            if let pImg = cgPortraitImage(for: item.elder.id) {
                Image(uiImage: pImg)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 60, height: 60)
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
            } else {
                Text(item.elder.avatar_text)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(
                        LinearGradient(
                            colors: item.high_risk_count > 0
                                ? [Color.red, Color.orange]
                                : [Color(red: 0.96, green: 0.52, blue: 0.25), Color(red: 0.98, green: 0.7, blue: 0.35)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
                    .shadow(color: .orange.opacity(0.25), radius: 6, y: 3)
            }

            VStack(spacing: 3) {
                Text(item.elder.name)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.primary)
                Text(item.elder.room)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Text(statusText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(statusColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(statusColor.opacity(0.1), in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(item.high_risk_count > 0 ? Color.red.opacity(0.3) : Color.black.opacity(0.05), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
    }
}

struct FamilyMiniStat: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
    }
}
