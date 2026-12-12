<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { MessagePlugin } from 'tdesign-vue-next'
import {
  SettingIcon,
  RefreshIcon,
  FilePasteIcon,
  SoundIcon,
  JumpIcon,
} from 'tdesign-icons-vue-next'
import ElderView from './components/ElderView.vue'
import CaregiverView from './components/CaregiverView.vue'
import FamilyView from './components/FamilyView.vue'
import { companionApi, type ElderProfile, type ElderState } from './api/client'

type RouteMode = 'elder' | 'caregiver' | 'family'

function parseRouteFromHash(): RouteMode {
  const h = window.location.hash.toLowerCase()
  if (h.includes('caregiver')) return 'caregiver'
  if (h.includes('family')) return 'family'
  return 'elder'
}

const routeMode = ref<RouteMode>(parseRouteFromHash())
const elders = ref<ElderProfile[]>([])
const selectedElderId = ref('elder_zhang')
const elderState = ref<ElderState | null>(null)
const autoPlayVoice = ref(true)
const aiMode = ref('demo_engine')

const showConfig = ref(false)
const configForm = ref({
  ai_provider: 'mimo',
  ai_api_key: '',
  ai_base_url: 'https://api.xiaomimimo.com/v1',
  ai_model: 'mimo-v2.6-flash',
  asr_provider: 'mimo',
  tts_provider: 'mimo',
  tts_voice: 'mimo_default',
  tts_rate: '-15%',
  doubao_app_id: '',
  doubao_access_token: '',
})

const showFamilyReport = ref(false)
const familyReport = ref<any>(null)
let pollTimer: number | null = null

const pendingTicketCount = computed(
  () => elderState.value?.tickets.filter((t) => t.status === 'pending').length || 0,
)

function switchRoute(mode: RouteMode) {
  routeMode.value = mode
  window.location.hash = `#/${mode}`
}

function openOtherInNewTab(mode: RouteMode) {
  const url = `${window.location.origin}${window.location.pathname}#/${mode}`
  window.open(url, '_blank')
}

async function loadElders() {
  elders.value = await companionApi.listElders()
  if (!selectedElderId.value && elders.value.length > 0) {
    selectedElderId.value = elders.value[0].id
  }
}

async function refreshState() {
  const reqId = selectedElderId.value
  if (!reqId) return
  const res = await companionApi.getElderState(reqId)
  if (selectedElderId.value === reqId) {
    elderState.value = res
  }
}

async function loadHealthAndConfig() {
  const h = await companionApi.getHealth()
  aiMode.value = h.ai_mode
  const cfg = await companionApi.getConfig()
  configForm.value.ai_provider = cfg.ai_provider || 'mimo'
  configForm.value.ai_base_url = cfg.ai_base_url
  configForm.value.ai_model = cfg.ai_model
  configForm.value.asr_provider = cfg.asr_provider || 'mimo'
  configForm.value.tts_provider = cfg.tts_provider
  configForm.value.tts_voice = cfg.tts_voice
  configForm.value.tts_rate = cfg.tts_rate
}

async function handleElderChange() {
  await refreshState()
}

async function handleResetDemo() {
  await companionApi.resetDemo()
  await loadElders()
  await refreshState()
  MessagePlugin.success('已重置演示数据')
}

async function openFamilyReport() {
  familyReport.value = await companionApi.getFamilyReport(selectedElderId.value)
  showFamilyReport.value = true
}

async function toggleAllInOnePreset() {
  const next = configForm.value.ai_provider === 'doubao' ? 'mimo' : 'doubao'
  const cfg = await companionApi.switchPreset(next)
  Object.assign(configForm.value, cfg)
  MessagePlugin.success(next === 'doubao' ? '已切换为全套豆包模型（含甜美桃子音色）' : '已切换为全套小米 MiMo 模型')
}

async function saveConfig() {
  await companionApi.updateConfig(configForm.value)
  await loadHealthAndConfig()
  showConfig.value = false
  MessagePlugin.success('API 配置已保存')
}

function onHashChange() {
  routeMode.value = parseRouteFromHash()
}

onMounted(async () => {
  window.addEventListener('hashchange', onHashChange)
  await loadElders()
  await refreshState()
  await loadHealthAndConfig()

  // 独立端之间自动同步最新状态（通话/响铃阶段 600ms 极速同步，平时 2.5s）
  const schedulePoll = () => {
    const cs = elderState.value?.live_state?.call_status || 'idle'
    const delay = cs !== 'idle' ? 600 : 2500
    pollTimer = window.setTimeout(async () => {
      await refreshState()
      schedulePoll()
    }, delay)
  }
  schedulePoll()
})

