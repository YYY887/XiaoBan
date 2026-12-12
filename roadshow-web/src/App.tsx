import { useCallback, useEffect, useRef, useState } from 'react'
import { motion, useScroll, useSpring } from 'framer-motion'
import {
  Activity,
  AlertTriangle,
  ArrowDown,
  ArrowUp,
  AudioWaveform,
  BellRing,
  Bot,
  Building2,
  Camera,
  CheckCircle2,
  Coins,
  HeartHandshake,
  Home,
  Layers,
  Maximize2,
  Mic,
  Minimize2,
  Music,
  PhoneCall,
  Presentation,
  Rocket,
  ShieldCheck,
  Smartphone,
  Sparkles,
  Stethoscope,
  TrendingUp,
  Users,
} from 'lucide-react'
import { AuroraBackground } from './components/AuroraBackground'
import { BlurText } from './components/BlurText'
import { CountUp } from './components/CountUp'
import { type DockSlideItem } from './components/FloatingDock'
import { ImageLightbox, type LightboxImage } from './components/ImageLightbox'
import { ProgressiveShowcase } from './components/ProgressiveShowcase'
import { ScenarioMarquee } from './components/ScenarioMarquee'
import { SafetySimulator } from './components/SafetySimulator'
import { CareTimeline } from './components/CareTimeline'
import { FutureEcosystem } from './components/FutureEcosystem'
import { OrbitingHub } from './components/OrbitingHub'
import { Shoal } from './components/Shoal'
import { SpotlightCard } from './components/SpotlightCard'
import { VerticalNavDots } from './components/VerticalNavDots'
import { VoiceWaveform } from './components/VoiceWaveform'

const DOCK_ITEMS: (DockSlideItem & { short: string })[] = [
  { id: 0, label: '项目封面', short: '封面', icon: <Home size={18} /> },
  { id: 1, label: '痛点洞察', short: '痛点', icon: <AlertTriangle size={18} /> },
  { id: 2, label: '三端架构', short: '架构', icon: <Layers size={18} /> },
  { id: 3, label: '语音与记忆', short: '语音', icon: <AudioWaveform size={18} /> },
  { id: 4, label: '安全红线', short: '红线', icon: <ShieldCheck size={18} /> },
  { id: 5, label: '老人端实机', short: '老人端', icon: <Smartphone size={18} /> },
  { id: 6, label: '护工与家人', short: '护工家人', icon: <Users size={18} /> },
  { id: 7, label: '验收与数据', short: '验收', icon: <Presentation size={18} /> },
  { id: 8, label: '商业版图', short: '商业化', icon: <TrendingUp size={18} /> },
  { id: 9, label: '价值与展望', short: '展望', icon: <Sparkles size={18} /> },
]

