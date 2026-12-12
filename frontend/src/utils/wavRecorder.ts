/**
 * 浏览器端实时 WAV 录音 + 峰值比例自适应静音检测 (VAD)
 * 直接输出 16kHz 单声道 WAV Blob，供小米 MiMo-V2.5-ASR 识别
 */
export class WavVadRecorder {
  private audioCtx: AudioContext | null = null
  private stream: MediaStream | null = null
  private source: MediaStreamAudioSourceNode | null = null
  private processor: ScriptProcessorNode | null = null
  private muteGain: GainNode | null = null
  private chunks: Float32Array[] = []
  private hasSpoken = false
  private speechStartAt = 0
  private lastSoundAt = 0
  private peakRms = 0
  private minRms = 0.01
  private active = false

  async start(
    vadSilenceMs: number,
    onSpeechEnd: (wavBlob: Blob) => void,
    onError: (msg: string) => void,
    onStatus?: (hasSpoken: boolean, rms: number) => void,
    deviceId?: string,
  ) {
    this.stop(false)
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({
        audio: {
          ...(deviceId ? { deviceId: { exact: deviceId } } : {}),
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
        },
      })
      const AudioCtx = window.AudioContext || (window as any).webkitAudioContext
      this.audioCtx = new AudioCtx({ sampleRate: 16000 })
      if (this.audioCtx.state === 'suspended') {
        await this.audioCtx.resume()
      }

      this.source = this.audioCtx.createMediaStreamSource(this.stream)
      this.processor = this.audioCtx.createScriptProcessor(2048, 1, 1)
      this.muteGain = this.audioCtx.createGain()
      this.muteGain.gain.value = 0

      this.chunks = []
      this.hasSpoken = false
      this.speechStartAt = 0
      this.lastSoundAt = Date.now()
      this.peakRms = 0
      this.minRms = 0.01
      this.active = true

      this.processor.onaudioprocess = (e) => {
        if (!this.active) return
        const input = e.inputBuffer.getChannelData(0)
        this.chunks.push(new Float32Array(input))

        let sum = 0
        for (let i = 0; i < input.length; i++) {
          sum += input[i] * input[i]
        }
        const rms = Math.sqrt(sum / input.length)
        const now = Date.now()

        if (!this.hasSpoken) {
          this.minRms = Math.min(this.minRms, rms)
          const startThreshold = Math.max(0.008, this.minRms * 2.2)
          if (rms > startThreshold) {
            this.hasSpoken = true
            this.speechStartAt = now
            this.lastSoundAt = now
            this.peakRms = rms
          }
        } else {
          if (rms > this.peakRms) {
            this.peakRms = rms
          } else {
            this.peakRms = this.peakRms * 0.992
          }

          // 只要当前音量低于峰值 32% 且低于底噪+余量，就判定为停顿静音
          const silenceCutoff = Math.max(0.008, this.peakRms * 0.32)
          if (rms > silenceCutoff) {
            this.lastSoundAt = now
          } else if (now - this.lastSoundAt >= vadSilenceMs) {
            const blob = this.exportWav()
            this.stop(false)
            onSpeechEnd(blob)
            return
          }

          // 安全上限：连续说话超过 12 秒自动断句发送，防止环境底噪一直卡住
          if (now - this.speechStartAt >= 12000) {
            const blob = this.exportWav()
            this.stop(false)
            onSpeechEnd(blob)
            return
          }
        }

        onStatus?.(this.hasSpoken, rms)
      }

      this.source.connect(this.processor)
      this.processor.connect(this.muteGain)
      this.muteGain.connect(this.audioCtx.destination)
    } catch {
      this.stop(false)
      onError('无法访问麦克风，请检查浏览器麦克风权限')
    }
  }

  stop(returnBlob = true): Blob | null {
    this.active = false
    const blob = returnBlob && this.chunks.length > 0 ? this.exportWav() : null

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
    this.chunks = []
    return blob
  }

  private exportWav(): Blob {
    const sampleRate = this.audioCtx?.sampleRate || 16000
    const totalLen = this.chunks.reduce((acc, c) => acc + c.length, 0)

    // 计算最大峰值，若录音音量偏低则自动增益放大，提升笔记本麦克风在 ASR 中的识别率
    let maxAbs = 0
    for (const chunk of this.chunks) {
      for (let i = 0; i < chunk.length; i++) {
        const a = Math.abs(chunk[i])
        if (a > maxAbs) maxAbs = a
      }
    }
    const gain = maxAbs > 0.002 && maxAbs < 0.45 ? Math.min(8, 0.55 / maxAbs) : 1

    const buffer = new ArrayBuffer(44 + totalLen * 2)
    const view = new DataView(buffer)

    const writeStr = (offset: number, str: string) => {
      for (let i = 0; i < str.length; i++) view.setUint8(offset + i, str.charCodeAt(i))
    }

    writeStr(0, 'RIFF')
    view.setUint32(4, 36 + totalLen * 2, true)
    writeStr(8, 'WAVE')
    writeStr(12, 'fmt ')
    view.setUint32(16, 16, true)
    view.setUint16(20, 1, true)
    view.setUint16(22, 1, true)
    view.setUint32(24, sampleRate, true)
    view.setUint32(28, sampleRate * 2, true)
    view.setUint16(32, 2, true)
    view.setUint16(34, 16, true)
    writeStr(36, 'data')
    view.setUint32(40, totalLen * 2, true)

    let offset = 44
    for (const chunk of this.chunks) {
      for (let i = 0; i < chunk.length; i++) {
        const s = Math.max(-1, Math.min(1, chunk[i] * gain))
        view.setInt16(offset, s < 0 ? s * 0x8000 : s * 0x7fff, true)
        offset += 2
      }
    }

    return new Blob([buffer], { type: 'audio/wav' })
  }
}
