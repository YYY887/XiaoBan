<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { MessagePlugin } from 'tdesign-vue-next'
import {
  CheckCircleIcon,
  ErrorCircleIcon,
  AddIcon,
  DeleteIcon,
  ArrowUpIcon,
  HistoryIcon,
  ChatIcon,
  TaskIcon,
  UserIcon,
  CallIcon,
  LocationIcon,
  CloseIcon,
  SettingIcon,
  FilePasteIcon,
  RefreshIcon,
  ChevronRightIcon,
  ShieldErrorIcon,
  MicrophoneIcon,
  VideoIcon,
  ChevronLeftIcon,
} from 'tdesign-icons-vue-next'
import { companionApi, type ElderState } from '../api/client'
import { WebRTCAudioCall } from '../utils/rtcCall'
import { WavVadRecorder } from '../utils/wavRecorder'
import { getPortraitUrl, startCustomRingtone, stopCustomRingtone } from '../utils/portraits'

const props = defineProps<{
  state: ElderState
}>()

const emit = defineEmits<{
  (e: 'refresh'): void
  (e: 'select-elder', id: string): void
  (e: 'open-report'): void
  (e: 'open-config'): void
  (e: 'reset-demo'): void
}>()

const activeNav = ref<'assistant' | 'workspace' | 'elder_mgmt' | 'profile'>('assistant')
const workspaceFilter = ref<'pending' | 'archived'>('pending')
const showElderDetail = ref(false)
const showMentionPicker = ref(false)
const commandText = ref('')
const executing = ref(false)
const chatListRef = ref<HTMLElement | null>(null)

interface CaregiverChatItem {
  id: string
  role: 'caregiver' | 'agent'
  content: string
  actions?: string[]
  ticketId?: string
  isRisk?: boolean
  time: string
}

const seenTicketIds = new Set<string>()
const seenInquiryIds = new Set<string>()
let ticketsInitialized = false

const assistantHistory = ref<CaregiverChatItem[]>([
  {
    id: 'cg_init',
    role: 'agent',
    content:
      '小李护理员您好！我是您的协同小助手。您可以直接像用豆包一样跟我发消息：询问老人今天干啥了、转告亲友探望、设置喝水吃药提醒、或修改老人记忆与忌口。',
    time: '刚刚',
  },
])

const showAddReminder = ref(false)
const newRem = ref({
  title: '',
  time_str: '15:30',
  category: 'life',
  requires_human_confirm: false,
})

const showAddMemory = ref(false)
const newMem = ref({
  category: 'diet',
  key: 'diet_restriction',
  value: '',
})

const overviewList = ref<any[]>([])
const globalPendingTickets = ref<any[]>([])
const showAddElder = ref(false)
const newElder = ref({
  name: '',
  age: 78,
  room: 'C区 302室',
  persona: '',
  medical_notes: '',
})

const quickCommands = [
  '全部老人情况怎么样？',
  '谁还没吃药？',
  '告诉王奶奶今天下午家人来看她',
  '帮张阿姨设置下午3点提醒喝温水',
]

async function loadOverview() {
  try {
    const res = await companionApi.getEldersOverview()
    overviewList.value = res.residents || []
    const tickets = res.global_pending_tickets || []
    const answeredInquiries = res.answered_inquiries || []
    globalPendingTickets.value = tickets

    if (!ticketsInitialized) {
      ticketsInitialized = true
      tickets.forEach((t: any) => seenTicketIds.add(t.id))
      answeredInquiries.forEach((iq: any) => seenInquiryIds.add(iq.id))
    } else {
      // 有新的老人异常或生活便签时，小助手直接主动推送到护工聊天界面
      for (const t of tickets) {
        if (!seenTicketIds.has(t.id)) {
          seenTicketIds.add(t.id)
          const isRisk = t.ticket_type === 'high_risk_medical'
          assistantHistory.value.push({
            id: `push_${t.id}`,
            role: 'agent',
            content: `${isRisk ? '🚨 紧急医疗/用药提醒' : '🔔 老人新需求'}（${t.elder_name}）：\n${t.summary}\n原话：「${t.original_quote}」`,
            ticketId: t.id,
            isRisk,
            time: nowTime(),
          })
          scrollChat()
        }
      }

      // 老人回答了护工托小伴代问的确认事项，自动反馈到护工聊天界面
      for (const iq of answeredInquiries) {
        if (!seenInquiryIds.has(iq.id)) {
          seenInquiryIds.add(iq.id)
          assistantHistory.value.push({
            id: `inq_${iq.id}`,
            role: 'agent',
            content: `📩 【确认结果反馈 · ${iq.elder_name}】\n之前您让我问：「${iq.question}」\n老人回复：「${iq.answer}」`,
            time: nowTime(),
          })
          scrollChat()
        }
      }
    }
  } catch {
    // ignore
  }
}

async function submitNewElder() {
  if (!newElder.value.name.trim() || !newElder.value.room.trim()) return
  try {
    const created = await companionApi.createElder({
      name: newElder.value.name,
      age: Number(newElder.value.age) || 78,
      room: newElder.value.room,
      persona: newElder.value.persona || undefined,
      medical_notes: newElder.value.medical_notes || undefined,
    })
    showAddElder.value = false
    newElder.value.name = ''
    await loadOverview()
    emit('select-elder', created.id)
    emit('refresh')
    MessagePlugin.success(`已新增入住老人：${created.name}`)
  } catch {
    MessagePlugin.error('新增老人失败')
  }
}

const globalHighRiskTickets = computed(() =>
  globalPendingTickets.value.filter((t) => t.ticket_type === 'high_risk_medical'),
)
const pendingTickets = computed(() => props.state.tickets.filter((t) => t.status === 'pending'))
const confirmedTickets = computed(() => props.state.tickets.filter((t) => t.status === 'confirmed'))
const activeReminders = computed(() => props.state.reminders.filter((r) => r.status !== 'completed'))
const archivedReminders = computed(() => props.state.reminders.filter((r) => r.status === 'completed'))
const archivedTotalCount = computed(() => confirmedTickets.value.length + archivedReminders.value.length)
const activeMemories = computed(() => props.state.memories.filter((m) => m.status === 'active'))
const deprecatedMemories = computed(() => props.state.memories.filter((m) => m.status === 'deprecated'))

const vitalAnalysis = ref<any>(null)
const simulatingVital = ref(false)
const analyzingVital = ref(false)

async function triggerSimulateVital() {
  simulatingVital.value = true
  try {
    await companionApi.simulateVitals(props.state.elder.id)
    vitalAnalysis.value = null
    emit('refresh')
    MessagePlugin.success('已采集老人端最新实时体征数据')
  } catch {
    MessagePlugin.error('采集失败')
  } finally {
    simulatingVital.value = false
  }
}

async function triggerAnalyzeVital() {
  analyzingVital.value = true
  try {
    vitalAnalysis.value = await companionApi.analyzeVitals(props.state.elder.id)
    MessagePlugin.success('AI 健康解析与注意事项已生成')
  } catch {
    MessagePlugin.error('解析失败')
  } finally {
    analyzingVital.value = false
  }
}

function insertMention(target: string) {
  commandText.value = `${target} ${commandText.value}`.trimStart()
  showMentionPicker.value = false
}

function openElderDetail(id: string) {
  emit('select-elder', id)
  showElderDetail.value = true
}

function nowTime() {
  const d = new Date()
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
}

function scrollChat() {
  nextTick(() => {
    if (chatListRef.value) {
      chatListRef.value.scrollTop = chatListRef.value.scrollHeight
    }
  })
}

const voiceRecording = ref(false)
const voiceTranscribing = ref(false)
let cgVoiceRecorder: WavVadRecorder | null = null

async function handleVoiceBlob(wavBlob: Blob | null) {
  if (!wavBlob) return
  try {
    voiceTranscribing.value = true
    const res = await companionApi.voiceAsr(wavBlob)
    const text = (res?.text || '').trim()
    if (text) {
      commandText.value = commandText.value ? `${commandText.value} ${text}` : text
      await runCaregiverCommand()
    } else {
      MessagePlugin.warning('未识别到清晰语音，请重试')
    }
  } catch {
    MessagePlugin.error('语音识别失败，请检查麦克风权限')
  } finally {
    voiceTranscribing.value = false
  }
}

async function toggleCaregiverVoice() {
  if (voiceRecording.value) {
    voiceRecording.value = false
    if (!cgVoiceRecorder) return
    const wavBlob = cgVoiceRecorder.stop(true)
    await handleVoiceBlob(wavBlob)
  } else {
    try {
      cgVoiceRecorder = new WavVadRecorder()
      await cgVoiceRecorder.start(
        1200,
        async (blob) => {
          voiceRecording.value = false
          await handleVoiceBlob(blob)
        },
        (msg) => {
          voiceRecording.value = false
          MessagePlugin.error(msg)
        }
      )
      voiceRecording.value = true
    } catch {
      MessagePlugin.error('无法开启麦克风，请允许网页访问麦克风')
    }
  }
}