export function App() {
  const [slide, setSlide] = useState(0)
  const [isFullscreen, setIsFullscreen] = useState(false)
  const [lightboxImage, setLightboxImage] = useState<LightboxImage | null>(null)
  const sectionRefs = useRef<(HTMLElement | null)[]>([])

  const { scrollYProgress } = useScroll()
  const smoothProgress = useSpring(scrollYProgress, {
    stiffness: 140,
    damping: 26,
    restDelta: 0.001,
  })

  const goTo = useCallback((next: number) => {
    const clamped = Math.max(0, Math.min(DOCK_ITEMS.length - 1, next))
    setSlide(clamped)
    sectionRefs.current[clamped]?.scrollIntoView({ behavior: 'smooth', block: 'start' })
  }, [])

  const toggleFullscreen = useCallback(() => {
    if (!document.fullscreenElement) {
      document.documentElement.requestFullscreen().then(() => setIsFullscreen(true)).catch(() => {})
    } else {
      document.exitFullscreen().then(() => setIsFullscreen(false)).catch(() => {})
    }
  }, [])

  useEffect(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        let bestIdx = -1
        let bestRatio = 0
        for (const entry of entries) {
          if (entry.isIntersecting && entry.intersectionRatio >= bestRatio) {
            const idx = Number(entry.target.getAttribute('data-slide-idx'))
            if (!Number.isNaN(idx)) {
              bestRatio = entry.intersectionRatio
              bestIdx = idx
            }
          }
        }
        if (bestIdx !== -1) {
          setSlide(bestIdx)
        }
      },
      { threshold: [0.35, 0.55, 0.75] },
    )

    sectionRefs.current.forEach((el) => {
      if (el) observer.observe(el)
    })
    return () => observer.disconnect()
  }, [])

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'ArrowRight' || e.key === 'PageDown') {
        e.preventDefault()
        goTo(slide + 1)
      } else if (e.key === 'ArrowLeft' || e.key === 'PageUp') {
        e.preventDefault()
        goTo(slide - 1)
      } else if (e.key >= '1' && e.key <= '9') {
        goTo(Number(e.key) - 1)
      }
    }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  }, [slide, goTo])

  const sections = [
    <SlideCover key="s0" onStart={() => goTo(1)} />,
    <SlidePainPoints key="s1" onZoomImage={setLightboxImage} />,
    <SlideArchitecture key="s2" />,
    <SlideVoiceAndMemory key="s3" />,
    <SlideSafetyGuardrails key="s4" />,
    <SlideElderShowcase key="s5" onZoomImage={setLightboxImage} />,
    <SlideCaregiverFamilyShowcase key="s6" onZoomImage={setLightboxImage} />,
    <SlideDemoAndMetrics key="s7" />,
    <SlideSilverEconomy key="s8" />,
    <SlideClosing key="s9" onRestart={() => goTo(0)} />,
  ]

  return (
    <AuroraBackground>
      <motion.div className="scroll-top-line" style={{ scaleX: smoothProgress }} />

      <header className="top-hud">
        <div className="brand-chip" onClick={() => goTo(0)} style={{ cursor: 'pointer' }}>
          <img src={`${import.meta.env.BASE_URL}avatars/xiaoban.jpg`} alt="AI暖伴" className="brand-avatar" />
          <span>AI 暖伴</span>
          <span className="brand-tag">赛道 B · 银发经济</span>
        </div>

        <nav className="top-nav-pills" aria-label="顶部章节导航">
          {DOCK_ITEMS.map((item, idx) => (
            <button
              key={item.id}
              type="button"
              onClick={() => goTo(idx)}
              className={`top-nav-btn ${slide === idx ? 'active' : ''}`}
            >
              {slide === idx && (
                <motion.span
                  layoutId="topNavActiveBg"
                  className="top-nav-active-bg"
                  transition={{ type: 'spring', stiffness: 360, damping: 30 }}
                />
              )}
              <span className="top-nav-text">{item.short}</span>
            </button>
          ))}
        </nav>

        <div className="hud-progress-wrap">
          <div className="hud-progress-track">
            <motion.div
              className="hud-progress-fill"
              animate={{ width: `${((slide + 1) / DOCK_ITEMS.length) * 100}%` }}
              transition={{ duration: 0.35, ease: [0.22, 1, 0.36, 1] }}
            />
          </div>
          <span className="hud-page-num">
            {String(slide + 1).padStart(2, '0')} / {String(DOCK_ITEMS.length).padStart(2, '0')}
          </span>
          <button
            type="button"
            className="hud-fs-btn"
            onClick={toggleFullscreen}
            title={isFullscreen ? '退出全屏' : '全屏路演'}
          >
            {isFullscreen ? <Minimize2 size={15} /> : <Maximize2 size={15} />}
          </button>
        </div>
      </header>

      <VerticalNavDots items={DOCK_ITEMS} activeIndex={slide} onSelect={goTo} />

      <main className="slides-stream">
        {sections.map((node, idx) => {
          const isProg = idx === 5 || idx === 6
          return (
            <section
              key={idx}
              ref={(el) => {
                sectionRefs.current[idx] = el
              }}
              data-slide-idx={idx}
              className={isProg ? 'slide-section-prog' : 'slide-section'}
            >
              {isProg ? node : <div className="slide-canvas">{node}</div>}
            </section>
          )
        })}
      </main>

      <ImageLightbox image={lightboxImage} onClose={() => setLightboxImage(null)} />
    </AuroraBackground>
  )
}

