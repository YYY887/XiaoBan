<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue'
import { MessagePlugin } from 'tdesign-vue-next'
import {
  MicrophoneIcon,
  SoundIcon,
  NotificationIcon,
  HeartIcon,
  ArrowUpIcon,
  ChatIcon,
  ErrorCircleIcon,
  CallIcon,
  CloseIcon,
  SettingIcon,
} from 'tdesign-icons-vue-next'
import { companionApi, type ChatMessage, type ElderState } from '../api/client'
import { WebRTCAudioCall } from '../utils/rtcCall'
import { WavVadRecorder } from '../utils/wavRecorder'
import { getPortraitUrl, startCustomRingtone, stopCustomRingtone } from '../utils/portraits'

const props = defineProps<{
  state: ElderState
  autoPlayVoice: boolean
}>()

const emit = defineEmits<{
  (e: 'refresh'): void
  (e: 'update:autoPlayVoice', val: boolean): void
}>()

const showElderSettings = ref(false)
const micDevices = ref<{ deviceId: string; label: string }[]>([])
const elderPrefs = ref({
  fontSize: Number(localStorage.getItem('elder_font_size') || 18),
  speechRate: Number(localStorage.getItem('elder_speech_rate') || 0.85),
  vadTimeout: Number(localStorage.getItem('elder_vad_timeout') || 2000),
  proactiveMinutes: Number(localStorage.getItem('elder_proactive_minutes') || 0),
  micDeviceId: localStorage.getItem('elder_mic_device_id') || '',
})

async function openElderSettings() {
  showElderSettings.value = true
  try {
    // 若浏览器尚未授权麦克风，先请求一次权限以获取真实设备名称
    const tempStream = await navigator.mediaDevices.getUserMedia({ audio: true })
    tempStream.getTracks().forEach((t) => t.stop())
    const devices = await navigator.mediaDevices.enumerateDevices()
    micDevices.value = devices
      .filter((d) => d.kind === 'audioinput')
      .map((d, idx) => ({
        deviceId: d.deviceId,
        label: d.label || `麦克风 ${idx + 1}`,
      }))
  } catch {
    micDevices.value = []
  }
}

function saveElderPrefs() {
  localStorage.setItem('elder_font_size', String(elderPrefs.value.fontSize))
  localStorage.setItem('elder_speech_rate', String(elderPrefs.value.speechRate))
  localStorage.setItem('elder_vad_timeout', String(elderPrefs.value.vadTimeout))
  localStorage.setItem('elder_proactive_minutes', String(elderPrefs.value.proactiveMinutes))
  localStorage.setItem('elder_mic_device_id', elderPrefs.value.micDeviceId)
  showElderSettings.value = false
  MessagePlugin.success('适老偏好与麦克风设置已保存')
}

const voiceMode = ref(true)
const careCallSeconds = ref(0)
const careMuted = ref(false)
const micLevel = ref(0)
const waveWeights = [0.45, 0.72, 0.9, 0.65, 1.0, 0.85, 0.55, 0.95, 0.78, 0.6, 0.92, 0.7, 0.5, 0.88, 0.64, 0.42]

function barHeight(idx: number) {
  const base = 5
  const jitter = ((idx % 3) + 1) * 0.08
  const dynamic = Math.max(0, micLevel.value) * (waveWeights[idx] + jitter) * 0.28
  return `${Math.min(28, Math.round(base + dynamic))}px`
}
const inputText = ref('')
const sending = ref(false)
const recording = ref(false)
const speaking = ref(false)
const interimText = ref('')
const chatStreamRef = ref<HTMLElement | null>(null)
const currentAudio = ref<HTMLAudioElement | null>(null)

const wavRecorder = new WavVadRecorder()
const playedMsgIds = new Set<string>()
let initializedElderId = ''

const pendingReminders = computed(() =>
  props.state.reminders.filter((r) => r.status === 'pending' || r.status === 'notified'),
)

const latestAgentMsg = computed(() => {
  const agents = props.state.messages.filter((m) => m.role === 'agent')
  return agents.length > 0 ? agents[agents.length - 1] : null
})

const latestElderMsg = computed(() => {
  const elders = props.state.messages.filter((m) => m.role === 'elder')
  return elders.length > 0 ? elders[elders.length - 1] : null
})

const formattedCareCallTime = computed(() => {
  const m = String(Math.floor(careCallSeconds.value / 60)).padStart(2, '0')
  const s = String(careCallSeconds.value % 60).padStart(2, '0')
  return `${m}:${s}`
})

function scrollToBottom() {
  nextTick(() => {
    if (chatStreamRef.value) {
      chatStreamRef.value.scrollTop = chatStreamRef.value.scrollHeight
    }
  })
}

watch(
  () => props.state.messages.length,
  () => scrollToBottom(),
)

// 初始化或切换老人时，记录已有消息 ID 避免重复播报历史记录；此后任何护工推送/新增的 AI 消息到达时直接自动语音播报
let musicAudioEl: HTMLAudioElement | null = null
const isPlayingMusic = ref(false)
const isMusicPaused = ref(false)
const musicCurrentTime = ref(0)
const musicDuration = ref(0)
let lastMusicAt = ''
const visionFileRef = ref<HTMLInputElement | null>(null)
const showCallDrawer = ref(false)

