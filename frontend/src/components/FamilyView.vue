<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { MessagePlugin } from 'tdesign-vue-next'
import {
  CallIcon,
  CloseIcon,
  MicrophoneIcon,
  VideoIcon,
  SendIcon,
  AddIcon,
  NotificationIcon,
  HeartIcon,
} from 'tdesign-icons-vue-next'
import { companionApi, type ElderState } from '../api/client'
import { WebRTCAudioCall } from '../utils/rtcCall'
import { getPortraitUrl, startCustomRingtone, stopCustomRingtone } from '../utils/portraits'

const props = defineProps<{
  state: ElderState
}>()

const emit = defineEmits<{
  (e: 'refresh'): void
}>()

const senderName = ref('外孙小宇')
const familyElderName = computed(() => {
  const id = props.state.elder.id
  if (id === 'elder_zhang') return '外婆'
  if (id === 'elder_li') return '爷爷'
  if (id === 'elder_wang') return '奶奶'
  return props.state.elder.name
})
const messageText = ref('')
const sendingMsg = ref(false)

const remTitle = ref('')
const remTime = ref('16:00')
const addingRem = ref(false)

const report = ref<any>(null)

let rtcCall: WebRTCAudioCall | null = null
const callSeconds = ref(0)
const muted = ref(false)
const videoOn = ref(false)
const remoteVideoUrl = ref<string | null>(null)
const localVideoRef = ref<HTMLVideoElement | null>(null)
let callTimer: number | null = null

const formattedTime = computed(() => {
  const m = String(Math.floor(callSeconds.value / 60)).padStart(2, '0')
  const s = String(callSeconds.value % 60).padStart(2, '0')
  return `${m}:${s}`
})

function startTimer() {
  if (callTimer) return
  callSeconds.value = 0
  callTimer = window.setInterval(() => {
    callSeconds.value += 1
  }, 1000)
}

function stopTimer() {
  if (callTimer) {
    window.clearInterval(callTimer)
    callTimer = null
  }
  callSeconds.value = 0
  muted.value = false
  videoOn.value = false
  remoteVideoUrl.value = null
}

function initRtc() {
  rtcCall?.closeSignaling()
  rtcCall = new WebRTCAudioCall(
    props.state.elder.id,
    'caregiver',
    () => {
      stopTimer()
      emit('refresh')
      MessagePlugin.info('对方已挂断通话')
    },
    () => startTimer(),
    (url) => {
      remoteVideoUrl.value = url
    },
  )
  rtcCall.connectSignaling()
}

async function loadReport() {
  try {
    report.value = await companionApi.getFamilyReport(props.state.elder.id)
  } catch {
    // ignore
  }
}

onMounted(() => {
  initRtc()
  loadReport()
})
watch(() => props.state.elder.id, () => {
  initRtc()
  loadReport()
})
watch(() => props.state.live_state?.call_status, (st) => {
  if (st === 'in_call_family') {
    stopCustomRingtone()
    startTimer()
  } else if (st === 'calling_family') {
    startCustomRingtone()
  } else if (st === 'idle') {
    stopCustomRingtone()
    stopTimer()
  }
})
onUnmounted(() => {
  stopTimer()
  rtcCall?.closeSignaling()
})

async function callElderAsFamily() {
  try {
    await companionApi.startCallElder(props.state.elder.id, senderName.value)
    await rtcCall?.startCallAsCaller()
    emit('refresh')
    MessagePlugin.success(`正在呼叫 ${props.state.elder.name}…`)
  } catch {
    MessagePlugin.error('呼叫失败')
  }
}

async function answerFamilyCall() {
  stopCustomRingtone()
  try {
    await companionApi.answerCall(props.state.elder.id)
    await rtcCall?.answerCallAsCallee()
    startTimer()
    emit('refresh')
  } catch {
    MessagePlugin.error('接听失败')
  }
}

async function hangupFamilyCall() {
  rtcCall?.hangup()
  await companionApi.hangupCall(props.state.elder.id)
  stopTimer()
  emit('refresh')
}

async function toggleVideo() {
  if (videoOn.value) {
    rtcCall?.stopVideo()
    videoOn.value = false
  } else {
    videoOn.value = true
    const ok = await rtcCall?.startVideo(localVideoRef.value)
    if (!ok) {
      videoOn.value = false
      MessagePlugin.warning('无法开启摄像头')
    }
  }
}