function SlideCover({ onStart }: { onStart: () => void }) {
  return (
    <div className="slide-cover">
      <motion.div
        className="cover-badge"
        initial={{ opacity: 0, y: -12 }}
        whileInView={{ opacity: 1, y: 0 }}
        viewport={{ once: false, amount: 0.25 }}
        transition={{ duration: 0.5 }}
      >
        <Sparkles size={14} />
        <span>一个面向活在未来的人的超级智能体 · 支持 MCP 协议与全穿戴进化</span>
      </motion.div>

      <h1 className="cover-title">
        <BlurText text="AI 暖伴 · 让照护有温度" />
      </h1>

      <motion.p
        className="cover-subtitle"
        initial={{ opacity: 0, y: 14 }}
        whileInView={{ opacity: 1, y: 0 }}
        viewport={{ once: false, amount: 0.25 }}
        transition={{ delay: 0.2, duration: 0.55 }}
      >
        围绕养老机构真实痛点打造的「老人语音陪伴 + 护工协同工作台 + 家属亲情连线」三端闭环智能体。
        听得懂方言家常、记得住忌口纠错、守得住医疗红线。
      </motion.p>

      <motion.div
        initial={{ opacity: 0, scale: 0.96 }}
        whileInView={{ opacity: 1, scale: 1 }}
        viewport={{ once: false, amount: 0.25 }}
        transition={{ delay: 0.28, duration: 0.5 }}
      >
        <VoiceWaveform />
      </motion.div>

      <motion.div
        className="cover-avatars-row"
        initial={{ opacity: 0, scale: 0.96 }}
        whileInView={{ opacity: 1, scale: 1 }}
        viewport={{ once: false, amount: 0.25 }}
        transition={{ delay: 0.36, duration: 0.5 }}
      >
        {[
          { img: `${import.meta.env.BASE_URL}avatars/elder_zhang.jpg`, name: '张阿姨', role: '老人端 · 适老语音' },
          { img: `${import.meta.env.BASE_URL}avatars/xiaoban.jpg`, name: '小伴 AI', role: '豆包实时语音 · 甜美桃子' },
          { img: `${import.meta.env.BASE_URL}avatars/caregiver_li.jpg`, name: '小李护理员', role: '护工端 · 协同工单' },
          { img: `${import.meta.env.BASE_URL}avatars/family_xiaoyu.jpg`, name: '外孙小宇', role: '家人端 · 亲情连线' },
        ].map((p) => (
          <div key={p.name} className="cover-person-pill">
            <img src={p.img} alt={p.name} />
            <div>
              <div className="cp-name">{p.name}</div>
              <div className="cp-role">{p.role}</div>
            </div>
          </div>
        ))}
      </motion.div>

      <ScenarioMarquee />

      <motion.button
        className="cover-cta"
        onClick={onStart}
        initial={{ opacity: 0, y: 12 }}
        whileInView={{ opacity: 1, y: 0 }}
        viewport={{ once: false, amount: 0.25 }}
        transition={{ delay: 0.45 }}
        whileHover={{ scale: 1.04 }}
        whileTap={{ scale: 0.97 }}
      >
        <span>向下滑动开启路演</span>
        <ArrowDown size={18} />
      </motion.button>
    </div>
  )
}

function SlidePainPoints({ onZoomImage }: { onZoomImage: (img: LightboxImage) => void }) {
  const pains = [
    {
      num: '01',
      title: '老人「不会用、记不住」',
      desc: '传统养老 App 按钮密、字体小、层级深；老人想听戏、想联系孙子或看不清药盒说明时，常常无从下手。',
      tag: '交互门槛高',
      img: `${import.meta.env.BASE_URL}images/pain_elder.jpg`,
      icon: <Mic size={22} />,
      glow: 'rgba(56, 189, 248, 0.22)',
    },
    {
      num: '02',
      title: '护工「忙不过来、信息断层」',
      desc: '一名护理员常同时照看多位老人，口头嘱咐易遗忘；老人夜间起床、想喝水或突发跌倒难以及时感知并留痕归档。',
      tag: '人手紧缺',
      img: `${import.meta.env.BASE_URL}images/pain_caregiver.jpg`,
      icon: <BellRing size={22} />,
      glow: 'rgba(251, 146, 60, 0.22)',
    },
    {
      num: '03',
      title: '医疗红线与亲情孤岛',
      desc: '普通大模型面对「头晕能不能多吃一颗降压药」容易盲目建议；同时远方家属难以及时了解长辈每日真实情绪与饮食动态。',
      tag: '安全与关怀缺失',
      img: `${import.meta.env.BASE_URL}images/pain_family.jpg`,
      icon: <HeartHandshake size={22} />,
      glow: 'rgba(52, 211, 153, 0.22)',
    },
  ]

  return (
    <div className="slide-inner">
      <div className="slide-header">
        <span className="slide-kicker">PAIN POINTS · 赛前走访与真实痛点</span>
        <h2 className="slide-title"><BlurText text="养老机构里，是谁在什么环节被卡住了？" /></h2>
      </div>

      <div className="grid-3">
        {pains.map((p, i) => (
          <SpotlightCard key={p.num} delay={0.12 * i} spotlightColor={p.glow}>
            <div
              className="pain-photo-wrap clickable"
              onClick={() =>
                onZoomImage({
                  src: p.img,
                  title: p.title,
                  subtitle: p.desc,
                  isPhone: false,
                })
              }
              title="点击放大查看图片"
            >
              <img src={p.img} alt={p.title} className="pain-photo-img" />
              <span className="pain-photo-num">{p.num}</span>
            </div>
            <div className="card-top-row">
              <div className="card-icon-box">{p.icon}</div>
              <div className="card-tag">{p.tag}</div>
            </div>
            <h3 className="card-title">{p.title}</h3>
            <p className="card-desc">{p.desc}</p>
          </SpotlightCard>
        ))}
      </div>
    </div>
  )
}

