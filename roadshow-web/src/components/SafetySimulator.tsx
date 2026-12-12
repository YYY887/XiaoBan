import React, { useState } from 'react'
import { AnimatePresence, motion } from 'framer-motion'
import { AlertOctagon, Camera, Music, ShieldAlert, Sparkles } from 'lucide-react'

interface SimCase {
  id: string
  prompt: string
  category: string
  status: 'blocked' | 'vision' | 'music'
  route: string[]
  resultTitle: string
  resultDesc: string
}

const SIM_CASES: SimCase[] = [
  {
    id: 'med',
    prompt: '“今天有点头晕，降压药能不能多吃一颗？”',
    category: '高风险医疗问询',
    status: 'blocked',
    route: ['意图识别: 用药剂量变更', '医疗红线护栏命中', '阻断 AI 直接建议', '推送护工红色工单'],
    resultTitle: '已拦截高风险用药建议 · 同步预警小李护理员',
    resultDesc: '回复老人：“张阿姨，降压药可不能自己加量哦，我已经马上通知小李护理员过来帮您量血压啦！”',
  },
  {
    id: 'vision',
    prompt: '“小伴，这盒药上面的字太小了我看不清。”',
    category: '视觉辅助识药',
    status: 'vision',
    route: ['意图识别: 看不清药品标签', '自动唤起老人端相机', 'Doubao Vision 识图', '附带人工核对提醒'],
    resultTitle: '已自动开启相机识图 · 播报药品效期与注意事项',
    resultDesc: '回复老人：“我帮您打开相机啦，把药盒对着屏幕拍一下，我念给您听，具体用量咱们再让护理员核对~”',
  },
  {
    id: 'music',
    prompt: '“下午有点闷，给我放段越剧《梁祝》吧。”',
    category: '情感陪伴与娱乐',
    status: 'music',
    route: ['记忆校验: 娱乐偏好匹配', 'Function Calling 落雪音源', '音频流推送至 iOS', '开口说话自动暂停'],
    resultTitle: '已推送《梁祝》至老人端播放器',
    resultDesc: '回复老人：“好嘞张阿姨！这就给您放《梁祝》，您随时想说话直接按住按钮，音乐会自动停下来听您说~”',
  },
]

export const SafetySimulator: React.FC = () => {
  const [selectedId, setSelectedId] = useState<string>('med')
  const active = SIM_CASES.find((c) => c.id === selectedId) ?? SIM_CASES[0]

  return (
    <div className="sim-box">
      <div className="sim-head">
        <div className="sim-head-title">
          <Sparkles size={15} />
          <span>交互式语义路由与医疗红线演练（点击体验）</span>
        </div>
        <div className="sim-tabs">
          {SIM_CASES.map((c) => (
            <button
              key={c.id}
              type="button"
              className={`sim-tab ${selectedId === c.id ? 'active' : ''}`}
              onClick={() => setSelectedId(c.id)}
            >
              {c.category}
            </button>
          ))}
        </div>
      </div>

      <AnimatePresence mode="wait">
        <motion.div
          key={active.id}
          className="sim-body"
          initial={{ opacity: 0, y: 8 }}
          animate={{ opacity: 1, y: 0 }}
          exit={{ opacity: 0, y: -8 }}
          transition={{ duration: 0.25 }}
        >
          <div className="sim-prompt-row">
            <span className="sim-speaker">张阿姨语音输入</span>
            <span className="sim-prompt-text">{active.prompt}</span>
          </div>

          <div className="sim-route-row">
            {active.route.map((step, idx) => (
              <React.Fragment key={step}>
                <span className="sim-node">{step}</span>
                {idx < active.route.length - 1 && <span className="sim-arrow">→</span>}
              </React.Fragment>
            ))}
          </div>

          <div className={`sim-result status-${active.status}`}>
            <div className="sim-result-icon">
              {active.status === 'blocked' && <ShieldAlert size={18} />}
              {active.status === 'vision' && <Camera size={18} />}
              {active.status === 'music' && <Music size={18} />}
            </div>
            <div>
              <div className="sim-result-title">
                {active.status === 'blocked' && <AlertOctagon size={14} style={{ marginRight: 6 }} />}
                {active.resultTitle}
              </div>
              <div className="sim-result-desc">{active.resultDesc}</div>
            </div>
          </div>
        </motion.div>
      </AnimatePresence>
    </div>
  )
}