async function runCaregiverCommand(cmd?: string) {
  const text = (cmd ?? commandText.value).trim()
  if (!text || executing.value) return
  executing.value = true
  if (!cmd) commandText.value = ''

  assistantHistory.value.push({
    id: `cg_${Date.now()}`,
    role: 'caregiver',
    content: text,
    time: nowTime(),
  })
  scrollChat()

  try {
    const res = await companionApi.caregiverCommand(props.state.elder.id, text)
    if (res.ok === false) {
      assistantHistory.value.push({
        id: `err_${Date.now()}`,
        role: 'agent',
        content: res.ack || '指令执行失败，请检查目标老人或指令内容。',
        isRisk: true,
        time: nowTime(),
      })
    } else {
      assistantHistory.value.push({
        id: `ag_${Date.now()}`,
        role: 'agent',
        content: res.ack || '已执行完成',
        actions: res.actions_taken || [],
        time: nowTime(),
      })
    }
    emit('refresh')
    scrollChat()
  } catch {
    assistantHistory.value.push({
      id: `err_${Date.now()}`,
      role: 'agent',
      content: '执行失败：无法连接后端服务，请检查网络后重试。',
      isRisk: true,
      time: nowTime(),
    })
  } finally {
    executing.value = false
  }
}

async function confirmTicket(id: string) {
  try {
    await companionApi.confirmTicket(id, '小李护理员')
    emit('refresh')
    MessagePlugin.success('已人工核实并关闭工单')
  } catch {
    MessagePlugin.error('确认失败')
  }
}

async function submitReminder() {
  if (!newRem.value.title.trim()) return
  try {
    await companionApi.addReminder({
      elder_id: props.state.elder.id,
      ...newRem.value,
    })
    showAddReminder.value = false
    newRem.value.title = ''
    emit('refresh')
    MessagePlugin.success('已添加提醒并同步到老人端')
  } catch {
    MessagePlugin.error('添加失败')
  }
}

async function completeReminder(id: string) {
  await companionApi.updateReminderStatus(id, 'completed')
  emit('refresh')
}

async function removeReminder(id: string) {
  await companionApi.deleteReminder(id)
  emit('refresh')
}

async function submitMemory() {
  if (!newMem.value.value.trim()) return
  try {
    await companionApi.upsertMemory({
      elder_id: props.state.elder.id,
      ...newMem.value,
      reason: '护工端手动维护',
    })
    showAddMemory.value = false
    newMem.value.value = ''
    emit('refresh')
    MessagePlugin.success('记忆已更新')
  } catch {
    MessagePlugin.error('更新失败')
  }
}

let rtcCall: WebRTCAudioCall | null = null
const careCallSeconds = ref(0)
const careMuted = ref(false)
const careVideoOn = ref(false)
const remoteVideoUrl = ref<string | null>(null)
const localVideoRef = ref<HTMLVideoElement | null>(null)
let careCallTimer: number | null = null

const formattedCareCallTime = computed(() => {
  const m = String(Math.floor(careCallSeconds.value / 60)).padStart(2, '0')
  const s = String(careCallSeconds.value % 60).padStart(2, '0')
  return `${m}:${s}`
})

function startCareCallTimer() {
  if (careCallTimer) return
  careCallSeconds.value = 0
  careCallTimer = window.setInterval(() => {
    careCallSeconds.value += 1
  }, 1000)
}

function stopCareCallTimer() {
  if (careCallTimer) {
    window.clearInterval(careCallTimer)
    careCallTimer = null
  }
  careCallSeconds.value = 0
  careMuted.value = false
  careVideoOn.value = false
  remoteVideoUrl.value = null
}

function toggleCareMute() {
  careMuted.value = !careMuted.value
  rtcCall?.setMuted(careMuted.value)
}

async function toggleCareVideo() {
  if (careVideoOn.value) {
    rtcCall?.stopVideo()
    careVideoOn.value = false
  } else {
    careVideoOn.value = true
    await nextTick()
    const ok = await rtcCall?.startVideo(localVideoRef.value)
    if (!ok) {
      careVideoOn.value = false
      MessagePlugin.warning('无法开启电脑摄像头，请检查权限')
    }
  }
}

function initRtc() {
  rtcCall?.closeSignaling()
  rtcCall = new WebRTCAudioCall(
    props.state.elder.id,
    'caregiver',
    () => {
      stopCareCallTimer()
      emit('refresh')
      MessagePlugin.info('对方已挂断通话')
    },
    () => {
      startCareCallTimer()
    },
    (url) => {
      remoteVideoUrl.value = url
    },
  )
  rtcCall.connectSignaling()
}

onMounted(() => {
  initRtc()
  loadOverview()
})
watch(
  () => props.state.elder.id,
  () => {
    initRtc()
  },
)
watch(
  () => [props.state.elder.id, props.state.tickets.length, props.state.memories.length],
  () => {
    loadOverview()
  },
)
let ringTimer: number | null = null

function playWebCallChime(incoming: boolean) {
  try {
    const AudioCtx = window.AudioContext || (window as any).webkitAudioContext
    const ctx = new AudioCtx()
    const osc = ctx.createOscillator()
    const gain = ctx.createGain()
    osc.type = 'sine'
    osc.frequency.setValueAtTime(incoming ? 880 : 440, ctx.currentTime)
    if (incoming) {
      osc.frequency.setValueAtTime(660, ctx.currentTime + 0.16)
    }
    gain.gain.setValueAtTime(0.08, ctx.currentTime)
    gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.4)
    osc.connect(gain)
    gain.connect(ctx.destination)
    osc.start()
    osc.stop(ctx.currentTime + 0.42)
    window.setTimeout(() => ctx.close().catch(() => {}), 500)
  } catch {
    // ignore
  }
}

function startWebRingtone(incoming: boolean) {
  stopWebRingtone()
  if (incoming) {
    startCustomRingtone()
  } else {
    playWebCallChime(false)
    ringTimer = window.setInterval(() => playWebCallChime(false), 2000)
  }
}

function stopWebRingtone() {
  stopCustomRingtone()
  if (ringTimer) {
    window.clearInterval(ringTimer)
    ringTimer = null
  }
}

watch(() => props.state.live_state?.call_status, (st) => {
  if (st === 'in_call') {
    stopWebRingtone()
    startCareCallTimer()
  } else if (st === 'ringing_elder') {
    startWebRingtone(false)
  } else if (st === 'calling_caregiver') {
    startWebRingtone(true)
  } else {
    stopWebRingtone()
    stopCareCallTimer()
  }
})
watch(() => props.state.elder.id, () => initRtc())
onUnmounted(() => {
  stopWebRingtone()
  stopCareCallTimer()
  rtcCall?.closeSignaling()
})

async function callElder() {
  try {
    await companionApi.startCallElder(props.state.elder.id, '小李护理员')
    await rtcCall?.startCallAsCaller()
    emit('refresh')
    MessagePlugin.success(`正在实时语音呼叫 ${props.state.elder.name}…`)
  } catch {
    MessagePlugin.error('呼叫失败')
  }
}

async function answerElderCall() {
  try {
    await companionApi.answerCall(props.state.elder.id)
    await rtcCall?.startCallAsCaller()
    startCareCallTimer()
    emit('refresh')
  } catch {
    MessagePlugin.error('接听失败')
  }
}

async function hangupCaregiverCall() {
  rtcCall?.hangup()
  await companionApi.hangupCall(props.state.elder.id)
  emit('refresh')
  MessagePlugin.info('已挂断通话')
}

function openElderWindow() {
  const url = `${window.location.origin}${window.location.pathname}#/elder`
  window.open(url, '_blank')
}
</script>