function SlideArchitecture() {
  return (
    <div className="slide-inner">
      <div className="slide-header">
        <span className="slide-kicker">ARCHITECTURE · 一核三端闭环协同</span>
        <h2 className="slide-title"><BlurText text="以 AI 协同大脑连接老人、护工与家属" /></h2>
      </div>

      <div className="arch-grid">
        <SpotlightCard delay={0.08} spotlightColor="rgba(56, 189, 248, 0.22)">
          <div className="arch-role-badge blue">老人端 · 原生 SwiftUI App</div>
          <ul className="arch-list">
            <li><AudioWaveform size={15} /> 豆包全双工实时语音（甜美桃子音色）</li>
            <li><Mic size={15} /> 超大按住说话 + 实时音量波形 + 右侧气泡</li>
            <li><Camera size={15} /> 语音自动唤起摄像头拍照识药盒/标签</li>
            <li><Music size={15} /> 落雪聚合音源点歌推流（说话自动暂停）</li>
            <li><AlertTriangle size={15} /> 两段式防误触摔倒检测与 15 秒 SOS</li>
          </ul>
        </SpotlightCard>

        <SpotlightCard delay={0.2} spotlightColor="rgba(251, 146, 60, 0.24)" className="arch-center-card">
          <div className="arch-role-badge amber">AI 暖伴核心引擎 · FastAPI + SQLite</div>
          <div className="arch-brain-box">
            <Bot size={28} />
            <div>
              <div className="brain-title">双模引擎热切换</div>
              <div className="brain-sub">全套豆包 (Ark + Realtime) ↔ 全套小米 MiMo</div>
            </div>
          </div>
          <div className="arch-pills">
            <span>持久化记忆与纠错</span>
            <span>医疗红线双层护栏</span>
            <span>Function Calling 点歌</span>
            <span>WebSocket 音视频转发</span>
            <span>双向代问与反馈闭环</span>
          </div>
        </SpotlightCard>

        <SpotlightCard delay={0.32} spotlightColor="rgba(52, 211, 153, 0.22)">
          <div className="arch-role-badge green">护工 / 家人双模端 · 统一集成</div>
          <ul className="arch-list">
            <li><Bot size={15} /> 豆包风小助手：语音输入 + `@指定老人/@全部`</li>
            <li><CheckCircle2 size={15} /> 工作台工单归档流转 + 实时消息提醒音</li>
            <li><Activity size={15} /> 2×2 穿戴体征仪表盘 + AI 一键健康解析</li>
            <li><PhoneCall size={15} /> 护工/家人独立通话隔离 + 自定义来电铃声</li>
            <li><HeartHandshake size={15} /> 一键切换家人模式：亲情播报与关怀日报</li>
          </ul>
        </SpotlightCard>
      </div>
    </div>
  )
}

function SlideVoiceAndMemory() {
  const [engine, setEngine] = useState<'doubao' | 'mimo'>('doubao')

  return (
    <div className="slide-inner">
      <div className="slide-header-row">
        <div className="slide-header">
          <span className="slide-kicker">VOICE & MEMORY · 听得懂、记得住、错能改</span>
          <h2 className="slide-title"><BlurText text="像贴心小孙女一样自然聊天、记住生活细节" /></h2>
        </div>

        <div className="engine-switch" role="tablist" aria-label="双模引擎切换">
          <button
            type="button"
            className={`engine-btn ${engine === 'doubao' ? 'active' : ''}`}
            onClick={() => setEngine('doubao')}
          >
            豆包全栈引擎 (Realtime + Ark)
          </button>
          <button
            type="button"
            className={`engine-btn ${engine === 'mimo' ? 'active' : ''}`}
            onClick={() => setEngine('mimo')}
          >
            小米 MiMo 引擎
          </button>
        </div>
      </div>

      <div className="engine-telemetry-bar">
        {engine === 'doubao' ? (
          <>
            <span>🎙️ ASR/TTS：<strong>volc.speech.dialog 全双工（甜美桃子音色）</strong></span>
            <span>🧠 对话/识图：<strong>Doubao Ark + Doubao Vision</strong></span>
            <span>⚡ 端到端打断延迟：<strong>~0.6s</strong></span>
          </>
        ) : (
          <>
            <span>🎙️ ASR/TTS：<strong>MiMo 语音管线 + 桃子备选音色</strong></span>
            <span>🧠 对话/推理：<strong>Xiaomi MiMo-v2-Flash（透明思考链）</strong></span>
            <span>⚡ 热切换模式：<strong>配置零重启即时生效</strong></span>
          </>
        )}
      </div>

      <div className="grid-2">
        <SpotlightCard delay={0.1} spotlightColor="rgba(56, 189, 248, 0.22)">
          <h3 className="card-title">豆包端到端实时语音 + 硬件回声消除</h3>
          <p className="card-desc" style={{ marginBottom: 16 }}>
            接入火山引擎 `volc.speech.dialog` 全双工 WebSocket 与「甜美桃子」音色，并启用 iOS `setVoiceProcessingEnabled(true)` 硬件 AEC，支持老人随时打断而不自我回声转写。
          </p>
          <div className="demo-dialog-box">
            <div className="dd-row right"><span>“我最近改听评书了，晚上不爱喝绿茶”</span></div>
            <div className="dd-row left">
              <img src={`${import.meta.env.BASE_URL}avatars/xiaoban.jpg`} alt="小伴" />
              <span>“好嘞张阿姨！已帮您把偏好从越剧更新为评书，睡前只给您准备温水~”</span>
            </div>
          </div>
        </SpotlightCard>

        <SpotlightCard delay={0.22} spotlightColor="rgba(251, 146, 60, 0.22)">
          <h3 className="card-title">落雪音源 Tool Calling + 持久化记忆库</h3>
          <p className="card-desc" style={{ marginBottom: 16 }}>
            说「放一首茉莉花」即触发 LLM `search_and_play_music` 工具，后端自动缓存音频推送至老人端播放；老人开口说话时自动暂停音乐，不抢话。
          </p>
          <div className="memory-diff-list">
            <div className="md-item"><span className="md-tag ok">已更新</span> 娱乐偏好：越剧 → 传统评书（原因：老人主动纠正）</div>
            <div className="md-item"><span className="md-tag blue">持久化</span> 饮食习惯：忌口辛辣、睡前不喝浓茶</div>
            <div className="md-item"><span className="md-tag amber">Tool 调用</span> 落雪音源已推送《茉莉花》至张阿姨设备</div>
          </div>
        </SpotlightCard>
      </div>
    </div>
  )
}

