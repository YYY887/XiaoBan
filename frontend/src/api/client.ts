import axios from 'axios'

const api = axios.create({
  baseURL: '/api',
  timeout: 30000,
})

export interface ElderProfile {
  id: string
  name: string
  age: number
  room: string
  avatar_text: string
  persona: string
  medical_notes: string
}

export interface MemoryItem {
  id: string
  elder_id: string
  category: string
  key: string
  value: string
  status: 'active' | 'deprecated'
  source: string
  created_at: string
  updated_at: string
  replaced_by?: string | null
}

export interface MemoryDiffLog {
  id: string
  elder_id: string
  action: 'create' | 'update' | 'correct'
  key: string
  old_value?: string | null
  new_value: string
  reason: string
  source: string
  timestamp: string
}

export interface ReminderTask {
  id: string
  elder_id: string
  title: string
  time_str: string
  category: 'life' | 'activity' | 'medication_reminder'
  requires_human_confirm: boolean
  status: 'pending' | 'notified' | 'completed' | 'confirmed'
  created_by: string
  created_at: string
}

export interface CaregiverTicket {
  id: string
  elder_id: string
  elder_name: string
  ticket_type: 'high_risk_medical' | 'life_request'
  original_quote: string
  summary: string
  status: 'pending' | 'confirmed'
  confirmed_by?: string | null
  created_at: string
  confirmed_at?: string | null
}

export interface ChatMessage {
  id: string
  elder_id: string
  role: 'elder' | 'agent'
  content: string
  intent: string
  safety_triggered: boolean
  audio_url?: string | null
  timestamp: string
}

export interface ElderLiveState {
  elder_id: string
  location: string
  location_updated_at: string
  call_status: 'idle' | 'ringing_elder' | 'ringing_elder_family' | 'calling_caregiver' | 'calling_family' | 'in_call' | 'in_call_family'
  caller_name?: string | null
  music_title?: string | null
  music_artist?: string | null
  music_url?: string | null
  music_updated_at?: string | null
}

export interface VitalReading {
  id: string
  elder_id: string
  blood_sugar: number
  blood_lipid: number
  systolic_bp: number
  diastolic_bp: number
  heart_rate: number
  source: string
  recorded_at: string
}

export interface ElderState {
  elder: ElderProfile
  live_state: ElderLiveState
  latest_vital?: VitalReading | null
  memories: MemoryItem[]
  memory_diffs: MemoryDiffLog[]
  reminders: ReminderTask[]
  tickets: CaregiverTicket[]
  messages: ChatMessage[]
}

export const companionApi = {
  getHealth: () => api.get('/health').then((r) => r.data),
  getConfig: () => api.get('/config').then((r) => r.data),
  updateConfig: (data: Record<string, unknown>) => api.post('/config', data).then((r) => r.data),
  switchPreset: (provider: 'mimo' | 'doubao') => api.post(`/config/preset/${provider}`).then((r) => r.data),
  stopElderMusic: (elderId: string) => api.post(`/elder/${elderId}/music/stop`).then((r) => r.data),
  listElders: () => api.get<ElderProfile[]>('/elders').then((r) => r.data),
  getEldersOverview: () => api.get('/elders/overview').then((r) => r.data),
  createElder: (data: { name: string; age: number; room: string; persona?: string; medical_notes?: string }) =>
    api.post<ElderProfile>('/elders', data).then((r) => r.data),
  getElderState: (elderId: string) => api.get<ElderState>(`/elders/${elderId}/state`).then((r) => r.data),
  resetDemo: () => api.post('/demo/reset').then((r) => r.data),

  elderChat: (elderId: string, message: string, withAudio = true) =>
    api.post('/elder/chat', { elder_id: elderId, message, with_audio: withAudio }).then((r) => r.data),

  elderProactive: (
    elderId: string,
    triggerType: 'idle' | 'schedule' | 'mood' | 'caregiver_push' = 'idle',
    customTopic?: string,
  ) =>
    api
      .post('/elder/proactive', {
        elder_id: elderId,
        trigger_type: triggerType,
        custom_topic: customTopic,
        with_audio: true,
      })
      .then((r) => r.data),

  voiceAsr: (blob: Blob) => {
    const form = new FormData()
    form.append('file', blob, 'voice.wav')
    return api.post('/voice/asr', form).then((r) => r.data)
  },

  elderVision: (elderId: string, file: File, question = '请帮我看看这是什么，用简单的话告诉我') => {
    const form = new FormData()
    form.append('elder_id', elderId)
    form.append('question', question)
    form.append('file', file)
    return api.post('/elder/vision', form).then((r) => r.data)
  },

  callElderAsFamily: (elderId: string) =>
    api.post(`/caregiver/call/${elderId}?caller=${encodeURIComponent('外孙小宇（家人）')}`).then((r) => r.data),

  callFamilyAsElder: (elderId: string) =>
    api.post(`/elder/call-family/${elderId}`).then((r) => r.data),

  callCaregiverAsElder: (elderId: string) =>
    api.post(`/elder/call-caregiver/${elderId}`).then((r) => r.data),

  voiceTts: (text: string) => api.post('/voice/tts', { text }).then((r) => r.data),

  caregiverCommand: (elderId: string, command: string, operator = '小李护理员') =>
    api.post('/caregiver/command', { elder_id: elderId, command, operator }).then((r) => r.data),

  addReminder: (data: {
    elder_id: string
    title: string
    time_str: string
    category: string
    requires_human_confirm: boolean
  }) => api.post('/caregiver/reminders', data).then((r) => r.data),

  updateReminderStatus: (id: string, status: string) =>
    api.patch(`/caregiver/reminders/${id}?status=${encodeURIComponent(status)}`).then((r) => r.data),

  deleteReminder: (id: string) => api.delete(`/caregiver/reminders/${id}`).then((r) => r.data),

  upsertMemory: (data: {
    elder_id: string
    category: string
    key: string
    value: string
    reason?: string
  }) => api.post('/caregiver/memories', data).then((r) => r.data),

  confirmTicket: (ticketId: string, operator = '小李护理员') =>
    api.post(`/caregiver/tickets/${ticketId}/confirm?operator=${encodeURIComponent(operator)}`).then((r) => r.data),

  startCallElder: (elderId: string, caller = '小李护理员') =>
    api.post(`/caregiver/call/${elderId}?caller=${encodeURIComponent(caller)}`).then((r) => r.data),

  answerCall: (elderId: string) => api.post(`/call/${elderId}/answer`).then((r) => r.data),

  hangupCall: (elderId: string) => api.post(`/call/${elderId}/hangup`).then((r) => r.data),

  reportLocation: (elderId: string, location: string) =>
    api.post(`/elder/${elderId}/location`, { location }).then((r) => r.data),

  getFamilyReport: (elderId: string) => api.get(`/family/${elderId}/report`).then((r) => r.data),

  familySendMessage: (elderId: string, message: string, senderName = '外孙小宇（家属）') =>
    api.post(`/family/${elderId}/message`, { sender_name: senderName, message }).then((r) => r.data),

  simulateVitals: (elderId: string) => api.post<VitalReading>(`/elders/${elderId}/vitals/simulate`).then((r) => r.data),

  analyzeVitals: (elderId: string) => api.post(`/elders/${elderId}/vitals/analyze`).then((r) => r.data),
}