<template>
  <div class="caregiver-app">
    <!-- 手机全屏音视频通话界面（护工呼叫老人） -->
    <div v-if="['calling_caregiver', 'ringing_elder', 'in_call'].includes(state.live_state?.call_status || '')" class="phone-call-overlay">
      <img v-if="remoteVideoUrl" :src="remoteVideoUrl" class="remote-video-bg" alt="老人视频" />

      <video
        v-show="careVideoOn"
        ref="localVideoRef"
        autoplay
        muted
        playsinline
        class="local-pip-video"
      ></video>

      <div class="call-top-badge">
        {{
          state.live_state?.call_status === 'ringing_elder'
            ? '正在呼叫老人'
            : state.live_state?.call_status === 'calling_caregiver'
              ? '老人主动呼叫来电'
              : `通话中 ${formattedCareCallTime}`
        }}
      </div>

      <div v-if="!remoteVideoUrl" class="call-center-profile">
        <div
          class="call-avatar-halo"
          :class="{ ringing: state.live_state?.call_status === 'ringing_elder' || state.live_state?.call_status === 'calling_caregiver' }"
        >
          <img
            v-if="getPortraitUrl(state.elder.id)"
            :src="getPortraitUrl(state.elder.id)!"
            class="call-big-avatar"
            style="object-fit: cover;"
          />
          <div v-else class="call-big-avatar">{{ state.elder.avatar_text }}</div>
        </div>
        <div class="call-peer-name">{{ state.elder.name }}</div>
        <div class="call-peer-status">
          {{
            state.live_state?.call_status === 'ringing_elder'
              ? `${state.elder.room} · 等待对方接听…`
              : state.live_state?.call_status === 'calling_caregiver'
                ? `${state.elder.room} · 请求与您通话，请接听`
                : `通话中 ${formattedCareCallTime}`
          }}
        </div>
      </div>
      <div v-else></div>

      <div class="call-bottom-actions">
        <template v-if="state.live_state?.call_status === 'calling_caregiver'">
          <button class="call-circle-btn reject" @click="hangupCaregiverCall">
            <CloseIcon />
            <span>拒绝</span>
          </button>
          <button class="call-circle-btn accept" @click="answerElderCall">
            <CallIcon />
            <span>接听</span>
          </button>
        </template>
        <template v-else>
          <button class="call-circle-btn util" :class="{ muted: careMuted }" @click="toggleCareMute">
            <MicrophoneIcon />
            <span>{{ careMuted ? '已静音' : '静音' }}</span>
          </button>
          <button class="call-circle-btn reject" @click="hangupCaregiverCall">
            <CloseIcon />
            <span>挂断</span>
          </button>
          <button class="call-circle-btn util" :class="{ muted: careVideoOn }" @click="toggleCareVideo">
            <VideoIcon />
            <span>{{ careVideoOn ? '关摄像头' : '开摄像头' }}</span>
          </button>
        </template>
      </div>
    </div>

    <!-- 全局高风险异常实时警报条（任意老人异常立即提醒护工） -->
    <div
      v-if="globalHighRiskTickets.length > 0"
      class="global-alert-bar"
      @click="() => { emit('select-elder', globalHighRiskTickets[0].elder_id); activeNav = 'workspace' }"
    >
      <ErrorCircleIcon style="flex-shrink: 0" />
      <span>
        紧急提醒：{{ globalHighRiskTickets[0].elder_name }} 有 {{ globalHighRiskTickets.length }} 条高风险异常待核实（点击处理）
      </span>
    </div>

    <div class="cg-body">
      <!-- 1. 小助手 Tab（豆包式对话） -->
      <div v-if="activeNav === 'assistant'" class="cg-assistant-view">
        <div ref="chatListRef" class="cg-chat-stream">
          <div class="cg-target-banner">
            <span class="live-dot"></span>
            正在协同照护：<strong>{{ state.elder.name }}</strong> · {{ state.elder.room }}
          </div>

          <div v-for="item in assistantHistory" :key="item.id" class="cg-msg-wrap">
            <div v-if="item.role === 'caregiver'" class="cg-user-row">
              <div class="cg-user-bubble">{{ item.content }}</div>
            </div>

            <div v-else class="cg-agent-row">
              <img src="/xiaoban-avatar.jpg" alt="小伴" class="cg-agent-avatar" />
              <div class="cg-agent-col">
                <div class="cg-agent-name">小伴协同助手</div>
                <div class="cg-agent-bubble">
                  <div class="cg-agent-text">{{ item.content }}</div>
                  <div v-if="item.actions && item.actions.length" class="cg-action-tags">
                    <t-tag
                      v-for="(act, idx) in item.actions"
                      :key="idx"
                      size="small"
                      theme="success"
                      variant="light"
                      shape="round"
                    >
                      ✓ {{ act }}
                    </t-tag>
                  </div>
                  <div v-if="item.ticketId" style="margin-top: 8px; display: flex; gap: 6px">
                    <t-button
                      size="small"
                      :theme="item.isRisk ? 'danger' : 'primary'"
                      shape="round"
                      @click="confirmTicket(item.ticketId)"
                    >
                      <template #icon><CheckCircleIcon /></template>
                      立即核实处理
                    </t-button>
                    <t-button size="small" variant="outline" shape="round" @click="activeNav = 'workspace'">
                      查看工作台
                    </t-button>
                  </div>
                </div>
              </div>
            </div>
          </div>

          <!-- AI 正在思考中（左侧占位气泡） -->
          <div v-if="executing" class="cg-msg-wrap">
            <div class="cg-agent-row">
              <img src="/xiaoban-avatar.jpg" alt="小伴" class="cg-agent-avatar" />
              <div class="cg-agent-col">
                <div class="cg-agent-name">小伴协同助手</div>
                <div class="cg-agent-bubble thinking-bubble">
                  <span class="typing-dots"><i></i><i></i><i></i></span>
                  <span class="thinking-label">小伴正在思考并处理中…</span>
                </div>
              </div>
            </div>
          </div>
        </div>

        <div class="cg-chat-dock">
          <!-- ➕ @人员选择器弹出层 -->
          <div v-if="showMentionPicker" class="mention-popover">
            <div class="mention-title">选择要 @ 的老人（可全选广播提醒）：</div>
            <div class="mention-grid">
              <button class="mention-pill all" @click="insertMention('@全部老人')">
                @全部老人 ({{ overviewList.length }}人)
              </button>
              <button
                v-for="item in overviewList"
                :key="item.elder.id"
                class="mention-pill"
                @click="insertMention('@' + item.elder.name)"
              >
                @{{ item.elder.name }}
              </button>
            </div>
          </div>

          <div class="cg-quick-scroll">
            <button
              v-for="(q, i) in quickCommands"
              :key="i"
              class="cg-quick-chip"
              @click="runCaregiverCommand(q)"
            >
              {{ q }}
            </button>
          </div>
          <div class="cg-input-pill">
            <button
              class="cg-plus-btn"
              :class="{ active: showMentionPicker }"
              title="@指定老人或全部人"
              @click="showMentionPicker = !showMentionPicker"
            >
              <AddIcon />
            </button>
            <input
              v-model="commandText"
              type="text"
              class="cg-text-input"
              :disabled="voiceRecording || voiceTranscribing"
              :placeholder="voiceRecording ? '正在录音，再点麦克风发送…' : voiceTranscribing ? '正在语音识别…' : '发消息给小伴，或点左侧 + 号 @老人发布提醒…'"
              @keyup.enter="() => runCaregiverCommand()"
            />
            <button
              class="cg-mic-btn"
              :class="{ recording: voiceRecording }"
              :disabled="executing || voiceTranscribing"
              title="语音输入"
              @click="toggleCaregiverVoice"
            >
              <MicrophoneIcon />
            </button>
            <button
              class="cg-send-btn"
              :class="{ ready: commandText.trim().length > 0 && !executing }"
              :disabled="!commandText.trim() || executing"
              @click="() => runCaregiverCommand()"
            >
              <ArrowUpIcon v-if="!executing" />
              <t-loading v-else size="small" />
            </button>
          </div>
        </div>
      </div>

      <!-- 2. 工作台 Tab -->
      <div v-else-if="activeNav === 'workspace'" class="cg-scroll-page">
        <!-- 待处理 / 已归档 分段切换 -->
        <div class="ws-filter-bar">
          <button
            class="ws-filter-btn"
            :class="{ active: workspaceFilter === 'pending' }"
            @click="workspaceFilter = 'pending'"
          >
            待处理 ({{ pendingTickets.length + activeReminders.length }})
          </button>
          <button
            class="ws-filter-btn"
            :class="{ active: workspaceFilter === 'archived' }"
            @click="workspaceFilter = 'archived'"
          >
            已归档记录 ({{ archivedTotalCount }})
          </button>
        </div>

        <template v-if="workspaceFilter === 'pending'">
          <!-- 待处理工单区 -->
          <div class="section-header">
            <span>待人工确认工单</span>
            <t-tag :theme="pendingTickets.length ? 'danger' : 'success'" size="small" variant="light" shape="round">
              待处理 {{ pendingTickets.length }}
            </t-tag>
          </div>

          <div v-if="pendingTickets.length === 0" class="empty-card">
            当前暂无待处理工单，已处理的均已存入数据库并归档。
          </div>

          <div
            v-for="t in pendingTickets"
            :key="t.id"
            class="ticket-card"
            :class="{ 'ticket-risk': t.ticket_type === 'high_risk_medical' }"
          >
            <div class="m-card-top">
              <t-tag
                :theme="t.ticket_type === 'high_risk_medical' ? 'danger' : 'primary'"
                size="small"
                shape="round"
              >
                <template v-if="t.ticket_type === 'high_risk_medical'" #icon><ErrorCircleIcon /></template>
                {{ t.ticket_type === 'high_risk_medical' ? '医疗红线' : '生活便签' }}
              </t-tag>
              <span class="m-time">{{ t.created_at.slice(11, 16) }}</span>
            </div>
            <div class="m-card-title">{{ t.summary }}</div>
            <div class="m-card-quote">原话：「{{ t.original_quote }}」</div>

            <div class="m-card-footer">
              <t-button
                size="small"
                block
                :theme="t.ticket_type === 'high_risk_medical' ? 'danger' : 'primary'"
                shape="round"
                @click="confirmTicket(t.id)"
              >
                <template #icon><CheckCircleIcon /></template>
                {{ t.ticket_type === 'high_risk_medical' ? '我已当面核实处理' : '标记已协助处理（归档）' }}
              </t-button>
            </div>
          </div>

          <!-- 进行中日程提醒区 -->
          <div class="section-header" style="margin-top: 4px">
            <span>进行中日程与提醒 ({{ activeReminders.length }})</span>
            <t-button size="small" theme="primary" variant="text" @click="showAddReminder = true">
              <template #icon><AddIcon /></template>
              新增
            </t-button>
          </div>

          <div v-if="activeReminders.length === 0" class="empty-card">
            暂无待办提醒，可点击右上角「+ 新增」添加。
          </div>

          <div v-for="r in activeReminders" :key="r.id" class="rem-item-card">
            <div class="rem-left">
              <div class="rem-row-top">
                <t-tag size="small" :theme="r.requires_human_confirm ? 'danger' : 'warning'" variant="light" shape="round">
                  {{ r.time_str }}
                </t-tag>
                <span class="rem-name">{{ r.title }}</span>
              </div>
              <div class="rem-sub">来源：{{ r.created_by === 'caregiver' ? '护理员' : '老人' }}</div>
            </div>
            <div class="rem-ops">
              <t-button size="small" variant="text" theme="success" @click="completeReminder(r.id)">
                归档
              </t-button>
              <t-button size="small" variant="text" theme="danger" @click="removeReminder(r.id)">
                <DeleteIcon />
              </t-button>
            </div>
          </div>
        </template>

        <!-- 已归档视图（持久化在 SQLite 中） -->
        <template v-else>
          <div class="section-header">
            <span>已核实归档工单 ({{ confirmedTickets.length }})</span>
          </div>
          <div v-if="confirmedTickets.length === 0" class="empty-card">暂无已归档工单</div>
          <div v-for="t in confirmedTickets" :key="t.id" class="ticket-card archive-card">
            <div class="m-card-top">
              <t-tag theme="success" variant="light" size="small" shape="round">
                ✓ 已归档 · {{ t.ticket_type === 'high_risk_medical' ? '医疗核实' : '生活协助' }}
              </t-tag>
              <span class="m-time">{{ t.confirmed_at || t.created_at }}</span>
            </div>
            <div class="m-card-title">{{ t.summary }}</div>
            <div class="confirmed-text" style="margin-top: 6px">核实人：{{ t.confirmed_by || '小李护理员' }}</div>
          </div>

          <div class="section-header" style="margin-top: 6px">
            <span>已完成归档提醒 ({{ archivedReminders.length }})</span>
          </div>
          <div v-if="archivedReminders.length === 0" class="empty-card">暂无已归档提醒</div>
          <div v-for="r in archivedReminders" :key="r.id" class="rem-item-card archive-card">
            <div class="rem-left">
              <div class="rem-row-top">
                <t-tag size="small" theme="success" variant="light" shape="round">已完成</t-tag>
                <span class="rem-name">{{ r.time_str }} · {{ r.title }}</span>
              </div>
            </div>
            <t-button size="small" variant="text" theme="danger" @click="removeReminder(r.id)">
              <DeleteIcon />
            </t-button>
          </div>
        </template>
      </div>

      <!-- 3. 老人管理 Tab（网格卡片列表 -> 点进去看详情 & 打电话） -->
      <div v-else-if="activeNav === 'elder_mgmt'" class="cg-scroll-page">
        <!-- 列表视图：简洁头像+名字卡片 -->
        <template v-if="!showElderDetail">
          <div class="section-header">
            <span>全部入住老人 ({{ overviewList.length }})</span>
            <t-button size="small" theme="primary" variant="text" @click="showAddElder = true">
              <template #icon><AddIcon /></template>
              新增老人
            </t-button>
          </div>

          <div class="residents-grid">
            <div
              v-for="item in overviewList"
              :key="item.elder.id"
              class="resident-grid-card"
              :class="{ risk: item.high_risk_count > 0 }"
              @click="openElderDetail(item.elder.id)"
            >
              <span v-if="item.high_risk_count > 0" class="grid-risk-badge">!</span>
              <img
                v-if="getPortraitUrl(item.elder.id)"
                :src="getPortraitUrl(item.elder.id)!"
                class="grid-avatar"
                style="object-fit: cover;"
              />
              <div v-else class="grid-avatar">{{ item.elder.avatar_text }}</div>
              <div class="grid-name">{{ item.elder.name }}</div>
              <div class="grid-room">{{ item.elder.room }}</div>
            </div>
          </div>
        </template>

        <!-- 详情视图：返回按钮 + 呼叫按钮 + 记忆与日志 -->
        <template v-else>
          <div class="detail-topbar">
            <button class="back-btn" @click="showElderDetail = false">
              <ChevronLeftIcon />
              <span>返回老人列表</span>
            </button>
          </div>

          <!-- 实时定位 & 呼叫 Hero 卡片（仅在老人详情页展示） -->
          <div class="live-call-hero">
            <div class="hero-top">
              <div class="hero-loc-badge">
                <LocationIcon style="color: #3370ff" />
                <span>实时定位</span>
              </div>
              <span class="hero-time">{{ state.live_state?.location_updated_at?.slice(11, 16) || '刚刚' }} 更新</span>
            </div>
            <div class="hero-loc-text">{{ state.live_state?.location }}</div>
            <div class="hero-call-wrap">
              <button
                v-if="state.live_state?.call_status === 'idle'"
                class="hero-call-btn"
                @click="callElder"
              >
                <CallIcon />
                <span>直接音视频呼叫 {{ state.elder.name }}</span>
              </button>
              <button
                v-else
                class="hero-call-btn danger"
                @click="hangupCaregiverCall"
              >
                <CloseIcon />
                <span>
                  {{
                    state.live_state?.call_status === 'ringing_elder'
                      ? `正在呼叫 ${state.elder.name}…（点击取消）`
                      : `与 ${state.elder.name} 通话中（点击挂断）`
                  }}
                </span>
              </button>
            </div>
          </div>

          <div class="elder-hero-card">
          <div class="p-head">
            <img
              v-if="getPortraitUrl(state.elder.id)"
              :src="getPortraitUrl(state.elder.id)!"
              class="p-avatar"
              style="object-fit: cover;"
            />
            <div v-else class="p-avatar">{{ state.elder.avatar_text }}</div>
            <div>
              <div class="p-name">{{ state.elder.name }} · {{ state.elder.age }}岁</div>
              <div class="p-room">{{ state.elder.room }}</div>
            </div>
          </div>
          <div class="p-desc">{{ state.elder.persona }}</div>
          <div class="p-med">
            <ShieldErrorIcon style="flex-shrink: 0" />
            <span>{{ state.elder.medical_notes }}</span>
          </div>
        </div>

        <!-- 实时体征采集（血糖/血脂/血压/心率）+ AI 一键解析与注意事项 -->
        <div class="vitals-card">
          <div class="vitals-head">
            <span class="vitals-title">实时体征监测（穿戴设备模拟采集）</span>
            <span class="m-time">{{ state.latest_vital?.recorded_at?.slice(11, 16) || '刚刚' }}</span>
          </div>

          <div v-if="state.latest_vital" class="vitals-grid">
            <div class="v-cell">
              <div class="v-label">血糖</div>
              <div class="v-val" :class="{ high: state.latest_vital.blood_sugar >= 7.0 }">
                {{ state.latest_vital.blood_sugar }} <small>mmol/L</small>
              </div>
            </div>
            <div class="v-cell">
              <div class="v-label">血脂</div>
              <div class="v-val" :class="{ high: state.latest_vital.blood_lipid >= 5.2 }">
                {{ state.latest_vital.blood_lipid }} <small>mmol/L</small>
              </div>
            </div>
            <div class="v-cell">
              <div class="v-label">血压</div>
              <div class="v-val" :class="{ high: state.latest_vital.systolic_bp >= 140 }">
                {{ state.latest_vital.systolic_bp }}/{{ state.latest_vital.diastolic_bp }}
              </div>
            </div>
            <div class="v-cell">
              <div class="v-label">心率</div>
              <div class="v-val">
                {{ state.latest_vital.heart_rate }} <small>bpm</small>
              </div>
            </div>
          </div>

          <div class="vitals-actions">
            <t-button size="small" variant="outline" shape="round" :loading="simulatingVital" @click="triggerSimulateVital">
              采集最新数据
            </t-button>
            <t-button size="small" theme="primary" shape="round" :loading="analyzingVital" @click="triggerAnalyzeVital">
              AI 一键解析与注意事项
            </t-button>
          </div>

          <div v-if="vitalAnalysis" class="vital-ai-box">
            <div class="vai-sum">{{ vitalAnalysis.summary }}</div>
            <ul class="vai-list">
              <li v-for="(p, idx) in vitalAnalysis.precautions" :key="idx">{{ p }}</li>
            </ul>
            <div class="vai-disc">{{ vitalAnalysis.disclaimer }}</div>
          </div>
        </div>

        <div class="section-header">
          <span><HistoryIcon style="margin-right: 4px" />记忆纠错日志 ({{ state.memory_diffs.length }})</span>
          <t-button size="small" theme="primary" variant="text" @click="showAddMemory = true">
            <template #icon><AddIcon /></template>
            维护记忆
          </t-button>
        </div>

        <div v-if="state.memory_diffs.length === 0" class="empty-card">暂无记忆变更记录</div>
        <div v-for="d in state.memory_diffs" :key="d.id" class="diff-card">
          <div class="diff-top">
            <t-tag size="small" :theme="d.action === 'correct' ? 'warning' : 'primary'" variant="light" shape="round">
              {{ d.action === 'correct' ? '记忆纠错' : d.action === 'update' ? '记忆更新' : '新增记忆' }}
            </t-tag>
            <span class="m-time">{{ d.timestamp.slice(11, 16) }}</span>
          </div>
          <div v-if="d.old_value" class="diff-old">旧：{{ d.old_value }}</div>
          <div class="diff-new">新：{{ d.new_value }}</div>
        </div>

        <div class="section-header" style="margin-top: 4px">
          <span>当前生效记忆库 ({{ activeMemories.length }})</span>
        </div>
        <div v-for="m in activeMemories" :key="m.id" class="mem-card">
          <t-tag size="small" theme="success" variant="light" shape="round">{{ m.category }}</t-tag>
          <div class="mem-text">{{ m.value }}</div>
        </div>

        <div v-if="deprecatedMemories.length > 0" class="dep-box">
          <div class="dep-label">已失效旧记忆：</div>
          <div v-for="dm in deprecatedMemories" :key="dm.id" class="dep-line">{{ dm.value }}</div>
        </div>
        </template>
      </div>

      <!-- 4. 个人中心 Tab -->
      <div v-else class="cg-scroll-page">
        <div class="me-hero-card">
          <div class="me-avatar">李</div>
          <div class="me-info">
            <div class="me-name-row">
              <span class="me-name">小李护理员</span>
              <t-tag theme="success" variant="light" size="small" shape="round">在岗值班</t-tag>
            </div>
            <div class="me-role">A区资深照护师 · 工号 CG-0108</div>
          </div>
        </div>

        <!-- 班次数据概览 -->
        <div class="stats-grid">
          <div class="stat-box">
            <div class="stat-num">{{ confirmedTickets.length }}</div>
            <div class="stat-label">已核实工单</div>
          </div>
          <div class="stat-box">
            <div class="stat-num" :class="{ warn: pendingTickets.length > 0 }">{{ pendingTickets.length }}</div>
            <div class="stat-label">待处理事项</div>
          </div>
          <div class="stat-box">
            <div class="stat-num">{{ state.reminders.length }}</div>
            <div class="stat-label">老人提醒数</div>
          </div>
        </div>

        <!-- 功能菜单列表 -->
        <div class="menu-group-card">
          <div class="menu-row" @click="emit('open-report')">
            <div class="menu-left">
              <div class="menu-icon blue"><FilePasteIcon /></div>
              <span>生成今日家属脱敏日报</span>
            </div>
            <ChevronRightIcon class="menu-arrow" />
          </div>

          <div class="menu-row" @click="emit('open-config')">
            <div class="menu-left">
              <div class="menu-icon purple"><SettingIcon /></div>
              <span>大模型与语音 API 配置</span>
            </div>
            <ChevronRightIcon class="menu-arrow" />
          </div>

          <div class="menu-row" @click="openElderWindow">
            <div class="menu-left">
              <div class="menu-icon orange"><UserIcon /></div>
              <span>新窗口打开老人手机端</span>
            </div>
            <ChevronRightIcon class="menu-arrow" />
          </div>

          <div class="menu-row" @click="emit('reset-demo')">
            <div class="menu-left">
              <div class="menu-icon red"><RefreshIcon /></div>
              <span>初始化系统数据</span>
            </div>
            <ChevronRightIcon class="menu-arrow" />
          </div>
        </div>

        <div class="compliance-card">
          <div class="comp-title">安全与医疗合规准则</div>
          <div class="comp-desc">
            1. 涉及用药/健康决策，AI 仅作提醒整理并强制推送护工人工确认。<br />
            2. 个人隐私与健康档案均已加密脱敏处理。
          </div>
        </div>
      </div>
    </div>

    <!-- 底部 4-Tab App 导航栏 -->
    <nav class="cg-bottom-nav">
      <button
        class="nav-tab-btn"
        :class="{ active: activeNav === 'assistant' }"
        @click="activeNav = 'assistant'"
      >
        <ChatIcon class="nav-tab-icon" />
        <span>小助手</span>
      </button>

      <button
        class="nav-tab-btn"
        :class="{ active: activeNav === 'workspace' }"
        @click="activeNav = 'workspace'"
      >
        <div class="icon-badge-wrap">
          <TaskIcon class="nav-tab-icon" />
          <span v-if="globalPendingTickets.length > 0" class="nav-dot">{{ globalPendingTickets.length }}</span>
        </div>
        <span>工作台</span>
      </button>

      <button
        class="nav-tab-btn"
        :class="{ active: activeNav === 'elder_mgmt' }"
        @click="activeNav = 'elder_mgmt'"
      >
        <HistoryIcon class="nav-tab-icon" />
        <span>老人管理</span>
      </button>

      <button
        class="nav-tab-btn"
        :class="{ active: activeNav === 'profile' }"
        @click="activeNav = 'profile'"
      >
        <UserIcon class="nav-tab-icon" />
        <span>个人中心</span>
      </button>
    </nav>

    <!-- 新增提醒弹窗 -->
    <t-dialog v-model:visible="showAddReminder" header="新增老人端提醒" @confirm="submitReminder">
      <t-form label-align="top">
        <t-form-item label="提醒内容">
          <t-input v-model="newRem.title" placeholder="例如：下午吃水果" />
        </t-form-item>
        <t-form-item label="提醒时间">
          <t-input v-model="newRem.time_str" placeholder="例如：15:30" />
        </t-form-item>
        <t-form-item label="类别">
          <t-select v-model="newRem.category">
            <t-option value="life" label="生活照护" />
            <t-option value="activity" label="院内活动" />
            <t-option value="medication_reminder" label="常规服药提醒" />
          </t-select>
        </t-form-item>
        <t-form-item>
          <t-checkbox v-model="newRem.requires_human_confirm">需要当班护理员当面确认</t-checkbox>
        </t-form-item>
      </t-form>
    </t-dialog>

    <!-- 修改/新增记忆弹窗 -->
    <t-dialog v-model:visible="showAddMemory" header="维护老人记忆库" @confirm="submitMemory">
      <t-form label-align="top">
        <t-form-item label="记忆分类">
          <t-select v-model="newMem.category">
            <t-option value="diet" label="饮食忌口 (diet)" />
            <t-option value="schedule" label="日程安排 (schedule)" />
            <t-option value="preference" label="兴趣偏好 (preference)" />
            <t-option value="habit" label="生活习惯 (habit)" />
          </t-select>
        </t-form-item>
        <t-form-item label="记忆键">
          <t-input v-model="newMem.key" />
        </t-form-item>
        <t-form-item label="新记忆内容">
          <t-input v-model="newMem.value" placeholder="例如：不吃海鲜" />
        </t-form-item>
      </t-form>
    </t-dialog>

    <!-- 新增入住老人弹窗 -->
    <t-dialog v-model:visible="showAddElder" header="新增入住老人档案" @confirm="submitNewElder">
      <t-form label-align="top">
        <t-form-item label="老人称呼（脱敏）">
          <t-input v-model="newElder.name" placeholder="例如：刘大爷" />
        </t-form-item>
        <t-form-item label="年龄">
          <t-input v-model="newElder.age" type="number" />
        </t-form-item>
        <t-form-item label="房间床位">
          <t-input v-model="newElder.room" placeholder="例如：C区 302室" />
        </t-form-item>
        <t-form-item label="性格与兴趣简介">
          <t-input v-model="newElder.persona" placeholder="例如：喜欢听京剧、散步" />
        </t-form-item>
        <t-form-item label="常规用药/护理备注">
          <t-input v-model="newElder.medical_notes" placeholder="例如：午饭后常规降压药提醒" />
        </t-form-item>
      </t-form>
    </t-dialog>
  </div>