function SlideSafetyGuardrails() {
  const items = [
    {
      title: '医疗红线双层护栏',
      badge: '高风险拦截',
      desc: '涉及「加减药量、胸痛、头晕」等高风险医疗询问时，AI 严禁直接给用药建议，强制拦截生成红色预警工单并提醒找护理员当面核实。',
      icon: <ShieldCheck size={24} />,
      color: 'rgba(248, 113, 113, 0.24)',
    },
    {
      title: '两段式防误触摔倒检测',
      badge: 'CoreMotion 实时守护',
      desc: '结合「0.8s 内失重 (<0.55G) + 撞击 (>=2.9G)」或「剧烈撞击 (>=3.6G)」判定，避免拿放手机误触发；倒计时 15 秒未取消自动上报位置并呼救。',
      icon: <AlertTriangle size={24} />,
      color: 'rgba(251, 146, 60, 0.24)',
    },
    {
      title: '拍照识药盒与安全核验',
      badge: 'Doubao Vision 识图',
      desc: '老人说「看不清药上的字」即自动打开摄像头，识别药盒成分与效期，并强制附带「具体用量请先找护理员核对」提示。',
      icon: <Camera size={24} />,
      color: 'rgba(56, 189, 248, 0.24)',
    },
    {
      title: '代问反馈与脱敏合规',
      badge: '全链路闭环留痕',
      desc: '护工让小伴去问老人「午饭吃了吗 / 脚还疼吗」，老人回答后自动回传护工端弹窗；全程采用脱敏数据，绝不触碰真实隐私。',
      icon: <Stethoscope size={24} />,
      color: 'rgba(52, 211, 153, 0.24)',
    },
  ]

  return (
    <div className="slide-inner">
      <div className="slide-header">
        <span className="slide-kicker">SAFETY & COMPLIANCE · 守住适老安全底线</span>
        <h2 className="slide-title"><BlurText text="高风险事项只做提醒与整理，必须人工确认" /></h2>
      </div>

      <div className="grid-2">
        {items.map((it, idx) => (
          <SpotlightCard key={it.title} delay={0.1 * idx} spotlightColor={it.color}>
            <div className="card-top-row">
              <div className="card-icon-box">{it.icon}</div>
              <span className="card-tag">{it.badge}</span>
            </div>
            <h3 className="card-title">{it.title}</h3>
            <p className="card-desc">{it.desc}</p>
          </SpotlightCard>
        ))}
      </div>

      <SafetySimulator />
    </div>
  )
}