onUnmounted(() => {
  window.removeEventListener('hashchange', onHashChange)
  if (pollTimer) window.clearTimeout(pollTimer)
})
</script>

<template>
  <div class="app-stage">
    <!-- 极简顶部入口条（仅保留当前端标识与新开另一端链接，互不干扰） -->
    <header class="mini-topbar">
      <div class="bar-left">
        <div class="brand-badge">暖</div>
        <span class="brand-title">
          {{ routeMode === 'elder' ? 'AI 暖伴 · 老人端' : routeMode === 'caregiver' ? 'AI 暖伴 · 护工端' : 'AI 暖伴 · 家人端' }}
        </span>
        <t-tag :theme="aiMode === 'llm_api' ? 'success' : 'warning'" variant="light" size="small" shape="round">
          {{ aiMode === 'llm_api' ? '大模型在线' : '未配 Key（离线兜底）' }}
        </t-tag>
      </div>

      <div class="bar-right">
        <t-select v-model="selectedElderId" size="small" style="width: 145px" @change="handleElderChange">
          <t-option
            v-for="e in elders"
            :key="e.id"
            :value="e.id"
            :label="`${e.name} (${e.room})`"
          />
        </t-select>

        <!-- 护工端专属工具 -->
        <template v-if="routeMode === 'caregiver'">
          <t-button variant="outline" size="small" shape="round" @click="openFamilyReport">
            <template #icon><FilePasteIcon /></template>
            家属日报
          </t-button>
          <t-button
            :theme="configForm.ai_provider === 'doubao' ? 'primary' : 'default'"
            variant="outline"
            size="small"
            shape="round"
            @click="toggleAllInOnePreset"
          >
            {{ configForm.ai_provider === 'doubao' ? '当前：全套豆包' : '当前：全套小米' }}
          </t-button>
          <t-button variant="outline" size="small" shape="round" @click="showConfig = true">
            <template #icon><SettingIcon /></template>
            API
          </t-button>
          <t-button variant="outline" theme="danger" size="small" shape="round" @click="handleResetDemo">
            <template #icon><RefreshIcon /></template>
            重置
          </t-button>
          <t-button theme="primary" variant="outline" size="small" shape="round" @click="openOtherInNewTab('elder')">
            <template #icon><JumpIcon /></template>
            新窗口打开老人端
          </t-button>
        </template>

        <!-- 老人端专属极简开关 -->
        <template v-else>
          <t-tooltip content="语音播报开关">
            <t-switch v-model="autoPlayVoice" size="small">
              <template #label><SoundIcon /></template>
            </t-switch>
          </t-tooltip>
          <t-button variant="outline" size="small" shape="round" @click="openOtherInNewTab('caregiver')">
            <template #icon><JumpIcon /></template>
            打开护工端
            <t-badge v-if="pendingTicketCount > 0" :count="pendingTicketCount" style="margin-left: 4px" />
          </t-button>
        </template>

        <t-button
          variant="text"
          size="small"
          @click="switchRoute('elder')"
        >
          老人端
        </t-button>
        <t-button
          variant="text"
          size="small"
          @click="switchRoute('caregiver')"
        >
          护工端
        </t-button>
        <t-button
          variant="text"
          size="small"
          @click="switchRoute('family')"
        >
          家人端
        </t-button>
      </div>
    </header>

    <!-- 独立手机端展示舞台 -->
    <main class="single-phone-stage">
      <div class="phone-frame">
        <div class="phone-status-bar">
          <span>9:41</span>
          <div class="phone-island"></div>
          <span>5G</span>
        </div>

        <div class="phone-app-header" :class="{ 'elder-app-header': routeMode === 'elder' }">
          <span class="app-header-title">
            {{ routeMode === 'elder' ? 'AI 暖伴 · 小伴' : routeMode === 'caregiver' ? `护工协同 · ${elderState?.elder.name || ''}` : `亲情关怀 · ${elderState?.elder.name || ''}` }}
          </span>
          <span class="app-header-tag" :class="{ 'caregiver-tag': routeMode === 'caregiver', 'family-tag': routeMode === 'family' }">
            {{ routeMode === 'elder' ? '语音陪伴' : elderState?.elder.room || '' }}
          </span>
        </div>

        <div class="phone-screen">
          <template v-if="elderState">
            <ElderView
              v-if="routeMode === 'elder'"
              :state="elderState"
              :auto-play-voice="autoPlayVoice"
              @update:auto-play-voice="(v: boolean) => (autoPlayVoice = v)"
              @refresh="refreshState"
            />
            <CaregiverView
              v-else-if="routeMode === 'caregiver'"
              :state="elderState"
              @refresh="refreshState"
              @select-elder="async (id: string) => { selectedElderId = id; await refreshState() }"
              @open-report="openFamilyReport"
              @open-config="showConfig = true"
              @reset-demo="handleResetDemo"
            />
            <FamilyView
              v-else
              :state="elderState"
              @refresh="refreshState"
            />
          </template>
          <div v-else class="loading-box">
            <t-loading text="正在加载…" />
          </div>
        </div>
      </div>
    </main>

    <!-- 家属脱敏日报预览弹窗 -->
    <t-dialog v-model:visible="showFamilyReport" header="家属端 · 今日脱敏关怀日报预览" :footer="false" width="460px">
      <div v-if="familyReport" class="report-card">
        <div class="report-header">
          <strong>{{ familyReport.elder_name }}</strong> · {{ familyReport.room }}
          <t-tag theme="success" variant="light" size="small" style="margin-left: 8px">
            今日互动 {{ familyReport.interaction_count }} 次
          </t-tag>
        </div>
        <div class="report-section">
          <div class="sec-title">情绪与陪伴状态</div>
          <p>{{ familyReport.mood_summary }}</p>
        </div>
        <div class="report-section">
          <div class="sec-title">小伴记住的生活点滴</div>
          <ul>
            <li v-for="(h, idx) in familyReport.highlights" :key="idx">{{ h }}</li>
          </ul>
        </div>
        <div class="report-section">
          <div class="sec-title">护理员已确认事项</div>
          <p v-if="familyReport.care_confirmed.length === 0" style="color: #888">今日暂无额外待办记录</p>
          <ul v-else>
            <li v-for="(c, idx) in familyReport.care_confirmed" :key="idx">{{ c }}</li>
          </ul>
          <t-alert theme="info" :message="familyReport.pending_notice" style="margin-top: 8px" />
        </div>
      </div>
    </t-dialog>

    <!-- API 运行时配置弹窗（支持小米 MiMo 与豆包语音/大模型） -->
    <t-dialog v-model:visible="showConfig" header="AI 与语音模型配置（支持小米 MiMo / 豆包）" @confirm="saveConfig">
      <t-form label-align="top">
        <t-form-item label="大模型服务商">
          <t-select v-model="configForm.ai_provider">
            <t-option value="mimo" label="小米 MiMo (mimo-v2.6-flash)" />
            <t-option value="doubao" label="字节豆包 / 火山方舟 (ark.cn-beijing.volces.com)" />
            <t-option value="openai" label="OpenAI 兼容接口" />
          </t-select>
        </t-form-item>
        <t-form-item label="大模型 API Key">
          <t-input v-model="configForm.ai_api_key" type="password" placeholder="sk-... 或 火山方舟 API Key" />
        </t-form-item>
        <t-form-item label="API Base URL">
          <t-input v-model="configForm.ai_base_url" />
        </t-form-item>
        <t-form-item label="模型名称 / Endpoint ID">
          <t-input v-model="configForm.ai_model" />
        </t-form-item>
        <t-form-item label="按住说话语音识别 (ASR) 引擎">
          <t-select v-model="configForm.asr_provider">
            <t-option value="mimo" label="小米 MiMo-V2.5-ASR" />
            <t-option value="doubao" label="豆包实时语音识别 (Volcengine OpenSpeech)" />
            <t-option value="openai" label="OpenAI Whisper" />
          </t-select>
        </t-form-item>
        <t-form-item label="语音合成 (TTS) 引擎">
          <t-select v-model="configForm.tts_provider">
            <t-option value="mimo" label="小米 MiMo-V2.5-TTS（甜美孙女声）" />
            <t-option value="doubao" label="豆包语音合成 (Volcengine TTS)" />
            <t-option value="edge" label="微软 Edge TTS（免费中文慢速温暖女声）" />
            <t-option value="openai" label="OpenAI 兼容 /audio/speech" />
          </t-select>
        </t-form-item>
        <template v-if="configForm.asr_provider === 'doubao' || configForm.tts_provider === 'doubao'">
          <t-form-item label="豆包语音 App ID">
            <t-input v-model="configForm.doubao_app_id" placeholder="火山引擎控制台语音技术 AppID" />
          </t-form-item>
          <t-form-item label="豆包语音 Access Token">
            <t-input v-model="configForm.doubao_access_token" type="password" placeholder="火山引擎 Access Token" />
          </t-form-item>
        </template>
      </t-form>
    </t-dialog>
  </div>