</template>

<style scoped>
.caregiver-app {
  position: relative;
  display: flex;
  flex-direction: column;
  height: 100%;
  background: #f5f7fa;
}

.phone-call-overlay {
  position: absolute;
  inset: 0;
  z-index: 40;
  background: radial-gradient(circle at 50% 25%, #1e3a8a 0%, #0f172a 55%, #060913 100%);
  color: #ffffff;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  align-items: center;
  padding: 30px 20px 34px;
  overflow: hidden;
}

.phone-call-overlay::before {
  content: '';
  position: absolute;
  inset: 0;
  background: linear-gradient(180deg, rgba(0, 0, 0, 0.45) 0%, transparent 25%, transparent 65%, rgba(0, 0, 0, 0.65) 100%);
  z-index: 1;
  pointer-events: none;
}

.remote-video-bg {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  z-index: 0;
}

.local-pip-video {
  position: absolute;
  top: 70px;
  right: 16px;
  width: 102px;
  height: 142px;
  object-fit: cover;
  border-radius: 18px;
  border: 1.5px solid rgba(255, 255, 255, 0.45);
  box-shadow: 0 12px 28px rgba(0, 0, 0, 0.5);
  z-index: 3;
  transform: scaleX(-1);
}

.call-top-badge,
.call-center-profile,
.call-bottom-actions {
  position: relative;
  z-index: 2;
}

.call-top-badge {
  font-size: 13px;
  font-weight: 600;
  color: #ffffff;
  letter-spacing: 0.5px;
  padding: 8px 16px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.14);
  backdrop-filter: blur(16px);
  border: 1px solid rgba(255, 255, 255, 0.18);
  box-shadow: 0 4px 16px rgba(0, 0, 0, 0.2);
}