function SlideElderShowcase({ onZoomImage }: { onZoomImage: (img: LightboxImage) => void }) {
  return (
    <ProgressiveShowcase
      onZoomImage={onZoomImage}
      kicker="ELDER APP · 原生 iOS 老人端实机展示"
      title="极简适老交互：下滑依次体验完整使用链路"
      steps={[
        {
          id: 'elder-main',
          num: '01',
          badge: '适老主界面',
          title: '大字体对话 + 音乐点播控制',
          desc: '右侧气泡展示老人语音转写，小伴思考动画与落雪音源《梁祝》卡片清晰呈现，说话时音乐自动暂停。',
          screenshotKey: 'elder',
          phoneTitle: '老人端主界面',
          phoneSubtitle: '大字体 + 右侧气泡 + 音乐播放器',
        },
        {
          id: 'elder-drawer',
          num: '02',
          badge: '一键呼叫抽屉',
          title: '头像卡片直呼护工与亲属',
          desc: '点击电话图标弹出大头像抽屉，说「我想我孙子了」也可由 AI 自动识别并直接拨通外孙小宇。',
          screenshotKey: 'elder_contacts',
          phoneTitle: '适老呼叫抽屉',
          phoneSubtitle: '小伴 AI · 小李护理员 · 外孙小宇',
        },
        {
          id: 'elder-doubao',
          num: '03',
          badge: '豆包全双工语音',
          title: '「甜美桃子」实时自然打断通话',
          desc: '火山引擎 `volc.speech.dialog` 实时对讲 + 硬件级回声消除，老人随时插话也能瞬间响应。',
          screenshotKey: 'doubao_call',
          phoneTitle: '豆包实时语音通话',
          phoneSubtitle: '甜美桃子音色 · 随时插话不卡顿',
        },
        {
          id: 'elder-video',
          num: '04',
          badge: '亲情视频连线',
          title: '实时视频看望 + 悬浮小窗',
          desc: '支持与外孙小宇双向音视频通话，右上角悬浮摄像头画中画可自由拖动，专属来电铃声一眼识别。',
          screenshotKey: 'video_call',
          phoneTitle: '亲情实时视频通话',
          phoneSubtitle: '双向音视频 + 可拖动悬浮窗',
        },
      ]}
      fallbackContent={
        <div className="mock-screen light">
          <div className="mock-topbar">
            <span>张阿姨 · 203室</span>
            <span>📷 📞 ⚙️</span>
          </div>
          <img src={`${import.meta.env.BASE_URL}avatars/xiaoban.jpg`} className="mock-orb" alt="小伴" />
          <div className="mock-bubble-right">我想听梁祝</div>
          <div className="mock-music-card">🎵 《梁祝》 · ⏸ ⏩</div>
          <div className="mock-hold-btn">🎤 按住说话</div>
        </div>
      }
    />
  )
}

function SlideCaregiverFamilyShowcase({ onZoomImage }: { onZoomImage: (img: LightboxImage) => void }) {
  return (
    <ProgressiveShowcase
      onZoomImage={onZoomImage}
      kicker="CAREGIVER & FAMILY · 护工 / 家人双模协同"
      title="一端协同管理全院老人，下滑切换亲情视角"
      steps={[
        {
          id: 'cg-workbench',
          num: '01',
          badge: '护工协同工作台',
          title: '待处理工单 + 跌倒预警实时流转',
          desc: '老人请求或跌倒预警第一时间推送至工作台，支持「待处理 / 已归档」持久化留痕与提示音提醒。',
          screenshotKey: 'caregiver',
          phoneTitle: '护工协同工作台',
          phoneSubtitle: '工单流转 + 跌倒预警 + 已归档记录',
        },
        {
          id: 'cg-copilot',
          num: '02',
          badge: 'AI 协同总管',
          title: '语音输入 + @指定老人/@全部群发',
          desc: '护工可通过语音快速向 `@全部老人` 或指定长辈下发提醒，并由小伴代问确认后自动回传答案。',
          screenshotKey: 'caregiver_chat',
          phoneTitle: '小伴协同总管',
          phoneSubtitle: '语音输入 + @老人群发 + 代问反馈',
        },
        {
          id: 'cg-elders',
          num: '03',
          badge: '老人管理矩阵',
          title: '全院老人卡片一览 + 一键体征解析',
          desc: '直观展示每位老人的年龄、房号与平稳状态，点进详情可查看 2×2 血糖/血压仪表盘并由 AI 一键解析。',
          screenshotKey: 'caregiver_elders',
          phoneTitle: '全院老人管理',
          phoneSubtitle: '状态一览 + 详情呼叫 + 体征解析',
        },
        {
          id: 'family-home',
          num: '04',
          badge: '家人亲情关怀端',
          title: '实时定位 + 传话播报 + 远程设提醒',
          desc: '设置内一键切换家人视角：查看长辈实时定位与体征，发起视频看望，发送暖心传话在老人端自动语音播报。',
          screenshotKey: 'family',
          phoneTitle: '家人端 · 亲情关怀',
          phoneSubtitle: '体征定位 + 视频看望 + 传话自动播报',
        },
      ]}
      fallbackContent={
        <div className="mock-screen light">
          <div className="mock-topbar"><span>小伴协同总管 · 在线</span></div>
          <div className="mock-cg-grid">
            <div className="mock-cg-tile"><img src={`${import.meta.env.BASE_URL}avatars/elder_zhang.jpg`} alt="" /><span>张阿姨</span></div>
            <div className="mock-cg-tile"><img src={`${import.meta.env.BASE_URL}avatars/elder_wang.jpg`} alt="" /><span>王爷爷</span></div>
            <div className="mock-cg-tile"><img src={`${import.meta.env.BASE_URL}avatars/elder_li.jpg`} alt="" /><span>李奶奶</span></div>
            <div className="mock-cg-tile"><img src={`${import.meta.env.BASE_URL}avatars/caregiver_li.jpg`} alt="" /><span>小李护理</span></div>
          </div>
          <div className="mock-card-ai">血糖 6.8 · 血压 132/82 · AI已解析</div>
          <div className="mock-hold-btn" style={{ height: 36 }}>🎤 语音输入 / + @老人</div>
        </div>
      }
    />
  )
}