</template>

<style scoped>
.app-stage {
  min-height: 100vh;
  background: radial-gradient(circle at top, #eef4ff 0%, #f5f6f8 55%, #fff9f2 100%);
  display: flex;
  flex-direction: column;
}

.mini-topbar {
  background: rgba(255, 255, 255, 0.85);
  backdrop-filter: blur(12px);
  border-bottom: 1px solid #ebedf0;
  padding: 8px 20px;
  display: flex;
  justify-content: space-between;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
}

.bar-left,
.bar-right {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
}

.brand-badge {
  width: 26px;
  height: 26px;
  border-radius: 7px;
  background: linear-gradient(135deg, #4b83ff, #3370ff);
  color: #fff;
  font-weight: 700;
  font-size: 14px;
  display: flex;
  align-items: center;
  justify-content: center;
}

.brand-title {
  font-size: 15px;
  font-weight: 700;
  color: #1f2329;
}

.single-phone-stage {
  flex: 1;
  display: flex;
  justify-content: center;
  align-items: center;
  padding: 18px 16px;
}

.phone-frame {
  width: 410px;
  height: 780px;
  max-height: calc(100vh - 96px);
  background: #ffffff;
  border-radius: 42px;
  border: 6px solid #1c1e24;
  box-shadow:
    inset 0 0 0 1px rgba(255, 255, 255, 0.14),
    0 28px 65px rgba(24, 34, 56, 0.18),
    0 6px 18px rgba(0, 0, 0, 0.06);
  display: flex;
  flex-direction: column;
  overflow: hidden;
}

.phone-status-bar {
  height: 30px;
  padding: 0 24px;
  display: flex;
  justify-content: space-between;
  align-items: center;
  font-size: 12px;
  font-weight: 600;
  color: #1f2329;
  background: transparent;
  flex-shrink: 0;
}

.phone-island {
  width: 82px;
  height: 20px;
  background: #1c1e24;
  border-radius: 999px;
}

.phone-app-header {
  height: 42px;
  padding: 0 16px;
  display: flex;
  justify-content: space-between;
  align-items: center;
  border-bottom: 1px solid #f2f3f5;
  background: #ffffff;
  flex-shrink: 0;
}

.elder-app-header {
  background: rgba(247, 250, 255, 0.85);
  border-bottom: 1px solid rgba(235, 240, 248, 0.7);
}

.app-header-title {
  font-size: 16px;
  font-weight: 700;
  color: #1f2329;
}

.app-header-tag {
  font-size: 11px;
  font-weight: 600;
  color: #3370ff;
  background: #eef4ff;
  padding: 2px 8px;
  border-radius: 999px;
}

.caregiver-tag {
  color: #ff7d00;
  background: #fff3e6;
}

.family-tag {
  color: #009a29;
  background: #e8ffea;
}

.phone-screen {
  flex: 1;
  min-height: 0;
  overflow: hidden;
}

@media (max-width: 768px) {
  .mini-topbar {
    padding: 6px 10px;
  }
  .single-phone-stage {
    padding: 0;
  }
  .phone-status-bar {
    display: none;
  }
  .phone-frame {
    width: 100%;
    height: calc(100vh - 52px);
    max-height: none;
    border: none;
    border-radius: 0;
    box-shadow: none;
  }
}

.loading-box {
  display: flex;
  justify-content: center;
  align-items: center;
  height: 100%;
}

.report-card {
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.report-header {
  font-size: 16px;
  padding-bottom: 8px;
  border-bottom: 1px solid #eee;
}

.sec-title {
  font-weight: 700;
  font-size: 14px;
  color: #1f2329;
  margin-bottom: 4px;
}

.report-section p,
.report-section ul {
  margin: 0;
  padding-left: 18px;
  font-size: 14px;
  line-height: 1.6;
}

.report-section p {
  padding-left: 0;
}
</style>
