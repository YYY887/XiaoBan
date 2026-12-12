/**
 * 实时双向语音通话引擎（基于 FastAPI WebSocket 16kHz Int16 PCM 音频流）
 * 兼容 Web 护工端 <-> iOS 老人端 App 以及 Web <-> Web 互通
 */
export class WebRTCAudioCall {
  private ws: WebSocket | null = null
  private audioCtx: AudioContext | null = null
  private stream: MediaStream | null = null
  private source: MediaStreamAudioSourceNode | null = null
  private processor: ScriptProcessorNode | null = null
  private muteGain: GainNode | null = null
  private nextPlayTime = 0
  private streaming = false
  private muted = false

  private elderId: string
  private role: 'caregiver' | 'elder'
  private onRemoteHangup?: () => void
  private onConnected?: () => void
  private onRemoteVideo?: (dataUrl: string | null) => void

  private videoStream: MediaStream | null = null
  private videoTimer: number | null = null
  private videoEl: HTMLVideoElement | null = null

  constructor(
    elderId: string,
    role: 'caregiver' | 'elder',
    onRemoteHangup?: () => void,
    onConnected?: () => void,
    onRemoteVideo?: (dataUrl: string | null) => void,
  ) {
    this.elderId = elderId
    this.role = role
    this.onRemoteHangup = onRemoteHangup
    this.onConnected = onConnected
    this.onRemoteVideo = onRemoteVideo
  }

  connectSignaling(): Promise<void> {
    this.closeSignaling()
    return new Promise((resolve) => {
      const proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:'
      const host = window.location.port === '5173'
        ? `${window.location.hostname || '127.0.0.1'}:8001`
        : (window.location.host || '127.0.0.1:8001')
      const wsUrl = `${proto}//${host}/ws/call/${this.elderId}/${this.role}`
      const ws = new WebSocket(wsUrl)
      this.ws = ws

      ws.onopen = () => resolve()
      ws.onerror = () => resolve()
      ws.onmessage = async (evt) => {
        const msg = JSON.parse(evt.data)
        if (msg.type === 'audio_chunk' && msg.data) {
          this.playBase64Pcm16(msg.data)
        } else if (msg.type === 'video_frame' && msg.data) {
          this.onRemoteVideo?.(`data:image/jpeg;base64,${msg.data}`)
        } else if (msg.type === 'video_state' && msg.enabled === false) {
          this.onRemoteVideo?.(null)
        } else if (msg.type === 'callee-ready') {
          await this.ensureAudioStreaming()
          this.onConnected?.()
        } else if (msg.type === 'hangup') {
          this.cleanupMedia()
          this.onRemoteHangup?.()
        }
      }
    })
  }

  async startCallAsCaller() {
    if (!this.ws || this.ws.readyState !== WebSocket.OPEN) {
      await this.connectSignaling()
    }
    await this.ensureAudioStreaming()
  }