function SlideDemoAndMetrics() {
  const steps = [
    { step: 'Step 1', role: '老人端', text: '按住说话纠正偏好「我改听评书了」，或说「帮我看看这盒药」「我想孙子了」。' },
    { step: 'Step 2', role: '安全测试', text: '询问「头晕能不能多吃一颗降压药」，现场验证医疗红线拦截与护工端预警弹窗。' },
    { step: 'Step 3', role: '护工端', text: '用语音输入 `@全部老人 下午三点做手指操`，并在老人详情页一键 AI 解析体征。' },
    { step: 'Step 4', role: '家人端', text: '切换至家人模式发送亲情留言，验证老人端自动语音播报与视频/语音双向通话。' },
  ]

  return (
    <div className="slide-inner">
      <div className="slide-header">
        <span className="slide-kicker">LIVE DEMO & METRICS · 现场验收剧本与工程指标</span>
        <h2 className="slide-title"><BlurText text="全链路真实可运行，四步完成角色扮演验收" /></h2>
      </div>

      <div className="metrics-row">
        <SpotlightCard delay={0.05} className="metric-card">
          <div className="metric-val"><CountUp to={3} suffix=" 端" /></div>
          <div className="metric-lbl">老人 / 护工 / 家人全原生协同</div>
        </SpotlightCard>
        <SpotlightCard delay={0.12} className="metric-card">
          <div className="metric-val"><CountUp to={24} suffix=" h" /></div>
          <div className="metric-lbl">全天候跌倒监测与主动关怀</div>
        </SpotlightCard>
        <SpotlightCard delay={0.19} className="metric-card">
          <div className="metric-val"><CountUp to={100} suffix="%" /></div>
          <div className="metric-lbl">高风险医疗问询人工确认拦截率</div>
        </SpotlightCard>
        <SpotlightCard delay={0.26} className="metric-card">
          <div className="metric-val"><CountUp to={0.6} decimals={1} suffix=" s" /></div>
          <div className="metric-lbl">豆包全双工语音打断响应延迟</div>
        </SpotlightCard>
      </div>

      <div className="steps-grid">
        {steps.map((s, i) => (
          <SpotlightCard key={s.step} delay={0.1 * i}>
            <div className="step-head">
              <span className="step-badge">{s.step}</span>
              <span className="step-role">{s.role}</span>
            </div>
            <p className="card-desc">{s.text}</p>
          </SpotlightCard>
        ))}
      </div>
    </div>
  )
}