.call-center-profile {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 14px;
}

.call-avatar-halo {
  width: 124px;
  height: 124px;
  border-radius: 50%;
  padding: 10px;
  background: rgba(255, 255, 255, 0.12);
  border: 1px solid rgba(255, 255, 255, 0.2);
  display: flex;
  align-items: center;
  justify-content: center;
}

.call-avatar-halo.ringing {
  animation: callHaloPulse 1.4s infinite ease-out;
}

@keyframes callHaloPulse {
  0% {
    box-shadow: 0 0 0 0 rgba(59, 130, 246, 0.55);
  }
  100% {
    box-shadow: 0 0 0 30px rgba(59, 130, 246, 0);
  }
}

.call-big-avatar {
  width: 100px;
  height: 100px;
  border-radius: 50%;
  background: linear-gradient(135deg, #ff9a44, #ff5e3a);
  color: #ffffff;
  font-size: 38px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 10px 26px rgba(255, 94, 58, 0.4);
}

.call-peer-name {
  font-size: 26px;
  font-weight: 700;
  letter-spacing: 0.5px;
}

.call-peer-status {
  font-size: 14px;
  color: rgba(255, 255, 255, 0.8);
}

.call-bottom-actions {
  width: calc(100% - 16px);
  display: flex;
  justify-content: space-evenly;
  align-items: center;
  padding: 14px 16px;
  border-radius: 32px;
  background: rgba(15, 23, 42, 0.55);
  backdrop-filter: blur(22px);
  border: 1px solid rgba(255, 255, 255, 0.14);
  box-shadow: 0 12px 32px rgba(0, 0, 0, 0.45);
}

.call-circle-btn {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
  border: none;
  background: transparent;
  color: #ffffff;
  font-size: 13px;
  cursor: pointer;
}

.call-circle-btn :deep(svg) {
  width: 64px;
  height: 64px;
  padding: 18px;
  border-radius: 50%;
  box-sizing: border-box;
}

.call-circle-btn.reject :deep(svg) {
  background: #f53f3f;
  box-shadow: 0 8px 20px rgba(245, 63, 63, 0.4);
}

.call-circle-btn.accept :deep(svg) {
  background: #00b42a;
  box-shadow: 0 8px 20px rgba(0, 180, 42, 0.4);
}

.call-circle-btn.util :deep(svg) {
  background: rgba(255, 255, 255, 0.16);
}

.call-circle-btn.util.muted :deep(svg) {
  background: #ffffff;
  color: #1f2329;
}

.global-alert-bar {
  background: #fff2f0;
  border-bottom: 1px solid #ffccc7;
  color: #cf1322;
  padding: 7px 12px;
  font-size: 12px;
  font-weight: 600;
  display: flex;
  align-items: center;
  gap: 6px;
  cursor: pointer;
}

.residents-scroll {
  display: flex;
  gap: 8px;
  overflow-x: auto;
  padding-bottom: 4px;
  scrollbar-width: none;
}

.residents-scroll::-webkit-scrollbar {
  display: none;
}

.resident-chip-card {
  flex-shrink: 0;
  width: 148px;
  background: #ffffff;
  border: 1.5px solid #eef0f4;
  border-radius: 12px;
  padding: 9px 10px;
  cursor: pointer;
  transition: all 0.15s ease;
}

.resident-chip-card.active {
  border-color: #3370ff;
  background: #f5f8ff;
}

.resident-chip-card.risk {
  border-color: #f53f3f;
}

.rc-top {
  display: flex;
  align-items: center;
  gap: 7px;
  position: relative;
}

.rc-avatar {
  width: 28px;
  height: 28px;
  border-radius: 50%;
  background: linear-gradient(135deg, #ff9a44, #ff7d00);
  color: #fff;
  font-size: 13px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.rc-name {
  font-size: 13px;
  font-weight: 700;
  color: #1f2329;
}

.rc-room {
  font-size: 11px;
  color: #8f959e;
}

.rc-risk-dot {
  margin-left: auto;
  width: 16px;
  height: 16px;
  border-radius: 50%;
  background: #f53f3f;
  color: #fff;
  font-size: 11px;
  font-weight: 700;
  text-align: center;
  line-height: 16px;
}

.rc-med {
  font-size: 11px;
  color: #646a73;
  margin-top: 6px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.cg-body {
  flex: 1;
  min-height: 0;
  overflow: hidden;
  display: flex;
  flex-direction: column;
}

/* 1. 小助手豆包式对话 */
.cg-assistant-view {
  flex: 1;
  display: flex;
  flex-direction: column;
  min-height: 0;
  background: linear-gradient(180deg, #f8faff 0%, #ffffff 35%);
}

.cg-chat-stream {
  flex: 1;
  overflow-y: auto;
  padding: 12px 14px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.cg-target-banner {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  align-self: center;
  font-size: 12px;
  color: #4e5969;
  background: #ffffff;
  border: 1px solid #ebedf0;
  padding: 5px 12px;
  border-radius: 999px;
  box-shadow: 0 2px 6px rgba(0, 0, 0, 0.03);
}

.live-dot {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: #00b42a;
}

.cg-msg-wrap {
  display: flex;
  flex-direction: column;
}

.cg-user-row {
  display: flex;
  justify-content: flex-end;
}

.cg-user-bubble {
  max-width: 82%;
  background: linear-gradient(135deg, #4b83ff, #3370ff);
  color: #ffffff;
  padding: 10px 14px;
  border-radius: 18px 18px 4px 18px;
  font-size: 14px;
  line-height: 1.5;
  box-shadow: 0 4px 12px rgba(51, 112, 255, 0.2);
}

.cg-agent-row {
  display: flex;
  align-items: flex-start;
  gap: 10px;
}

.cg-agent-avatar {
  width: 32px;
  height: 32px;
  border-radius: 50%;
  object-fit: cover;
  flex-shrink: 0;
  border: 1.5px solid #dbe8ff;
}

.cg-agent-col {
  flex: 1;
  min-width: 0;
}

.cg-agent-name {
  font-size: 12px;
  color: #8f959e;
  margin-bottom: 4px;
}

.cg-agent-bubble {
  background: #ffffff;
  border: 1px solid #eef0f4;
  border-radius: 4px 16px 16px 16px;
  padding: 10px 13px;
  box-shadow: 0 2px 10px rgba(0, 0, 0, 0.03);
}

.cg-agent-text {
  font-size: 14px;
  line-height: 1.6;
  color: #1f2329;
  white-space: pre-line;
}

.thinking-bubble {
  display: inline-flex;
  align-items: center;
  gap: 8px;
}

.thinking-label {
  font-size: 13px;
  color: #646a73;
}

.typing-dots {
  display: inline-flex;
  align-items: center;
  gap: 3px;
}

.typing-dots i {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: #3370ff;
  animation: dotBounce 1s infinite ease-in-out;
}

.typing-dots i:nth-child(2) {
  animation-delay: 0.16s;
}

.typing-dots i:nth-child(3) {
  animation-delay: 0.32s;
}

@keyframes dotBounce {
  0%, 80%, 100% {
    transform: scale(0.6);
    opacity: 0.4;
  }
  40% {
    transform: scale(1);
    opacity: 1;
  }
}

.cg-action-tags {
  margin-top: 8px;
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.cg-chat-dock {
  padding: 8px 12px 12px;
  border-top: 1px solid #f0f2f5;
  background: #ffffff;
}

.cg-quick-scroll {
  display: flex;
  gap: 6px;
  overflow-x: auto;
  padding-bottom: 8px;
  scrollbar-width: none;
}

.cg-quick-scroll::-webkit-scrollbar {
  display: none;
}

.cg-quick-chip {
  flex-shrink: 0;
  border: 1px solid #ebedf0;
  background: #f7f8fa;
  color: #4e5969;
  border-radius: 999px;
  padding: 5px 11px;
  font-size: 12px;
  cursor: pointer;
  transition: all 0.15s ease;
}

.cg-quick-chip:hover {
  background: #eef4ff;
  color: #3370ff;
  border-color: #c9d8ff;
}

.cg-input-pill {
  display: flex;
  align-items: center;
  gap: 6px;
  background: #f4f6f9;
  border: 1.5px solid #e5e7eb;
  border-radius: 999px;
  padding: 4px 6px;
  transition: all 0.2s ease;
}

.cg-plus-btn {
  width: 32px;
  height: 32px;
  border-radius: 50%;
  border: none;
  background: #ffffff;
  color: #4e5969;
  display: flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  flex-shrink: 0;
  box-shadow: 0 1px 4px rgba(0, 0, 0, 0.06);
}

.cg-plus-btn.active {
  background: #3370ff;
  color: #ffffff;
}

.mention-popover {
  background: #ffffff;
  border: 1px solid #e5e9f2;
  border-radius: 14px;
  padding: 10px 12px;
  margin-bottom: 8px;
  box-shadow: 0 8px 24px rgba(0, 0, 0, 0.08);
}

.mention-title {
  font-size: 12px;
  font-weight: 600;
  color: #646a73;
  margin-bottom: 8px;
}

.mention-grid {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.mention-pill {
  border: 1px solid #dce6ff;
  background: #f5f8ff;
  color: #3370ff;
  border-radius: 999px;
  padding: 5px 11px;
  font-size: 12px;
  font-weight: 600;
  cursor: pointer;
}

.mention-pill.all {
  background: #3370ff;
  color: #ffffff;
  border-color: #3370ff;
}

.residents-grid {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 10px;
}

.resident-grid-card {
  position: relative;
  background: #ffffff;
  border: 1px solid #eef0f4;
  border-radius: 16px;
  padding: 16px 12px;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
  cursor: pointer;
  box-shadow: 0 3px 10px rgba(0, 0, 0, 0.03);
  transition: transform 0.15s ease, border-color 0.15s ease;
}

.resident-grid-card:hover {
  transform: translateY(-2px);
  border-color: #3370ff;
}

.resident-grid-card.risk {
  border-color: #f53f3f;
  background: #fff7f7;
}

.grid-risk-badge {
  position: absolute;
  top: 10px;
  right: 10px;
  width: 18px;
  height: 18px;
  border-radius: 50%;
  background: #f53f3f;
  color: #fff;
  font-size: 11px;
  font-weight: 700;
  text-align: center;
  line-height: 18px;
}

.grid-avatar {
  width: 50px;
  height: 50px;
  border-radius: 50%;
  background: linear-gradient(135deg, #ff9a44, #ff7d00);
  color: #fff;
  font-size: 20px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
}

.grid-name {
  font-size: 15px;
  font-weight: 700;
  color: #1f2329;
}

.grid-room {
  font-size: 12px;
  color: #8f959e;
}

.detail-topbar {
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 8px;
}

.back-btn {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  border: 1px solid #e5e7eb;
  background: #ffffff;
  color: #1f2329;
  border-radius: 999px;
  padding: 6px 12px;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.detail-call-btn {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  border: none;
  background: linear-gradient(135deg, #4b83ff, #3370ff);
  color: #ffffff;
  border-radius: 999px;
  padding: 7px 14px;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
  box-shadow: 0 4px 12px rgba(51, 112, 255, 0.25);
}

.vitals-card {
  background: #ffffff;
  border: 1px solid #e5e9f2;
  border-radius: 16px;
  padding: 13px;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.vitals-head {
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.vitals-title {
  font-size: 13px;
  font-weight: 700;
  color: #1f2329;
}

.vitals-grid {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 8px;
}

.v-cell {
  background: #f7f9fc;
  border-radius: 10px;
  padding: 8px 10px;
}

.v-label {
  font-size: 11px;
  color: #8f959e;
}

.v-val {
  font-size: 16px;
  font-weight: 700;
  color: #1f2329;
  margin-top: 2px;
}

.v-val.high {
  color: #d46b08;
}

.v-val small {
  font-size: 11px;
  font-weight: 400;
  color: #646a73;
}

.vitals-actions {
  display: flex;
  gap: 8px;
}

.vital-ai-box {
  background: #f5f8ff;
  border: 1px solid #d6e4ff;
  border-radius: 12px;
  padding: 10px 12px;
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.vai-sum {
  font-size: 13px;
  font-weight: 600;
  color: #1f2329;
}

.vai-list {
  margin: 0;
  padding-left: 16px;
  font-size: 12px;
  color: #4e5969;
  line-height: 1.5;
}

.vai-disc {
  font-size: 11px;
  color: #cf1322;
  background: #fff2f0;
  padding: 5px 8px;
  border-radius: 6px;
}

.cg-input-pill:focus-within {
  background: #ffffff;
  border-color: #3370ff;
  box-shadow: 0 4px 14px rgba(51, 112, 255, 0.12);
}

.cg-text-input {
  flex: 1;
  border: none;
  outline: none;
  background: transparent;
  font-size: 14px;
  color: #1f2329;
}

.cg-mic-btn {
  width: 34px;
  height: 34px;
  border-radius: 50%;
  border: none;
  background: #eef3ff;
  color: #3370ff;
  display: flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
  flex-shrink: 0;
  transition: all 0.2s;
}

.cg-mic-btn.recording {
  background: #ef4444;
  color: #fff;
  animation: cgMicPulse 1.2s infinite;
}

@keyframes cgMicPulse {
  0%, 100% { box-shadow: 0 0 0 0 rgba(239, 68, 68, 0.45); }
  50% { box-shadow: 0 0 0 6px rgba(239, 68, 68, 0); }
}

.cg-send-btn {
  width: 34px;
  height: 34px;
  border-radius: 50%;
  border: none;
  background: #c9cdd4;
  color: #fff;
  display: flex;
  align-items: center;
  justify-content: center;
  cursor: not-allowed;
}

.cg-send-btn.ready {
  background: linear-gradient(135deg, #4b83ff, #3370ff);
  cursor: pointer;
}

/* 2, 3, 4. 通用滚动页面 */
.cg-scroll-page {
  flex: 1;
  overflow-y: auto;
  padding: 12px 14px;
  background: #f5f7fa;
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.live-call-hero {
  background: linear-gradient(135deg, #ffffff 0%, #eef4ff 100%);
  border: 1px solid #dce6ff;
  border-radius: 16px;
  padding: 14px;
  box-shadow: 0 6px 18px rgba(51, 112, 255, 0.08);
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.hero-top {
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.hero-loc-badge {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  font-size: 12px;
  font-weight: 700;
  color: #3370ff;
}

.hero-time {
  font-size: 11px;
  color: #8f959e;
}

.hero-loc-text {
  font-size: 14px;
  font-weight: 600;
  color: #1f2329;
}

.hero-call-btn {
  height: 40px;
  width: 100%;
  border: none;
  border-radius: 999px;
  background: linear-gradient(135deg, #4b83ff, #3370ff);
  color: #ffffff;
  font-size: 14px;
  font-weight: 600;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 6px;
  cursor: pointer;
  box-shadow: 0 6px 14px rgba(51, 112, 255, 0.25);
}

.hero-call-btn.danger {
  background: linear-gradient(135deg, #ff6b6b, #f53f3f);
  box-shadow: 0 6px 14px rgba(245, 63, 63, 0.25);
}

.ws-filter-bar {
  display: flex;
  background: #ebedf0;
  border-radius: 12px;
  padding: 3px;
  gap: 4px;
}

.ws-filter-btn {
  flex: 1;
  border: none;
  background: transparent;
  padding: 7px 8px;
  border-radius: 9px;
  font-size: 13px;
  font-weight: 600;
  color: #646a73;
  cursor: pointer;
  transition: all 0.15s ease;
}

.ws-filter-btn.active {
  background: #ffffff;
  color: #3370ff;
  box-shadow: 0 2px 6px rgba(0, 0, 0, 0.06);
}

.archive-card {
  background: #fafbfc;
  border-color: #e5e9f2;
}

.section-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  font-size: 13px;
  font-weight: 700;
  color: #4e5969;
  padding: 2px 2px 0;
}

.empty-card {
  background: #ffffff;
  border-radius: 14px;
  padding: 18px 14px;
  text-align: center;
  font-size: 13px;
  color: #8f959e;
  border: 1px solid #eef0f4;
}

.ticket-card {
  background: #ffffff;
  border-radius: 14px;
  padding: 12px 14px;
  border: 1px solid #eef0f4;
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.02);
}

.ticket-risk {
  border-color: #ffccc7;
  background: linear-gradient(180deg, #fff5f5 0%, #ffffff 100%);
}

.ticket-done {
  opacity: 0.7;
}

.m-card-top {
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.m-time {
  font-size: 11px;
  color: #8f959e;
}

.m-card-title {
  font-size: 14px;
  font-weight: 600;
  color: #1f2329;
  margin-top: 6px;
}

.m-card-quote {
  font-size: 12px;
  color: #646a73;
  margin-top: 4px;
}

.m-card-footer {
  margin-top: 10px;
}

.confirmed-text {
  font-size: 12px;
  color: #009a29;
  font-weight: 600;
}

.rem-item-card {
  background: #ffffff;
  border-radius: 14px;
  padding: 10px 12px;
  border: 1px solid #eef0f4;
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.rem-row-top {
  display: flex;
  align-items: center;
  gap: 6px;
}

.rem-name {
  font-size: 13px;
  font-weight: 600;
}

.rem-name.done {
  text-decoration: line-through;
  color: #8f959e;
}

.rem-sub {
  font-size: 11px;
  color: #8f959e;
  margin-top: 4px;
}

.rem-ops {
  display: flex;
  align-items: center;
}

.elder-hero-card {
  background: linear-gradient(135deg, #ffffff 0%, #fff8f0 100%);
  border: 1px solid #f2e6d8;
  border-radius: 16px;
  padding: 14px;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.p-head {
  display: flex;
  align-items: center;
  gap: 10px;
}

.p-avatar {
  width: 40px;
  height: 40px;
  border-radius: 50%;
  background: linear-gradient(135deg, #ff9a44, #ff7d00);
  color: #fff;
  font-size: 17px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
}

.p-name {
  font-size: 15px;
  font-weight: 700;
  color: #1f2329;
}

.p-room {
  font-size: 12px;
  color: #646a73;
}

.p-desc {
  font-size: 13px;
  color: #4e5969;
  line-height: 1.5;
}

.p-med {
  display: flex;
  align-items: flex-start;
  gap: 6px;
  font-size: 12px;
  color: #d46b08;
  background: #fff7e6;
  padding: 8px 10px;
  border-radius: 10px;
}

.diff-card {
  background: #ffffff;
  border-left: 3px solid #ff7d00;
  padding: 10px 12px;
  border-radius: 10px;
  box-shadow: 0 2px 6px rgba(0, 0, 0, 0.02);
}

.diff-top {
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.diff-old {
  font-size: 12px;
  color: #cb2634;
  text-decoration: line-through;
  margin-top: 4px;
}

.diff-new {
  font-size: 13px;
  color: #009a29;
  font-weight: 600;
  margin-top: 2px;
}

.mem-card {
  background: #ffffff;
  border: 1px solid #eef0f4;
  border-radius: 12px;
  padding: 9px 12px;
  display: flex;
  align-items: flex-start;
  gap: 8px;
}

.mem-text {
  font-size: 13px;
  color: #1f2329;
  line-height: 1.45;
}

.dep-box {
  background: #eef0f4;
  border-radius: 10px;
  padding: 8px 10px;
  font-size: 12px;
  color: #8f959e;
}

.dep-label {
  font-weight: 600;
  margin-bottom: 2px;
}

.dep-line {
  text-decoration: line-through;
}

/* 4. 个人中心样式 */
.me-hero-card {
  background: linear-gradient(135deg, #3370ff 0%, #5b8cff 100%);
  border-radius: 18px;
  padding: 18px 16px;
  color: #ffffff;
  display: flex;
  align-items: center;
  gap: 14px;
  box-shadow: 0 10px 24px rgba(51, 112, 255, 0.24);
}

.me-avatar {
  width: 52px;
  height: 52px;
  border-radius: 50%;
  background: rgba(255, 255, 255, 0.22);
  border: 2px solid rgba(255, 255, 255, 0.6);
  color: #ffffff;
  font-size: 22px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
}

.me-name-row {
  display: flex;
  align-items: center;
  gap: 8px;
}

.me-name {
  font-size: 17px;
  font-weight: 700;
}

.me-role {
  font-size: 12px;
  opacity: 0.88;
  margin-top: 4px;
}

.stats-grid {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 8px;
}

.stat-box {
  background: #ffffff;
  border: 1px solid #eef0f4;
  border-radius: 14px;
  padding: 12px 8px;
  text-align: center;
}

.stat-num {
  font-size: 20px;
  font-weight: 700;
  color: #1f2329;
}

.stat-num.warn {
  color: #f53f3f;
}

.stat-label {
  font-size: 11px;
  color: #8f959e;
  margin-top: 2px;
}

.menu-group-card {
  background: #ffffff;
  border: 1px solid #eef0f4;
  border-radius: 16px;
  overflow: hidden;
}

.menu-row {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: 13px 14px;
  border-bottom: 1px solid #f5f7fa;
  cursor: pointer;
  transition: background 0.15s ease;
}

.menu-row:last-child {
  border-bottom: none;
}

.menu-row:hover {
  background: #f9fafc;
}

.menu-left {
  display: flex;
  align-items: center;
  gap: 10px;
  font-size: 14px;
  font-weight: 500;
  color: #1f2329;
}

.menu-icon {
  width: 30px;
  height: 30px;
  border-radius: 9px;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: 15px;
}

.menu-icon.blue {
  background: #eef4ff;
  color: #3370ff;
}

.menu-icon.purple {
  background: #f4eeff;
  color: #722ed1;
}

.menu-icon.orange {
  background: #fff3e6;
  color: #ff7d00;
}

.menu-icon.red {
  background: #fff2f0;
  color: #f53f3f;
}

.menu-arrow {
  color: #c9cdd4;
}

.compliance-card {
  background: #ffffff;
  border: 1px solid #eef0f4;
  border-radius: 14px;
  padding: 12px 14px;
}

.comp-title {
  font-size: 12px;
  font-weight: 700;
  color: #4e5969;
  margin-bottom: 4px;
}

.comp-desc {
  font-size: 12px;
  color: #8f959e;
  line-height: 1.55;
}

/* 底部 4-Tab 导航 */
.cg-bottom-nav {
  height: 58px;
  background: rgba(255, 255, 255, 0.96);
  backdrop-filter: blur(10px);
  border-top: 1px solid #eef0f4;
  display: flex;
  justify-content: space-around;
  align-items: center;
  flex-shrink: 0;
}

.nav-tab-btn {
  flex: 1;
  height: 100%;
  border: none;
  background: transparent;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 3px;
  font-size: 11px;
  font-weight: 500;
  color: #8f959e;
  cursor: pointer;
  transition: color 0.15s ease;
}

.nav-tab-btn.active {
  color: #3370ff;
  font-weight: 600;
}

.nav-tab-icon {
  font-size: 19px;
}

.icon-badge-wrap {
  position: relative;
  display: inline-flex;
}

.nav-dot {
  position: absolute;
  top: -4px;
  right: -8px;
  min-width: 15px;
  height: 15px;
  padding: 0 4px;
  border-radius: 999px;
  background: #f53f3f;
  color: #fff;
  font-size: 10px;
  line-height: 15px;
  text-align: center;
}
</style>