function fmtMusicTime(sec: number): string {
  const s = Math.max(0, Math.floor(sec))
  return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`
}

function pauseElderMusicForSpeech() {
  if (musicAudioEl && isPlayingMusic.value && !isMusicPaused.value) {
    musicAudioEl.pause()
    isMusicPaused.value = true
  }
}

function toggleMusicPlayPause() {
  if (!musicAudioEl) return
  if (isMusicPaused.value) {
    musicAudioEl.play().catch(() => {})
    isMusicPaused.value = false
  } else {
    musicAudioEl.pause()
    isMusicPaused.value = true
  }
}

function seekMusic(deltaSeconds: number) {
  if (!musicAudioEl) return
  musicAudioEl.currentTime = Math.max(0, musicAudioEl.currentTime + deltaSeconds)
  musicCurrentTime.value = musicAudioEl.currentTime
}

function stopElderMusic() {
  if (musicAudioEl) {
    musicAudioEl.pause()
    musicAudioEl = null
  }
  isPlayingMusic.value = false
  isMusicPaused.value = false
  musicCurrentTime.value = 0
  musicDuration.value = 0
}

async function handleVisionFileChange(ev: Event) {
  const input = ev.target as HTMLInputElement
  const file = input.files?.[0]
  input.value = ''
  if (!file || sending.value) return
  sending.value = true
  interimText.value = '小伴正在帮您看照片识图…'
  try {
    const res = await companionApi.elderVision(props.state.elder.id, file)
    if (res?.message?.id) playedMsgIds.add(res.message.id)
    emit('refresh')
    if (res?.call_caregiver || res?.call_family) {
      await rtcCall?.startCallAsCaller()
    } else if (props.autoPlayVoice && res?.message) {
      playMessageAudio(res.message)
    }
  } catch {
    MessagePlugin.error('识图失败，请重试')
  } finally {
    sending.value = false
    interimText.value = ''
  }
}

async function handleStopMusicClick() {
  stopElderMusic()
  try {
    await companionApi.stopElderMusic(props.state.elder.id)
    emit('refresh')
  } catch {
    // ignore
  }
}

watch(
  () => [props.state.live_state?.music_updated_at, props.state.live_state?.music_url] as const,
  ([at, url]) => {
    if (url && at && at !== lastMusicAt) {
      lastMusicAt = at
      stopElderMusic()
      const a = new Audio(url)
      a.ontimeupdate = () => {
        musicCurrentTime.value = a.currentTime || 0
        musicDuration.value = Number.isFinite(a.duration) ? a.duration : 0
      }
      a.onended = () => {
        isPlayingMusic.value = false
        isMusicPaused.value = false
      }
      musicAudioEl = a
      isPlayingMusic.value = true
      isMusicPaused.value = false
      a.play().catch(() => {
        isPlayingMusic.value = false
      })
    } else if (!url && isPlayingMusic.value) {
      stopElderMusic()
    }
  },
)

watch(
  () => [props.state.elder.id, latestAgentMsg.value?.id] as const,
  ([elderId, msgId]) => {
    if (elderId !== initializedElderId) {
      initializedElderId = elderId
      props.state.messages.forEach((m) => playedMsgIds.add(m.id))
      return
    }
    if (msgId && !playedMsgIds.has(msgId)) {
      playedMsgIds.add(msgId)
      const msg = latestAgentMsg.value
      if (msg && props.autoPlayVoice) {
        playMessageAudio(msg)
      }
    }
  },
  { immediate: true },
)

let currentPlayToken = 0

function stopAllAudio() {
  currentPlayToken += 1
  if (currentAudio.value) {
    currentAudio.value.pause()
    currentAudio.value.src = ''
    currentAudio.value = null
  }
  speaking.value = false
}

async function playMessageAudio(msg: ChatMessage, onFinish?: () => void) {
  playedMsgIds.add(msg.id)
  stopAllAudio()
  const myToken = currentPlayToken

  const finishHandler = () => {
    if (myToken === currentPlayToken) {
      speaking.value = false
    }
    onFinish?.()
  }

  let audioUrl = msg.audio_url
  if (!audioUrl) {
    try {
      const ttsRes = await companionApi.voiceTts(msg.content)
      if (myToken !== currentPlayToken) return
      if (ttsRes?.ok && ttsRes.audio_url) {
        audioUrl = ttsRes.audio_url
        msg.audio_url = audioUrl
      }
    } catch {
      // ignore
    }
  }

  if (myToken !== currentPlayToken) return

  if (!audioUrl) {
    MessagePlugin.warning('语音合成暂不可用，请检查后端语音服务')
    onFinish?.()
    return
  }

  const audio = new Audio(audioUrl)
  currentAudio.value = audio
  speaking.value = true
  audio.onended = finishHandler
  audio.onerror = () => {
    if (myToken === currentPlayToken) speaking.value = false
    MessagePlugin.warning('音频播放失败，请点击「再听一遍」重试')
    onFinish?.()
  }
  audio.play().catch(() => {
    if (myToken === currentPlayToken) speaking.value = false
    MessagePlugin.info('请点击「再听一遍」收听小伴语音')
    onFinish?.()
  })
}

async function sendMessage(text?: string) {
  const content = (text ?? inputText.value).trim()
  if (!content || sending.value) return

  sending.value = true
  lastInteractionAt = Date.now()
  if (!text) inputText.value = ''
  interimText.value = ''

  try {
    const res = await companionApi.elderChat(props.state.elder.id, content, true)
    if (res?.message?.id) playedMsgIds.add(res.message.id)
    emit('refresh')

    if (res?.safety_triggered) {
      MessagePlugin.warning({
        content: '已触发医疗红线：已通知护理员人工确认',
        duration: 3500,
      })
    } else if (res?.memory_updated) {
      MessagePlugin.success({
        content: '小伴已记住并更新您的信息',
        duration: 2000,
      })
    }

    if (res?.call_caregiver || res?.call_family) {
      await rtcCall?.startCallAsCaller()
    } else if (props.autoPlayVoice && res?.message) {
      playMessageAudio(res.message)
    }
    if (res?.open_camera) {
      visionFileRef.value?.click()
    }
  } catch {
    MessagePlugin.error('发送失败，请检查后端服务')
  } finally {
    sending.value = false
  }
}

async function triggerProactive(type: 'idle' | 'schedule') {
  if (sending.value) return
  sending.value = true
  try {
    const res = await companionApi.elderProactive(props.state.elder.id, type)
    if (res?.message?.id) playedMsgIds.add(res.message.id)
    emit('refresh')
    if (res?.call_caregiver || res?.call_family) {
      await rtcCall?.startCallAsCaller()
    } else if (props.autoPlayVoice && res?.message) {
      playMessageAudio(res.message)
    }
    if (res?.open_camera) {
      visionFileRef.value?.click()
    }
  } catch {
    MessagePlugin.error('主动关怀触发失败')
  } finally {
    sending.value = false
  }
}

async function handleRecordedWav(blob: Blob) {
  recording.value = false
  sending.value = true
  interimText.value = '正在识别您说的话…'
  try {
    const asrRes = await companionApi.voiceAsr(blob)
    if (asrRes?.ok && asrRes.text) {
      sending.value = false
      await sendMessage(asrRes.text)
    } else {
      sending.value = false
      interimText.value = ''
      MessagePlugin.warning(asrRes?.message || '未识别到清晰语音，请再试一次')
    }
  } catch {
    sending.value = false
    interimText.value = ''
    MessagePlugin.error('语音识别请求失败')
  }
}

let pressStartedAt = 0

function startHoldToSpeak() {
  if (recording.value || sending.value) return
  stopAllAudio()
  pauseElderMusicForSpeech()
  pressStartedAt = Date.now()
  recording.value = true
  micLevel.value = 0
  interimText.value = '正在录音，松开即发送…'
  wavRecorder.start(
    60000, // 按住说话模式不依赖自动静音断句，由松手立即触发
    (wavBlob) => {
      micLevel.value = 0
      handleRecordedWav(wavBlob)
    },
    (errMsg) => {
      recording.value = false
      micLevel.value = 0
      interimText.value = ''
      MessagePlugin.warning(errMsg)
    },
    (_hasSpoken, rms) => {
      micLevel.value = Math.min(100, Math.round(rms * 1500))
    },
    elderPrefs.value.micDeviceId || undefined,
  )
}

function releaseHoldToSpeak() {
  if (!recording.value) return
  const heldMs = Date.now() - pressStartedAt
  const blob = wavRecorder.stop(heldMs >= 350)
  recording.value = false
  micLevel.value = 0
  if (heldMs < 350) {
    interimText.value = ''
    MessagePlugin.info('按住按钮不放再说话，说完松手就行')
    return
  }
  if (blob) {
    handleRecordedWav(blob)
  }
}

function intentLabel(intent: string) {
  const map: Record<string, string> = {
    proactive_care: '主动关怀',
    memory_correct: '已更正记忆',
    memory_create: '已记住偏好',
    memory_recall: '记忆回忆',
    life_request: '已转告护理员',
    high_risk_medical: '安全拦截 · 需确认',
  }
  return map[intent] || ''
}

let rtcCall: WebRTCAudioCall | null = null
let schedulerTimer: number | null = null
let careCallTimer: number | null = null
let lastInteractionAt = Date.now()
const triggeredReminderIds = new Set<string>()

function initElderRtc() {
  rtcCall?.closeSignaling()
  rtcCall = new WebRTCAudioCall(
    props.state.elder.id,
    'elder',
    () => {
      stopCareCallTimer()
      emit('refresh')
      MessagePlugin.info('护理员已挂断通话')
    },
    () => {
      startCareCallTimer()
    },
  )
  rtcCall.connectSignaling()
}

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
}

watch(
  () => props.state.live_state?.call_status,
  (st) => {
    if (st === 'ringing_elder' || st === 'ringing_elder_family') {
      startCustomRingtone()
    } else {
      stopCustomRingtone()
    }
  },
)

function toggleCareMute() {
  careMuted.value = !careMuted.value
  rtcCall?.setMuted(careMuted.value)
}

function reportRealLocation() {
  if (!('geolocation' in navigator)) return
  navigator.geolocation.getCurrentPosition(
    (pos) => {
      const lat = pos.coords.latitude.toFixed(4)
      const lng = pos.coords.longitude.toFixed(4)
      companionApi.reportLocation(
        props.state.elder.id,
        `${props.state.elder.room}（实时定位 ${lat}, ${lng}）`,
      )
    },
    () => {
      // 用户未授权 GPS 时保留室内信标定位
    },
    { timeout: 5000 },
  )
}

async function answerIncomingCall() {
  if (recording.value) wavRecorder.stop(false)
  recording.value = false
  await companionApi.answerCall(props.state.elder.id)
  await rtcCall?.answerCallAsCallee()
  startCareCallTimer()
  emit('refresh')
}

async function hangupIncomingCall() {
  stopCareCallTimer()
  rtcCall?.hangup()
  await companionApi.hangupCall(props.state.elder.id)
  emit('refresh')
}

onMounted(() => {
  initElderRtc()
  reportRealLocation()
  schedulerTimer = window.setInterval(() => {
    // 1. 真实到点提醒检查 (HH:MM)
    const now = new Date()
    const hhmm = `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`
    const dueRem = props.state.reminders.find(
      (r) => r.status === 'pending' && r.time_str.includes(hhmm) && !triggeredReminderIds.has(r.id),
    )
    if (dueRem && !sending.value && !speaking.value) {
      triggeredReminderIds.add(dueRem.id)
      triggerProactive('schedule')
      return
    }

    // 2. 真实闲时主动关怀（按用户设置分钟数触发）
    if (
      elderPrefs.value.proactiveMinutes > 0 &&
      !recording.value &&
      !sending.value &&
      !speaking.value &&
      Date.now() - lastInteractionAt >= elderPrefs.value.proactiveMinutes * 60_000
    ) {
      lastInteractionAt = Date.now()
      triggerProactive('idle')
    }
  }, 15000)
})

watch(() => props.state.elder.id, () => {
  initElderRtc()
  reportRealLocation()
})

onUnmounted(() => {
  wavRecorder.stop(false)
  stopAllAudio()
  stopCareCallTimer()
  rtcCall?.closeSignaling()
  if (schedulerTimer) window.clearInterval(schedulerTimer)
})
</script>

<template>
  <div class="voice-first-app">
    <!-- 手机全屏来电 / 通话界面（护工呼叫老人） -->
    <div v-if="state.live_state?.call_status !== 'idle'" class="phone-call-overlay">
      <div class="call-top-badge">
        {{ (state.live_state?.call_status === 'ringing_elder' || state.live_state?.call_status === 'ringing_elder_family') ? '来电响铃' : '正在语音通话' }}
      </div>
      <div class="call-center-profile">
        <div class="call-avatar-halo" :class="{ ringing: state.live_state?.call_status === 'ringing_elder' || state.live_state?.call_status === 'ringing_elder_family' }">
          <img
            :src="getPortraitUrl((state.live_state?.call_status === 'calling_family' || state.live_state?.call_status === 'ringing_elder_family' || state.live_state?.call_status === 'in_call_family') ? 'family' : 'caregiver')!"
            class="call-big-avatar"
            style="object-fit: cover;"
          />
        </div>
        <div class="call-peer-name">{{ state.live_state?.caller_name || '小李护理员' }}</div>
        <div class="call-peer-status">
          {{ (state.live_state?.call_status === 'ringing_elder' || state.live_state?.call_status === 'ringing_elder_family') ? '邀请您进行语音通话…' : `通话中 ${formattedCareCallTime}` }}
        </div>
      </div>

      <div class="call-bottom-actions">
        <template v-if="state.live_state?.call_status === 'ringing_elder' || state.live_state?.call_status === 'ringing_elder_family'">
          <button class="call-circle-btn reject" @click="hangupIncomingCall">
            <CloseIcon />
            <span>挂断</span>
          </button>
          <button class="call-circle-btn accept" @click="answerIncomingCall">
            <CallIcon />
            <span>接听</span>
          </button>
        </template>
        <template v-else>
          <button class="call-circle-btn util" :class="{ muted: careMuted }" @click="toggleCareMute">
            <MicrophoneIcon />
            <span>{{ careMuted ? '已静音' : '静音' }}</span>
          </button>
          <button class="call-circle-btn reject" @click="hangupIncomingCall">
            <CloseIcon />
            <span>挂断</span>
          </button>
        </template>
      </div>
    </div>

    <!-- 顶部悬浮身份胶囊与视图切换 -->
    <div class="v-top-bar">
      <div class="v-elder-pill">
        <span class="v-avatar">{{ state.elder.avatar_text }}</span>
        <span>{{ state.elder.name }} · {{ state.elder.room }}</span>
      </div>
      <div style="display: flex; gap: 6px; align-items: center">
        <input ref="visionFileRef" type="file" accept="image/*" capture="environment" style="display: none" @change="handleVisionFileChange" />
        <button class="v-mode-toggle" title="拍照识图" @click="visionFileRef?.click()">
          <span>📷 识图</span>
        </button>
        <button class="v-mode-toggle" title="打电话" @click="showCallDrawer = true">
          <CallIcon />
        </button>
        <button class="v-mode-toggle" @click="openElderSettings">
          <SettingIcon />
          <span>设置</span>
        </button>
        <button class="v-mode-toggle" @click="voiceMode = !voiceMode">
          <ChatIcon />
          <span>{{ voiceMode ? '对话记录' : '返回通话' }}</span>
        </button>
      </div>
    </div>

    <!-- 模式 A：实时电话式语音助手 -->
    <div v-if="voiceMode" class="voice-stage">
      <!-- 中央拟人化“小伴”头像与声波光环 -->
      <div class="orb-section">
        <div
          class="avatar-orb-wrap"
          :class="{ listening: recording, speaking: speaking, thinking: sending }"
          @mousedown.prevent="startHoldToSpeak"
          @mouseup="releaseHoldToSpeak"
          @mouseleave="releaseHoldToSpeak"
          @touchstart.prevent="startHoldToSpeak"
          @touchend.prevent="releaseHoldToSpeak"
          @touchcancel="releaseHoldToSpeak"
        >
          <div class="aura-ring aura-1"></div>
          <div class="aura-ring aura-2"></div>
          <div class="avatar-circle">
            <img src="/xiaoban-avatar.jpg" alt="AI 暖伴小伴" class="companion-img" />
          </div>
        </div>

        <!-- 通话状态与实时声波条 -->
        <div class="status-pill" :class="{ listening: recording, speaking: speaking }">
          <span v-if="recording || speaking" class="eq-bars">
            <i></i><i></i><i></i><i></i>
          </span>
          <span v-else class="status-dot"></span>
          <span>
            <template v-if="recording">
              我在听，松手立即发送…
            </template>
            <template v-else-if="sending">
              小伴正在想…
            </template>
            <template v-else-if="speaking">
              小伴正在轻声播报…
            </template>
            <template v-else>
              按住下方按钮跟小伴说话，松开即发送
            </template>
          </span>
        </div>
      </div>

      <!-- 毛玻璃大字实时字幕卡 -->
      <div class="subtitle-card">
        <div v-if="recording" class="live-mic-bar-wrap">
          <div class="live-mic-header">
            <div class="live-user-speech">
              {{ interimText || '正在录音，松开即发送…' }}
            </div>
            <span class="mic-db-tag" :class="{ active: micLevel > 8 }">
              {{ micLevel > 8 ? '收音正常' : '请说话' }}
            </span>
          </div>

          <!-- 随实时音量闪动填充的 16 段声波柱 -->
          <div class="live-wave-bars">
            <span
              v-for="(_, idx) in waveWeights"
              :key="idx"
              class="wave-bar"
              :class="{ lit: micLevel > (idx % 4) * 8 + 4 }"
              :style="{ height: barHeight(idx) }"
            ></span>
          </div>

          <!-- 实时音量进度填充条 -->
          <div class="mic-meter-track">
            <div class="mic-meter-fill" :style="{ width: Math.max(4, micLevel) + '%' }"></div>
          </div>
        </div>
        <div v-else-if="latestElderMsg && sending" class="live-user-speech">
          您刚才说：「{{ latestElderMsg.content }}」
        </div>

        <div v-if="isPlayingMusic && state.live_state?.music_title" class="live-user-speech" style="display:flex;flex-direction:column;gap:6px;padding:10px 14px;">
          <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;">
            <span style="font-weight:700;">🎵 《{{ state.live_state.music_title }}》</span>
            <span style="font-size:11px;opacity:.75;">{{ fmtMusicTime(musicCurrentTime) }} / {{ fmtMusicTime(musicDuration) }}</span>
          </div>
          <div style="display:flex;align-items:center;justify-content:center;gap:14px;">
            <button class="v-replay-mini" @click="seekMusic(-15)">⏪ 15s</button>
            <button class="v-replay-mini" style="font-weight:700;" @click="toggleMusicPlayPause">{{ isMusicPaused ? '▶ 继续' : '⏸ 暂停' }}</button>
            <button class="v-replay-mini" @click="seekMusic(15)">15s ⏩</button>
            <button class="v-replay-mini" style="color:#ef4444;" @click="handleStopMusicClick">停止</button>
          </div>
        </div>

        <div v-if="latestAgentMsg" class="agent-subtitle-wrap">
          <div class="subtitle-meta">
            <t-tag
              v-if="intentLabel(latestAgentMsg.intent)"
              :theme="latestAgentMsg.safety_triggered ? 'danger' : 'primary'"
              variant="light"
              size="small"
              shape="round"
            >
              {{ intentLabel(latestAgentMsg.intent) }}
            </t-tag>
            <span v-else class="meta-placeholder">小伴回应</span>

            <button class="v-replay-mini" @click="playMessageAudio(latestAgentMsg)">
              <SoundIcon />
              <span>再听一遍</span>
            </button>
          </div>

          <div class="subtitle-text" :style="{ fontSize: elderPrefs.fontSize + 'px' }">{{ latestAgentMsg.content }}</div>

          <div v-if="latestAgentMsg.safety_triggered" class="v-safety-tip">
            <ErrorCircleIcon style="color: #f53f3f; flex-shrink: 0" />
            <span>已通知护理员当面确认，请勿自行调药</span>
          </div>
        </div>
      </div>

      <!-- 底部触控区 -->
      <div class="voice-bottom-controls">
        <div class="v-quick-row">
          <button class="v-action-pill" :disabled="sending" @click="triggerProactive('idle')">
            <HeartIcon style="color: #ff7d00" />
            <span>主动聊两句</span>
          </button>
          <button class="v-action-pill" :disabled="sending" @click="triggerProactive('schedule')">
            <NotificationIcon style="color: #3370ff" />
            <span>播报提醒 ({{ pendingReminders.length }})</span>
          </button>
        </div>

        <button
          class="huge-voice-btn"
          :class="{ active: recording }"
          @mousedown.prevent="startHoldToSpeak"
          @mouseup="releaseHoldToSpeak"
          @mouseleave="releaseHoldToSpeak"
          @touchstart.prevent="startHoldToSpeak"
          @touchend.prevent="releaseHoldToSpeak"
          @touchcancel="releaseHoldToSpeak"
        >
          <MicrophoneIcon class="huge-mic-icon" />
          <span>{{ recording ? '正在听… 松开发送' : '按住说话' }}</span>
        </button>
      </div>
    </div>

    <!-- 模式 B：文字与历史记录视图 -->
    <div v-else class="text-chat-stage">
      <div ref="chatStreamRef" class="m-chat-stream">
        <div v-for="msg in state.messages" :key="msg.id" class="m-msg-wrap">
          <div v-if="msg.role === 'elder'" class="m-elder-row">
            <div class="m-elder-bubble">{{ msg.content }}</div>
          </div>
          <div v-else class="m-agent-row">
            <img src="/xiaoban-avatar.jpg" alt="小伴" class="m-agent-avatar-img" />
            <div class="m-agent-body">
              <div class="m-agent-meta">
                <span class="m-agent-name">小伴</span>
                <t-tag
                  v-if="intentLabel(msg.intent)"
                  :theme="msg.safety_triggered ? 'danger' : 'primary'"
                  variant="light"
                  size="small"
                  shape="round"
                >
                  {{ intentLabel(msg.intent) }}
                </t-tag>
              </div>
              <div class="m-agent-text">{{ msg.content }}</div>
              <div class="m-agent-tools">
                <button class="m-replay-btn" @click="playMessageAudio(msg)">
                  <SoundIcon />
                  <span>慢速重听</span>
                </button>
              </div>
            </div>
          </div>
        </div>
      </div>

      <div class="m-bottom-dock">
        <div class="m-input-pill">
          <button
            class="m-mic-circle"
            :class="{ active: recording }"
            @mousedown.prevent="startHoldToSpeak"
            @mouseup="releaseHoldToSpeak"
            @mouseleave="releaseHoldToSpeak"
            @touchstart.prevent="startHoldToSpeak"
            @touchend.prevent="releaseHoldToSpeak"
          >
            <MicrophoneIcon />
          </button>
          <input
            v-model="inputText"
            type="text"
            class="m-text-input"
            placeholder="输入想说的话…"
            @keyup.enter="() => sendMessage()"
          />
          <button
            class="m-send-circle"
            :class="{ ready: inputText.trim().length > 0 && !sending }"
            :disabled="!inputText.trim() || sending"
            @click="() => sendMessage()"
          >
            <ArrowUpIcon v-if="!sending" />
            <t-loading v-else size="small" />
          </button>
        </div>
      </div>
    </div>
  </div>

  <!-- 老人端适老设置弹窗 -->
  <t-dialog v-model:visible="showElderSettings" header="老人端 · 适老化与麦克风设置" width="380px" @confirm="saveElderPrefs">
    <t-form label-align="top">
      <t-form-item label="选择麦克风设备（若识别不到请切换真实麦克风）">
        <t-select v-model="elderPrefs.micDeviceId" placeholder="系统默认麦克风">
          <t-option value="" label="系统默认麦克风" />
          <t-option
            v-for="m in micDevices"
            :key="m.deviceId"
            :value="m.deviceId"
            :label="m.label"
          />
        </t-select>
      </t-form-item>
      <t-form-item label="自动语音播报">
        <t-switch :value="autoPlayVoice" @change="(v: any) => emit('update:autoPlayVoice', Boolean(v))" />
      </t-form-item>
      <t-form-item label="字幕字号大小">
        <t-radio-group v-model="elderPrefs.fontSize" variant="default-filled" size="small">
          <t-radio-button :value="17">标准</t-radio-button>
          <t-radio-button :value="20">大字</t-radio-button>
          <t-radio-button :value="24">特大字</t-radio-button>
        </t-radio-group>
      </t-form-item>
      <t-form-item label="播报语速">
        <t-radio-group v-model="elderPrefs.speechRate" variant="default-filled" size="small">
          <t-radio-button :value="0.75">很慢</t-radio-button>
          <t-radio-button :value="0.85">适老慢速</t-radio-button>
          <t-radio-button :value="1.0">正常</t-radio-button>
        </t-radio-group>
      </t-form-item>
      <t-form-item label="说话停顿等待时长（防止抢答）">
        <t-radio-group v-model="elderPrefs.vadTimeout" variant="default-filled" size="small">
          <t-radio-button :value="1500">1.5秒</t-radio-button>
          <t-radio-button :value="2000">2.0秒(推荐)</t-radio-button>
          <t-radio-button :value="3000">3.0秒</t-radio-button>
        </t-radio-group>
      </t-form-item>
      <t-form-item label="定时主动关怀间隔">
        <t-radio-group v-model="elderPrefs.proactiveMinutes" variant="default-filled" size="small">
          <t-radio-button :value="0">手动</t-radio-button>
          <t-radio-button :value="1">每1分钟</t-radio-button>
          <t-radio-button :value="5">每5分钟</t-radio-button>
        </t-radio-group>
      </t-form-item>
    </t-form>
  </t-dialog>

  <!-- 呼叫对象选择抽屉（真实头像卡片） -->
  <t-dialog v-model:visible="showCallDrawer" header="您想给谁打电话？" width="360px" :footer="false">
    <div style="display:flex;gap:12px;padding:6px 0;">
      <button
        style="flex:1;display:flex;flex-direction:column;align-items:center;gap:8px;padding:14px 8px;border-radius:16px;border:1.5px solid rgba(0,180,42,0.28);background:#f7fff9;cursor:pointer;"
        @click="async () => { showCallDrawer = false; await companionApi.callCaregiverAsElder(state.elder.id); await rtcCall?.startCallAsCaller(); emit('refresh') }"
      >
        <img :src="getPortraitUrl('caregiver')!" style="width:60px;height:60px;border-radius:50%;object-fit:cover;" />
        <div style="font-weight:700;font-size:15px;">小李护理员</div>
        <div style="font-size:11px;color:#64748b;">当班护工</div>
      </button>
      <button
        style="flex:1;display:flex;flex-direction:column;align-items:center;gap:8px;padding:14px 8px;border-radius:16px;border:1.5px solid rgba(255,125,0,0.28);background:#fff9f2;cursor:pointer;"
        @click="async () => { showCallDrawer = false; await companionApi.callFamilyAsElder(state.elder.id); await rtcCall?.startCallAsCaller(); emit('refresh') }"
      >
        <img :src="getPortraitUrl('family')!" style="width:60px;height:60px;border-radius:50%;object-fit:cover;" />
        <div style="font-weight:700;font-size:15px;">外孙小宇</div>
        <div style="font-size:11px;color:#64748b;">绑定家人</div>
      </button>
    </div>
  </t-dialog>
</template>

<style scoped>
.voice-first-app {
  position: relative;
  display: flex;
  flex-direction: column;
  height: 100%;
  background:
    radial-gradient(circle at 50% 16%, rgba(82, 142, 255, 0.16) 0%, rgba(255, 190, 120, 0.1) 42%, #ffffff 88%);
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
}

.call-top-badge {
  font-size: 13px;
  color: rgba(255, 255, 255, 0.72);
  letter-spacing: 1px;
}

.call-center-profile {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 14px;
}

.call-avatar-halo {
  width: 112px;
  height: 112px;
  border-radius: 50%;
  padding: 8px;
  background: rgba(255, 255, 255, 0.1);
  display: flex;
  align-items: center;
  justify-content: center;
}

.call-avatar-halo.ringing {
  animation: callHaloPulse 1.4s infinite ease-out;
}

@keyframes callHaloPulse {
  0% {
    box-shadow: 0 0 0 0 rgba(0, 180, 42, 0.5);
  }
  100% {
    box-shadow: 0 0 0 26px rgba(0, 180, 42, 0);
  }
}

.call-big-avatar {
  width: 92px;
  height: 92px;
  border-radius: 50%;
  background: linear-gradient(135deg, #4b83ff, #3370ff);
  color: #ffffff;
  font-size: 36px;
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
  font-size: 15px;
  color: rgba(255, 255, 255, 0.78);
}

.call-bottom-actions {
  width: 100%;
  display: flex;
  justify-content: space-evenly;
  align-items: center;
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

.call-circle-btn.accept :deep(svg) {
  background: #00b42a;
  box-shadow: 0 8px 20px rgba(0, 180, 42, 0.4);
}

.call-circle-btn.reject :deep(svg) {
  background: #f53f3f;
  box-shadow: 0 8px 20px rgba(245, 63, 63, 0.4);
}

.call-circle-btn.util :deep(svg) {
  background: rgba(255, 255, 255, 0.16);
}

.call-circle-btn.util.muted :deep(svg) {
  background: #ffffff;
  color: #1f2329;
}

.live-mic-bar-wrap {
  display: flex;
  flex-direction: column;
  gap: 8px;
  padding: 4px 0;
}

.live-mic-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.mic-db-tag {
  font-size: 11px;
  padding: 2px 8px;
  border-radius: 999px;
  background: #f2f3f5;
  color: #8f959e;
  font-weight: 600;
}

.mic-db-tag.active {
  background: #e8ffea;
  color: #009a29;
}

.live-wave-bars {
  height: 30px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 4px;
  padding: 0 4px;
}

.wave-bar {
  flex: 1;
  border-radius: 999px;
  background: #d9e6ff;
  transition: height 0.06s ease-out, background-color 0.1s ease;
}

.wave-bar.lit {
  background: linear-gradient(180deg, #00b42a 0%, #3370ff 100%);
}

.mic-meter-track {
  width: 100%;
  height: 6px;
  border-radius: 999px;
  background: #edf2fa;
  overflow: hidden;
}

.mic-meter-fill {
  height: 100%;
  border-radius: 999px;
  background: linear-gradient(90deg, #00b42a, #3370ff);
  transition: width 0.06s linear;
}

.v-top-bar {
  padding: 10px 14px 4px;
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.v-elder-pill {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  background: rgba(255, 255, 255, 0.85);
  backdrop-filter: blur(8px);
  border: 1px solid rgba(235, 237, 240, 0.9);
  padding: 4px 12px 4px 5px;
  border-radius: 999px;
  font-size: 13px;
  font-weight: 600;
  color: #1f2329;
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.03);
}

.v-avatar {
  width: 24px;
  height: 24px;
  border-radius: 50%;
  background: linear-gradient(135deg, #ff9a44, #ff7d00);
  color: #fff;
  font-size: 12px;
  display: flex;
  align-items: center;
  justify-content: center;
}

.v-mode-toggle {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  border: 1px solid rgba(229, 231, 235, 0.9);
  background: rgba(255, 255, 255, 0.85);
  backdrop-filter: blur(8px);
  color: #4e5969;
  border-radius: 999px;
  padding: 5px 12px;
  font-size: 12px;
  font-weight: 500;
  cursor: pointer;
  transition: all 0.15s ease;
}

.v-mode-toggle:hover {
  color: #3370ff;
  border-color: #c9d8ff;
}

.incoming-call-banner {
  margin: 4px 14px;
  padding: 10px 14px;
  border-radius: 16px;
  background: linear-gradient(135deg, #e8ffea 0%, #f0f9ff 100%);
  border: 1.5px solid #00b42a;
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 8px;
  animation: pulseBanner 1.4s infinite ease-in-out;
}

.incall-banner {
  margin: 4px 14px;
  padding: 8px 14px;
  border-radius: 14px;
  background: #e8ffea;
  border: 1px solid #aff0b5;
  color: #009a29;
  font-size: 14px;
  font-weight: 600;
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.call-info {
  display: flex;
  align-items: center;
  gap: 6px;
  font-size: 14px;
  font-weight: 700;
  color: #009a29;
}

.call-actions {
  display: flex;
  gap: 6px;
}

.ans-btn {
  border: none;
  background: #00b42a;
  color: #fff;
  padding: 5px 12px;
  border-radius: 999px;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

.rej-btn {
  border: none;
  background: #f53f3f;
  color: #fff;
  padding: 5px 12px;
  border-radius: 999px;
  font-size: 13px;
  font-weight: 600;
  cursor: pointer;
}

@keyframes pulseBanner {
  0%, 100% {
    box-shadow: 0 0 0 0 rgba(0, 180, 42, 0.25);
  }
  50% {
    box-shadow: 0 0 0 6px rgba(0, 180, 42, 0);
  }
}

/* 语音助手主舞台 */
.voice-stage {
  flex: 1;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  padding: 6px 16px 14px;
  min-height: 0;
}

.orb-section {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding-top: 6px;
}

.avatar-orb-wrap {
  position: relative;
  width: 146px;
  height: 146px;
  display: flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
}

.avatar-circle {
  width: 112px;
  height: 112px;
  border-radius: 50%;
  padding: 4px;
  background: linear-gradient(135deg, #ffffff 0%, #dbe8ff 100%);
  box-shadow: 0 14px 34px rgba(51, 112, 255, 0.22), 0 4px 12px rgba(0, 0, 0, 0.06);
  z-index: 2;
  transition: transform 0.25s cubic-bezier(0.34, 1.56, 0.64, 1);
  overflow: hidden;
}

.avatar-orb-wrap:hover .avatar-circle {
  transform: scale(1.04);
}

.avatar-orb-wrap.listening .avatar-circle {
  background: linear-gradient(135deg, #d9f7be, #00b42a);
  box-shadow: 0 14px 34px rgba(0, 180, 42, 0.28);
}

.avatar-orb-wrap.speaking .avatar-circle {
  background: linear-gradient(135deg, #fff0db, #ff9a44);
  box-shadow: 0 14px 34px rgba(255, 125, 0, 0.28);
}

.companion-img {
  width: 100%;
  height: 100%;
  border-radius: 50%;
  object-fit: cover;
  display: block;
}

.aura-ring {
  position: absolute;
  border-radius: 50%;
  inset: 8px;
  border: 2px solid rgba(51, 112, 255, 0.22);
  z-index: 1;
  animation: breathe 3.4s infinite ease-in-out;
}

.aura-2 {
  inset: -2px;
  border-color: rgba(51, 112, 255, 0.1);
  animation-delay: 0.7s;
}

.avatar-orb-wrap.listening .aura-ring {
  border-color: rgba(0, 180, 42, 0.38);
  animation: pulseRing 1.4s infinite ease-out;
}

.avatar-orb-wrap.speaking .aura-ring {
  border-color: rgba(255, 125, 0, 0.38);
  animation: pulseRing 1.5s infinite ease-out;
}

@keyframes breathe {
  0%, 100% {
    transform: scale(0.96);
    opacity: 0.65;
  }
  50% {
    transform: scale(1.05);
    opacity: 1;
  }
}

@keyframes pulseRing {
  0% {
    transform: scale(0.92);
    opacity: 0.9;
  }
  100% {
    transform: scale(1.24);
    opacity: 0;
  }
}

.status-pill {
  margin-top: 8px;
  display: inline-flex;
  align-items: center;
  gap: 7px;
  padding: 5px 14px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.88);
  border: 1px solid #eef0f4;
  font-size: 12px;
  font-weight: 600;
  color: #4e5969;
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.03);
}

.status-pill.listening {
  color: #009a29;
  background: #e8ffea;
  border-color: #aff0b5;
}

.status-pill.speaking {
  color: #d46b08;
  background: #fff7e6;
  border-color: #ffd591;
}

.status-dot {
  width: 7px;
  height: 7px;
  border-radius: 50%;
  background: #00b42a;
}

.eq-bars {
  display: inline-flex;
  align-items: center;
  gap: 2px;
  height: 12px;
}

.eq-bars i {
  display: block;
  width: 3px;
  height: 6px;
  border-radius: 2px;
  background: currentColor;
  animation: eqBounce 0.7s infinite ease-in-out alternate;
}

.eq-bars i:nth-child(2) {
  animation-delay: 0.15s;
}
.eq-bars i:nth-child(3) {
  animation-delay: 0.3s;
}
.eq-bars i:nth-child(4) {
  animation-delay: 0.45s;
}

@keyframes eqBounce {
  0% {
    height: 4px;
  }
  100% {
    height: 12px;
  }
}

/* 毛玻璃大字字幕卡 */
.subtitle-card {
  background: rgba(255, 255, 255, 0.88);
  backdrop-filter: blur(16px);
  border: 1px solid rgba(255, 255, 255, 0.95);
  border-radius: 22px;
  padding: 14px 16px;
  box-shadow: 0 10px 30px rgba(31, 45, 77, 0.07);
  max-height: 205px;
  overflow-y: auto;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.live-user-speech {
  font-size: 14px;
  color: #009a29;
  font-weight: 600;
}

.subtitle-meta {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 6px;
}

.meta-placeholder {
  font-size: 12px;
  color: #8f959e;
  font-weight: 600;
}

.v-replay-mini {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  border: 1px solid #ebedf0;
  background: #f7f8fa;
  color: #4e5969;
  border-radius: 999px;
  padding: 4px 10px;
  font-size: 12px;
  cursor: pointer;
  transition: all 0.15s ease;
}

.v-replay-mini:hover {
  background: #eef4ff;
  color: #3370ff;
  border-color: #c9d8ff;
}

.subtitle-text {
  font-size: 18px;
  line-height: 1.6;
  font-weight: 500;
  color: #1f2329;
}

.v-safety-tip {
  margin-top: 8px;
  padding: 6px 10px;
  border-radius: 10px;
  background: #fff2f0;
  color: #cf1322;
  font-size: 12px;
  display: flex;
  align-items: center;
  gap: 6px;
}

/* 底部语音按键 */
.voice-bottom-controls {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.v-quick-row {
  display: flex;
  justify-content: center;
  gap: 10px;
}

.v-action-pill {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 7px 14px;
  border-radius: 999px;
  border: 1px solid #ebedf0;
  background: rgba(255, 255, 255, 0.9);
  color: #1f2329;
  font-size: 13px;
  font-weight: 500;
  cursor: pointer;
  box-shadow: 0 2px 6px rgba(0, 0, 0, 0.03);
  transition: all 0.15s ease;
}

.v-action-pill:hover {
  background: #eef4ff;
  color: #3370ff;
  border-color: #c9d8ff;
}

.huge-voice-btn {
  height: 58px;
  border-radius: 999px;
  border: none;
  background: linear-gradient(135deg, #4d88ff 0%, #3366ff 55%, #5b68ff 100%);
  color: #ffffff;
  font-size: 18px;
  font-weight: 700;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 10px;
  cursor: pointer;
  box-shadow: 0 10px 24px rgba(51, 102, 255, 0.34);
  transition: transform 0.15s ease, box-shadow 0.15s ease;
}

.huge-voice-btn:hover {
  box-shadow: 0 12px 28px rgba(51, 102, 255, 0.42);
}

.huge-voice-btn:active {
  transform: scale(0.98);
}

.huge-voice-btn.active {
  background: linear-gradient(135deg, #ff6b6b 0%, #f53f3f 100%);
  box-shadow: 0 10px 24px rgba(245, 63, 63, 0.36);
}

.huge-mic-icon {
  font-size: 22px;
}

.v-demo-chips {
  display: flex;
  gap: 6px;
  overflow-x: auto;
  scrollbar-width: none;
}

.v-demo-chips::-webkit-scrollbar {
  display: none;
}

.v-demo-chip {
  flex-shrink: 0;
  border: 1px solid #ebedf0;
  background: rgba(255, 255, 255, 0.85);
  color: #646a73;
  border-radius: 999px;
  padding: 5px 11px;
  font-size: 11px;
  cursor: pointer;
  transition: all 0.15s ease;
}

.v-demo-chip:hover {
  background: #eef4ff;
  color: #3370ff;
  border-color: #c9d8ff;
}

/* 文字/记录模式 */
.text-chat-stage {
  flex: 1;
  display: flex;
  flex-direction: column;
  min-height: 0;
  background: #ffffff;
}

.m-chat-stream {
  flex: 1;
  overflow-y: auto;
  padding: 12px 14px;
  display: flex;
  flex-direction: column;
  gap: 16px;
}

.m-msg-wrap {
  display: flex;
  flex-direction: column;
}

.m-elder-row {
  display: flex;
  justify-content: flex-end;
}

.m-elder-bubble {
  max-width: 82%;
  background: #eef4ff;
  color: #1f2329;
  padding: 10px 14px;
  border-radius: 18px 18px 4px 18px;
  font-size: 16px;
  line-height: 1.5;
}

.m-agent-row {
  display: flex;
  align-items: flex-start;
  gap: 10px;
}

.m-agent-avatar-img {
  width: 30px;
  height: 30px;
  border-radius: 50%;
  object-fit: cover;
  flex-shrink: 0;
  border: 1px solid #e5e7eb;
}

.m-agent-body {
  flex: 1;
}

.m-agent-meta {
  display: flex;
  align-items: center;
  gap: 6px;
  margin-bottom: 3px;
}

.m-agent-name {
  font-size: 12px;
  color: #646a73;
}

.m-agent-text {
  font-size: 16px;
  line-height: 1.55;
  color: #1f2329;
}

.m-agent-tools {
  margin-top: 6px;
}

.m-replay-btn {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 3px 9px;
  border-radius: 999px;
  border: 1px solid #e5e7eb;
  background: #fff;
  color: #646a73;
  font-size: 12px;
  cursor: pointer;
}

.m-bottom-dock {
  padding: 10px 12px;
  border-top: 1px solid #f2f3f5;
}

.m-input-pill {
  display: flex;
  align-items: center;
  gap: 8px;
  background: #f4f6f9;
  border: 1px solid #e5e7eb;
  border-radius: 999px;
  padding: 4px 6px;
}

.m-mic-circle {
  width: 36px;
  height: 36px;
  border-radius: 50%;
  border: none;
  background: #eef4ff;
  color: #3370ff;
  display: flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
}

.m-mic-circle.active {
  background: #f53f3f;
  color: #fff;
}

.m-text-input {
  flex: 1;
  border: none;
  outline: none;
  background: transparent;
  font-size: 15px;
}

.m-send-circle {
  width: 36px;
  height: 36px;
  border-radius: 50%;
  border: none;
  background: #c9cdd4;
  color: #fff;
  display: flex;
  align-items: center;
  justify-content: center;
}

.m-send-circle.ready {
  background: #3370ff;
  cursor: pointer;
}
</style>