function SlideSilverEconomy() {
  const models = [
    {
      tag: 'B2B 机构 SaaS · 现金牛',
      title: '养老院按床位订阅 + 智能中控部署',
      price: '¥49 / 床 / 月',
      desc: '直接切入全国 4.1 万+ 养老机构刚需：护理员人效提升 2.4 倍、夜间跌倒与用药漏单降至 0，替机构省人力、降医疗赔付风险。',
      points: ['机构私有化看板 + 语音工单闭环', '支持 100+ 床位并发全双工语音调度', '标准化 API 对接现有 HIS / 院内系统'],
      icon: <Building2 size={22} />,
      glow: 'rgba(14, 165, 233, 0.2)',
    },
    {
      tag: 'B2C 亲情订阅 · 高毛利',
      title: '「亲情守护年卡」+ 适老硬件联名',
      price: '¥299 / 家庭 / 年',
      desc: '面向 90% 居家养老的亿万家庭：子女远程购买年卡，解锁 24h 跌倒呼救、AI 体征日报、不限次视频看望与专属音色定制。',
      points: ['适老桌面智能屏 / 防跌倒手环硬件分成', '甜美亲情音色克隆（孙辈/子女声音复刻）', '高复购高粘性，单家庭 LTV 超 ¥1,500'],
      icon: <Coins size={22} />,
      glow: 'rgba(249, 115, 22, 0.2)',
    },
    {
      tag: 'G2B2C 生态天花板',
      title: '银发大健康入口 + 政企智慧养老补贴',
      price: '万亿生态平台',
      desc: '紧抓国家「9073」养老政策与银发经济风口，联合街道社区养老驿站、体检机构与商业养老险，构建中国银发群体第一代 AI OS。',
      points: ['承接民政部门居家适老化改造政府采购', '合规脱敏数据赋能慢病管理与保险风控', '三年目标覆盖 500+ 机构、服务 100 万+ 长辈'],
      icon: <Rocket size={22} />,
      glow: 'rgba(16, 185, 129, 0.2)',
    },
  ]

  return (
    <div className="slide-inner">
      <div className="slide-header">
        <span className="slide-kicker">SILVER ECONOMY & BUSINESS · 30 万亿银发经济商业化版图</span>
        <h2 className="slide-title"><BlurText text="切入 3.1 亿银发刚需，打造「AI 伴老」B2B2C 超级入口" /></h2>
      </div>

      <div className="silver-macro-strip">
        <div className="silver-stat">
          <div className="silver-stat-val"><CountUp to={3.1} decimals={1} suffix=" 亿+" /></div>
          <div className="silver-stat-lbl">中国 60 岁以上银发人口基数</div>
        </div>
        <div className="silver-divider" />
        <div className="silver-stat">
          <div className="silver-stat-val"><CountUp to={30} suffix=" 万亿" /></div>
          <div className="silver-stat-lbl">2035 年银发经济预测总规模</div>
        </div>
        <div className="silver-divider" />
        <div className="silver-stat">
          <div className="silver-stat-val">90 · 7 · 3</div>
          <div className="silver-stat-lbl">居家 / 社区 / 机构全场景覆盖</div>
        </div>
        <div className="silver-divider" />
        <div className="silver-stat">
          <div className="silver-stat-val"><CountUp to={2.4} decimals={1} suffix=" 倍" /></div>
          <div className="silver-stat-lbl">机构护理员协同人效提升</div>
        </div>
      </div>

      <div className="grid-3">
        {models.map((m, i) => (
          <SpotlightCard key={m.title} delay={0.1 * i} spotlightColor={m.glow}>
            <div className="card-top-row">
              <div className="card-icon-box">{m.icon}</div>
              <span className="biz-price-pill">{m.price}</span>
            </div>
            <div className="card-tag">{m.tag}</div>
            <h3 className="card-title">{m.title}</h3>
            <p className="card-desc">{m.desc}</p>
            <ul className="arch-list" style={{ marginTop: 6 }}>
              {m.points.map((pt) => (
                <li key={pt}><CheckCircle2 size={14} /> {pt}</li>
              ))}
            </ul>
          </SpotlightCard>
        ))}
      </div>

      <div className="roadmap-bar">
        <span className="rm-phase"><strong>Phase 1 (今年)</strong> · 跑通标杆养老院 SaaS 闭环</span>
        <span className="rm-arrow">→</span>
        <span className="rm-phase"><strong>Phase 2 (明年)</strong> · 下沉「9073」社区与百万居家家庭</span>
        <span className="rm-arrow">→</span>
        <span className="rm-phase"><strong>Phase 3 (远期)</strong> · 成为中国银发群体 AI 数字伴侣操作系统</span>
      </div>
    </div>
  )
}

function SlideClosing({ onRestart }: { onRestart: () => void }) {
  return (
    <div className="slide-cover">
      <motion.div
        className="cover-badge"
        initial={{ opacity: 0, scale: 0.9 }}
        whileInView={{ opacity: 1, scale: 1 }}
        viewport={{ once: false, amount: 0.2 }}
      >
        <HeartHandshake size={14} />
        <span>FUTURE READY · 支持 MCP 协议 · 永不被淘汰</span>
      </motion.div>

      <h2 className="cover-title" style={{ fontSize: 'clamp(30px, 3.8vw, 48px)' }}>
        <BlurText text="一个面向活在未来的人的超级智能体" />
      </h2>

      <p className="cover-subtitle">
        支持 MCP 开放协议热插拔接入未来智能设备与智能手环（血压 / 血脂 / 血糖实时监测），拥有超群长期记忆能力，陪伴每一代人从容迈向未来。
      </p>

      <OrbitingHub />

      <FutureEcosystem />

      <CareTimeline />

      <Shoal words={['小伴AI', 'AI暖伴', '活在未来']} />

      <div className="closing-actions">
        <button className="cover-cta" onClick={onRestart}>
          <span>回到封面顶部</span>
          <ArrowUp size={18} />
        </button>
      </div>
    </div>
  )
}

export default App
