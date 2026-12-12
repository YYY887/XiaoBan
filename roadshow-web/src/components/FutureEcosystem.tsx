import React from 'react'
import { motion } from 'framer-motion'
import { Brain, Cpu, HeartPulse, PlugZap, Watch } from 'lucide-react'

const FUTURE_MODULES = [
  {
    icon: <PlugZap size={20} />,
    badge: 'MCP 开放协议',
    title: '支持 MCP · 永不被淘汰的进化底座',
    desc: '原生兼容 Model Context Protocol，未来新增任何智能家居、送药机器人或医院 HIS 系统，只需热插拔注册 Tool 即可拥有全新能力，架构永不过时。',
    chips: ['智能药盒自动弹仓', '毫米波防跌雷达', '全屋语音适老智控'],
  },
  {
    icon: <Watch size={20} />,
    badge: '穿戴设备生态',
    title: '智能手环实时采集 · 血压 / 血脂 / 血糖',
    desc: '无缝接入银发智能手环与便携检测仪，24h 连续回传血压、血脂、血糖、血氧与心率变异性，异常波动自动唤醒 AI 关怀与护工预警。',
    chips: ['无感连续血压', '血脂血糖趋势', '夜间心率异常警报'],
  },
  {
    icon: <Brain size={20} />,
    badge: '超群长期记忆',
    title: '跨月跨年记忆引擎 · 越陪伴越懂你',
    desc: '融合向量记忆与结构化画像，牢记长辈的陈年往事、忌口纠错、吃药习惯与家族关系，哪怕隔了半年再聊起外孙或老战友，依然对答如流。',
    chips: ['终身生活画像', '情绪曲线感知', '主动回忆唤醒'],
  },
]

export const FutureEcosystem: React.FC = () => {
  return (
    <div className="future-eco-wrap">
      <div className="future-manifesto">
        <Cpu size={16} />
        <span>核心宣言：一个面向活在未来的人的超级智能体</span>
        <HeartPulse size={16} />
      </div>

      <div className="future-eco-grid">
        {FUTURE_MODULES.map((m, idx) => (
          <motion.div
            key={m.title}
            className="future-eco-card"
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: false, amount: 0.2 }}
            transition={{ delay: idx * 0.1, duration: 0.45 }}
            whileHover={{ y: -4 }}
          >
            <div className="fe-head">
              <span className="fe-icon">{m.icon}</span>
              <span className="fe-badge">{m.badge}</span>
            </div>
            <h4 className="fe-title">{m.title}</h4>
            <p className="fe-desc">{m.desc}</p>
            <div className="fe-chips">
              {m.chips.map((c) => (
                <span key={c}>{c}</span>
              ))}
            </div>
          </motion.div>
        ))}
      </div>
    </div>
  )
}
