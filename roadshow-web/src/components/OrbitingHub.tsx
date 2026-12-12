import React, { useState } from 'react'
import { motion } from 'framer-motion'
import { Activity, Bot, Brain, Home, Pill, Radio, Stethoscope, Watch } from 'lucide-react'

interface OrbitNode {
  id: string
  label: string
  detail: string
  angle: number
  ring: 'inner' | 'outer'
  icon: React.ReactNode
}

const ORBIT_NODES: OrbitNode[] = [
  {
    id: 'band',
    label: '智能手环',
    detail: '24h 无感采集血压 122/76 · 血脂 4.6 · 血糖 5.8 · 血氧 99%',
    angle: 0,
    ring: 'inner',
    icon: <Watch size={15} />,
  },
  {
    id: 'radar',
    label: '毫米波雷达',
    detail: '非接触式夜间呼吸心率监测 + 浴室/床边跌倒瞬间感知',
    angle: 120,
    ring: 'inner',
    icon: <Radio size={15} />,
  },
  {
    id: 'pillbox',
    label: '智能药盒',
    detail: 'MCP 指令自动弹仓提醒，未取药超过 10 分钟触发 AI 语音追问',
    angle: 240,
    ring: 'inner',
    icon: <Pill size={15} />,
  },
  {
    id: 'smarthome',
    label: '全屋适老智控',
    detail: '一句话开关空调、起夜柔光灯、窗帘与电视戏曲频道',
    angle: 45,
    ring: 'outer',
    icon: <Home size={15} />,
  },
  {
    id: 'his',
    label: '医院 HIS 对接',
    detail: 'MCP 安全沙盒同步慢病处方与复诊日程，合规脱敏不越界',
    angle: 135,
    ring: 'outer',
    icon: <Stethoscope size={15} />,
  },
  {
    id: 'robot',
    label: '护理机器人',
    detail: '通过标准 MCP Tool 调度院内送水、送药与夜间巡房机器人',
    angle: 225,
    ring: 'outer',
    icon: <Bot size={15} />,
  },
  {
    id: 'memory',
    label: '终身记忆图谱',
    detail: '跨月跨年记住忌口纠错、老友往事与情绪曲线，越聊越懂你',
    angle: 315,
    ring: 'outer',
    icon: <Brain size={15} />,
  },
]

export const OrbitingHub: React.FC = () => {
  const [selected, setSelected] = useState<OrbitNode>(ORBIT_NODES[0])

  return (
    <div className="orbit-showcase">
      <div className="orbit-stage">
        {/* Single clean circular ring */}
        <div className="orbit-ring outer" />
        <div className="orbit-ring inner" />

        {/* Pulsing aura behind core */}
        <motion.div
          className="orbit-core-pulse"
          animate={{ scale: [1, 1.24, 1], opacity: [0.45, 0.14, 0.45] }}
          transition={{ duration: 2.8, repeat: Infinity, ease: 'easeInOut' }}
        />

        {/* Center AI Core */}
        <div className="orbit-core">
          <img src={`${import.meta.env.BASE_URL}avatars/xiaoban.jpg`} alt="小伴 MCP Hub" />
          <span>MCP Hub</span>
        </div>

        {/* Circular ring of upright word pills */}
        <motion.div
          className="orbit-spinner"
          animate={{ rotate: 360 }}
          transition={{ duration: 48, repeat: Infinity, ease: 'linear' }}
        >
          {ORBIT_NODES.map((node, idx) => {
            const angle = (idx * 360) / ORBIT_NODES.length
            return (
              <div
                key={node.id}
                className="orbit-arm"
                style={{ transform: `rotate(${angle}deg) translateX(142px)` }}
              >
                <div style={{ transform: `rotate(${-angle}deg)` }}>
                  <motion.button
                    type="button"
                    className={`orbit-pill ${selected.id === node.id ? 'active' : ''}`}
                    onClick={() => setSelected(node)}
                    onMouseEnter={() => setSelected(node)}
                    animate={{ rotate: -360 }}
                    transition={{ duration: 48, repeat: Infinity, ease: 'linear' }}
                  >
                    {node.icon}
                    <span>{node.label}</span>
                  </motion.button>
                </div>
              </div>
            )
          })}
        </motion.div>
      </div>

      {/* Live MCP Telemetry & Vitals Card */}
      <div className="orbit-telemetry-panel">
        <div className="otp-badge">
          <span className="voice-pulse-dot" />
          <span>MCP 热插拔设备实时链路 · 点击或悬停轨道节点查看</span>
        </div>

        <motion.div
          key={selected.id}
          className="otp-selected-card"
          initial={{ opacity: 0, y: 8 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.24 }}
        >
          <div className="otp-sel-head">
            <span className="otp-sel-icon">{selected.icon}</span>
            <span className="otp-sel-title">{selected.label}</span>
            <span className="otp-sel-status">已通过 MCP 注册</span>
          </div>
          <p className="otp-sel-desc">{selected.detail}</p>
        </motion.div>

        <div className="otp-vitals-strip">
          <div className="otp-vital">
            <span className="ov-lbl"><Activity size={12} /> 实时血压</span>
            <span className="ov-val">122/76 <small>mmHg</small></span>
          </div>
          <div className="otp-vital">
            <span className="ov-lbl">总胆固醇/血脂</span>
            <span className="ov-val">4.6 <small>mmol/L</small></span>
          </div>
          <div className="otp-vital">
            <span className="ov-lbl">餐后血糖</span>
            <span className="ov-val">5.8 <small>mmol/L</small></span>
          </div>
          <div className="otp-vital">
            <span className="ov-lbl">血氧饱和度</span>
            <span className="ov-val">99 <small>%</small></span>
          </div>
        </div>
      </div>
    </div>
  )
}