  async answerCallAsCallee() {
    if (!this.ws || this.ws.readyState !== WebSocket.OPEN) {
      await this.connectSignaling()
    }
    await this.ensureAudioStreaming()
    if (this.ws?.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify({ type: 'callee-ready' }))
    }
    this.onConnected?.()
  }

  private async ensureAudioStreaming() {
    if (this.streaming) return
    this.streaming = true
    this.nextPlayTime = 0

    try {
      const AudioCtx = window.AudioContext || (window as any).webkitAudioContext
      this.audioCtx = new AudioCtx({ sampleRate: 16000 })
      if (this.audioCtx.state === 'suspended') {
        await this.audioCtx.resume()
      }

      this.stream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
      })
      this.source = this.audioCtx.createMediaStreamSource(this.stream)
      this.processor = this.audioCtx.createScriptProcessor(2048, 1, 1)
      this.muteGain = this.audioCtx.createGain()
      this.muteGain.gain.value = 0

      this.processor.onaudioprocess = (e) => {
        if (!this.streaming || this.muted || this.ws?.readyState !== WebSocket.OPEN) return
        const input = e.inputBuffer.getChannelData(0)
        const int16 = new Int16Array(input.length)
        for (let i = 0; i < input.length; i++) {
          const s = Math.max(-1, Math.min(1, input[i]))
          int16[i] = s < 0 ? s * 0x8000 : s * 0x7fff
        }
        const bytes = new Uint8Array(int16.buffer)
        let bin = ''
        for (let i = 0; i < bytes.length; i++) {
          bin += String.fromCharCode(bytes[i])
        }
        this.ws.send(JSON.stringify({ type: 'audio_chunk', data: btoa(bin) }))
      }

      this.source.connect(this.processor)
      this.processor.connect(this.muteGain)
      this.muteGain.connect(this.audioCtx.destination)
    } catch {
      // 麦克风未授权时仍可接收对方音频
      if (!this.audioCtx) {
        const AudioCtx = window.AudioContext || (window as any).webkitAudioContext
        this.audioCtx = new AudioCtx({ sampleRate: 16000 })
      }
    }
  }

  private playBase64Pcm16(b64: string) {
    if (!this.audioCtx) {
      const AudioCtx = window.AudioContext || (window as any).webkitAudioContext
      this.audioCtx = new AudioCtx({ sampleRate: 16000 })
    }
    if (this.audioCtx.state === 'suspended') {
      this.audioCtx.resume().catch(() => {})
    }

    const bin = atob(b64)
    const bytes = new Uint8Array(bin.length)
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i)
    const int16 = new Int16Array(bytes.buffer)
    const float32 = new Float32Array(int16.length)
    for (let i = 0; i < int16.length; i++) {
      float32[i] = int16[i] / 32768.0
    }

    const buf = this.audioCtx.createBuffer(1, float32.length, 16000)
    buf.getChannelData(0).set(float32)
    const src = this.audioCtx.createBufferSource()
    src.buffer = buf
    src.connect(this.audioCtx.destination)

    const now = this.audioCtx.currentTime
    if (this.nextPlayTime < now || this.nextPlayTime > now + 0.5) {
      this.nextPlayTime = now + 0.04
    }
    src.start(this.nextPlayTime)
    this.nextPlayTime += buf.duration
  }

  setMuted(muted: boolean) {
    this.muted = muted
  }

  async startVideo(previewVideoEl?: HTMLVideoElement | null): Promise<boolean> {
    this.stopVideo()
    try {
      this.videoStream = await navigator.mediaDevices.getUserMedia({
        video: { width: 360, height: 480, facingMode: 'user' },
      })
      const v = previewVideoEl || document.createElement('video')
      v.srcObject = this.videoStream
      v.muted = true
      v.playsInline = true
      await v.play()
      this.videoEl = v

      const canvas = document.createElement('canvas')
      canvas.width = 320
      canvas.height = 426
      const ctx = canvas.getContext('2d')

      if (this.ws?.readyState === WebSocket.OPEN) {
        this.ws.send(JSON.stringify({ type: 'video_state', enabled: true }))
      }

      this.videoTimer = window.setInterval(() => {
        if (!ctx || !this.videoEl || this.ws?.readyState !== WebSocket.OPEN) return
        ctx.drawImage(this.videoEl, 0, 0, canvas.width, canvas.height)
        const dataUrl = canvas.toDataURL('image/jpeg', 0.4)
        const b64 = dataUrl.split(',')[1]
        if (b64) {
          this.ws.send(JSON.stringify({ type: 'video_frame', data: b64 }))
        }
      }, 100)
      return true
    } catch {
      this.stopVideo()
      return false
    }
  }

  stopVideo() {
    if (this.videoTimer) {
      window.clearInterval(this.videoTimer)
      this.videoTimer = null
    }
    this.videoStream?.getTracks().forEach((t) => t.stop())
    this.videoStream = null
    if (this.videoEl) {
      this.videoEl.srcObject = null
      this.videoEl = null
    }
    if (this.ws?.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify({ type: 'video_state', enabled: false }))
    }
  }

  hangup() {
    if (this.ws?.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify({ type: 'hangup' }))
    }
    this.cleanupMedia()
  }

  cleanupMedia() {
    this.stopVideo()
    this.onRemoteVideo?.(null)
    this.streaming = false
    this.muted = false
    this.nextPlayTime = 0
    this.processor?.disconnect()
    this.muteGain?.disconnect()
    this.source?.disconnect()
    this.stream?.getTracks().forEach((t) => t.stop())
    this.audioCtx?.close().catch(() => {})

    this.processor = null
    this.muteGain = null
    this.source = null
    this.stream = null
    this.audioCtx = null
  }

  closeSignaling() {
    this.cleanupMedia()
    this.ws?.close()
    this.ws = null
  }
}