async function sendFamilyMessage() {
  const txt = messageText.value.trim()
  if (!txt || sendingMsg.value) return
  sendingMsg.value = true
  try {
    await companionApi.familySendMessage(props.state.elder.id, txt, senderName.value)
    messageText.value = ''
    emit('refresh')
    MessagePlugin.success(`已发送亲情留言，${props.state.elder.name}端将自动播报`)
  } catch {
    MessagePlugin.error('发送失败')
  } finally {
    sendingMsg.value = false
  }
}

async function addFamilyReminder() {
  const title = remTitle.value.trim()
  if (!title || addingRem.value) return
  addingRem.value = true
  try {
    await companionApi.addReminder({
      elder_id: props.state.elder.id,
      title: `【家属提醒】${title}`,
      time_str: remTime.value || '16:00',
      category: 'life',
      requires_human_confirm: false,
    })
    remTitle.value = ''
    emit('refresh')
    MessagePlugin.success('已为老人设置提醒')
  } catch {
    MessagePlugin.error('添加失败')
  } finally {
    addingRem.value = false
  }
}
</script>

<template>
  <div class="family-app">
    <!-- 全屏音视频通话覆盖层 -->
    <div v-if="['calling_family', 'ringing_elder_family', 'in_call_family'].includes(state.live_state?.call_status || '')" class="phone-call-overlay">
      <img v-if="remoteVideoUrl" :src="remoteVideoUrl" class="remote-video-bg" alt="老人视频" />
      <video v-show="videoOn" ref="localVideoRef" autoplay muted playsinline class="local-pip-video"></video>

      <div class="call-top-badge">
        {{ state.live_state?.call_status === 'ringing_elder_family' ? `正在呼叫${familyElderName}` : state.live_state?.call_status === 'calling_family' ? `${familyElderName}来电` : `亲情通话中 ${formattedTime}` }}
      </div>

      <div v-if="!remoteVideoUrl" class="call-center-profile">
        <img
          v-if="getPortraitUrl(state.elder.id)"
          :src="getPortraitUrl(state.elder.id)!"
          class="call-big-avatar"
          style="object-fit: cover;"
        />
        <div v-else class="call-big-avatar">{{ state.elder.avatar_text }}</div>
        <div class="call-peer-name">{{ familyElderName }}</div>
        <div class="call-peer-status">{{ state.live_state?.call_status === 'ringing_elder_family' ? `等待${familyElderName}接听…` : state.live_state?.call_status === 'calling_family' ? '邀请您亲情通话…' : formattedTime }}</div>
      </div>
      <div v-else></div>

      <div class="call-bottom-actions">
        <template v-if="state.live_state?.call_status === 'calling_family'">
          <button class="call-circle-btn reject" @click="hangupFamilyCall">
            <CloseIcon />
            <span>挂断</span>
          </button>
          <button class="call-circle-btn accept" @click="answerFamilyCall">
            <CallIcon />
            <span>接听</span>
          </button>
        </template>
        <template v-else>
          <button class="call-circle-btn util" :class="{ muted }" @click="() => { muted = !muted; rtcCall?.setMuted(muted) }">
            <MicrophoneIcon />
            <span>{{ muted ? '已静音' : '静音' }}</span>
          </button>
          <button class="call-circle-btn reject" @click="hangupFamilyCall">
            <CloseIcon />
            <span>挂断</span>
          </button>
          <button class="call-circle-btn util" :class="{ muted: videoOn }" @click="toggleVideo">
            <VideoIcon />
            <span>{{ videoOn ? '关摄像头' : '开摄像头' }}</span>
          </button>
        </template>
      </div>
    </div>

    <div class="family-scroll">
      <!-- 顶部亲情卡片 & 在线呼叫 -->
      <div class="family-hero">
        <div class="hero-row">
          <div class="f-avatar-wrap">
            <img
              v-if="getPortraitUrl(state.elder.id)"
              :src="getPortraitUrl(state.elder.id)!"
              class="f-avatar-img"
              alt="长辈头像"
            />
            <div v-else class="f-avatar">{{ state.elder.avatar_text }}</div>
            <span class="f-online-dot"></span>
          </div>
          <div class="hero-info">
            <div class="hero-name-row">
              <span class="f-name">{{ familyElderName }}（{{ state.elder.name }}）</span>
              <span class="f-age-pill">{{ state.elder.age }}岁</span>
            </div>
            <div class="f-room">
              <span class="f-status-tag">● 状态良好</span>
              <span>{{ state.elder.room }}</span>
            </div>
          </div>
        </div>
        <button class="family-call-btn" @click="callElderAsFamily">
          <CallIcon />
          <span>在线给{{ familyElderName }}打音视频电话</span>
        </button>
      </div>

      <!-- 给老人说些话 -->
      <div class="f-card">
        <div class="f-card-header">
          <div class="f-card-title">
            <span class="f-icon-badge orange"><HeartIcon /></span>
            <span>给{{ familyElderName }}说些话</span>
          </div>
          <span class="f-card-sub">自动语音播报</span>
        </div>
        <div class="f-sender-bar">
          <span class="f-sender-label">我的称呼</span>
          <t-input v-model="senderName" size="small" borderless placeholder="外孙小宇" class="f-sender-input" />
        </div>
        <div class="f-input-row">
          <t-input
            v-model="messageText"
            placeholder="例如：外婆，这周末我来看您，天凉记得添衣"
            @enter="sendFamilyMessage"
          />
          <t-button theme="primary" :loading="sendingMsg" class="f-send-btn" @click="sendFamilyMessage">
            <template #icon><SendIcon /></template>
            发送
          </t-button>
        </div>
      </div>

      <!-- 为老人设置提醒 -->
      <div class="f-card">
        <div class="f-card-header">
          <div class="f-card-title">
            <span class="f-icon-badge blue"><NotificationIcon /></span>
            <span>为{{ familyElderName }}设置生活提醒</span>
          </div>
          <span class="f-card-sub">到点自动提醒</span>
        </div>
        <div class="f-rem-row">
          <t-input v-model="remTime" style="width: 84px; flex-shrink: 0" placeholder="16:00" />
          <t-input v-model="remTitle" placeholder="例如：下午晒晒太阳、喝红枣茶" @enter="addFamilyReminder" />
          <t-button theme="warning" :loading="addingRem" class="f-add-btn" @click="addFamilyReminder">
            <template #icon><AddIcon /></template>
            添加
          </t-button>
        </div>
      </div>

      <!-- 今日脱敏关怀日报 -->
      <div v-if="report" class="f-card">
        <div class="f-card-header">
          <div class="f-card-title">
            <span class="f-icon-badge green">✨</span>
            <span>今日关怀日报</span>
          </div>
          <span class="f-card-sub">隐私脱敏</span>
        </div>
        <div class="f-report-text">{{ report.mood_summary }}</div>
        <div class="f-tags">
          <span v-for="(h, i) in report.highlights" :key="i" class="f-tag-pill">
            {{ h }}
          </span>
        </div>
        <div class="f-notice">
          <span class="f-notice-dot"></span>
          <span>{{ report.pending_notice }}</span>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.family-app {
  position: relative;
  height: 100%;
  background: linear-gradient(180deg, #fffaf4 0%, #f4f7fb 100%);
}

.family-scroll {
  height: 100%;
  overflow-y: auto;
  padding: 14px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.family-hero {
  background: linear-gradient(145deg, #fff7ed 0%, #ffffff 65%, #f0f9ff 100%);
  border: 1px solid rgba(249, 115, 22, 0.14);
  border-radius: 22px;
  padding: 16px;
  display: flex;
  flex-direction: column;
  gap: 14px;
  box-shadow: 0 8px 24px rgba(15, 23, 42, 0.05);
}

.hero-row {
  display: flex;
  align-items: center;
  gap: 12px;
}

.f-avatar-wrap {
  position: relative;
  flex-shrink: 0;
}

.f-avatar-img {
  width: 54px;
  height: 54px;
  border-radius: 50%;
  object-fit: cover;
  border: 2.5px solid #ffffff;
  box-shadow: 0 4px 12px rgba(249, 115, 22, 0.18);
}

.f-avatar {
  width: 54px;
  height: 54px;
  border-radius: 50%;
  background: linear-gradient(135deg, #ff9a44, #ff7d00);
  color: #fff;
  font-size: 20px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.f-online-dot {
  position: absolute;
  right: 1px;
  bottom: 2px;
  width: 12px;
  height: 12px;
  border-radius: 50%;
  background: #10b981;
  border: 2px solid #ffffff;
}

.hero-info {
  flex: 1;
  min-width: 0;
}

.hero-name-row {
  display: flex;
  align-items: center;
  gap: 8px;
}

.f-name {
  font-size: 17px;
  font-weight: 700;
  color: #1e293b;
}

.f-age-pill {
  font-size: 11px;
  font-weight: 600;
  color: #ea580c;
  background: rgba(249, 115, 22, 0.1);
  padding: 2px 8px;
  border-radius: 999px;
}

.f-room {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 12px;
  color: #64748b;
  margin-top: 4px;
}

.f-status-tag {
  color: #059669;
  font-weight: 600;
  background: rgba(16, 185, 129, 0.1);
  padding: 1px 7px;
  border-radius: 999px;
}

.family-call-btn {
  height: 46px;
  border: none;
  border-radius: 999px;
  background: linear-gradient(135deg, #10b981 0%, #059669 100%);
  color: #fff;
  font-size: 15px;
  font-weight: 600;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  cursor: pointer;
  box-shadow: 0 8px 20px rgba(16, 185, 129, 0.28);
}

.f-card {
  background: #ffffff;
  border: 1px solid rgba(15, 23, 42, 0.05);
  border-radius: 20px;
  padding: 15px;
  display: flex;
  flex-direction: column;
  gap: 10px;
  box-shadow: 0 6px 20px rgba(15, 23, 42, 0.04);
}

.f-card-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.f-card-title {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 14px;
  font-weight: 700;
  color: #1e293b;
}

.f-card-sub {
  font-size: 11px;
  color: #94a3b8;
  font-weight: 500;
}

.f-icon-badge {
  width: 24px;
  height: 24px;
  border-radius: 8px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  font-size: 13px;
}

.f-icon-badge.orange {
  background: rgba(249, 115, 22, 0.12);
  color: #f97316;
}

.f-icon-badge.blue {
  background: rgba(59, 130, 246, 0.12);
  color: #3b82f6;
}

.f-icon-badge.green {
  background: rgba(16, 185, 129, 0.12);
}

.f-sender-bar {
  display: flex;
  align-items: center;
  gap: 8px;
  background: #f8fafc;
  border: 1px solid #eef2f6;
  border-radius: 12px;
  padding: 4px 10px;
}

.f-sender-label {
  font-size: 12px;
  font-weight: 600;
  color: #64748b;
  flex-shrink: 0;
}

.f-sender-input {
  flex: 1;
}

.f-input-row,
.f-rem-row {
  display: flex;
  gap: 8px;
  align-items: center;
}

.f-card :deep(.t-input) {
  border-radius: 12px;
  background: #f8fafc;
}

.f-send-btn,
.f-add-btn {
  border-radius: 12px !important;
  flex-shrink: 0;
}

.f-report-text {
  font-size: 13px;
  color: #475569;
  line-height: 1.6;
  background: #f8fafc;
  padding: 10px 12px;
  border-radius: 12px;
}

.f-tags {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.f-tag-pill {
  font-size: 11px;
  font-weight: 500;
  color: #2563eb;
  background: #eff6ff;
  border: 1px solid rgba(37, 99, 235, 0.1);
  padding: 4px 10px;
  border-radius: 999px;
}

.f-notice {
  display: flex;
  align-items: center;
  gap: 7px;
  font-size: 12px;
  font-weight: 500;
  color: #047857;
  background: #ecfdf5;
  border: 1px solid rgba(16, 185, 129, 0.15);
  padding: 9px 12px;
  border-radius: 12px;
}

.f-notice-dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: #10b981;
  flex-shrink: 0;
}

.phone-call-overlay {
  position: absolute;
  inset: 0;
  z-index: 40;
  background: linear-gradient(180deg, #1b2436 0%, #0f141e 100%);
  color: #ffffff;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  align-items: center;
  padding: 36px 24px 44px;
  overflow: hidden;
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
  top: 16px;
  right: 14px;
  width: 96px;
  height: 132px;
  object-fit: cover;
  border-radius: 14px;
  border: 2px solid rgba(255, 255, 255, 0.7);
  z-index: 2;
  transform: scaleX(-1);
}

.call-top-badge,
.call-center-profile,
.call-bottom-actions {
  position: relative;
  z-index: 2;
}

.call-center-profile {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 12px;
}

.call-big-avatar {
  width: 96px;
  height: 96px;
  border-radius: 50%;
  background: linear-gradient(135deg, #ff9a44, #ff7d00);
  color: #fff;
  font-size: 38px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
}

.call-peer-name {
  font-size: 24px;
  font-weight: 700;
}

.call-peer-status {
  font-size: 14px;
  color: rgba(255, 255, 255, 0.75);
}

.call-bottom-actions {
  width: 100%;
  display: flex;
  justify-content: space-evenly;
}

.call-circle-btn {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
  border: none;
  background: transparent;
  color: #fff;
  font-size: 12px;
  cursor: pointer;
}

.call-circle-btn :deep(svg) {
  width: 60px;
  height: 60px;
  padding: 16px;
  border-radius: 50%;
  box-sizing: border-box;
}

.call-circle-btn.accept :deep(svg) {
  background: #10b981;
}
.call-circle-btn.reject :deep(svg) {
  background: #f53f3f;
}

.call-circle-btn.util :deep(svg) {
  background: rgba(255, 255, 255, 0.18);
}

.call-circle-btn.util.muted :deep(svg) {
  background: #fff;
  color: #1f2329;
}
</style>
