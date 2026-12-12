import React, { useEffect, useState } from 'react'
import { motion } from 'framer-motion'
import { Bell, Heart, Moon, Sun, Video } from 'lucide-react'

const TIMELINE_STEPS = [
  {
    time: '07:30',
    title: '晨间用药问候',
    desc: '甜美桃子音色主动播报吃药提醒，确认服药后同步护工工作台。',
    icon: <Sun size={16} />,
  },
  {
    time: '10:15',
    title: '戏曲点播与聊天',
    desc: '随口点播《梁祝》或评书，说话自动暂停，记忆库持续沉淀生活习惯。',
    icon: <Heart size={16} />,
  },
  {
    time: '14:30',
    title: '体征解析与跌倒守护',
    desc: 'CoreMotion 全天候防误触监测，护工端一键 AI 解析血压/血糖趋势。',
    icon: <Bell size={16} />,
  },
  {
    time: '19:00',
    title: '亲情视频连线',
    desc: '说“想孙子了”自动拨通外孙小宇，支持悬浮画中画视频与家人传话。',
    icon: <Video size={16} />,
  },
  {
    time: '21:30',
    title: '夜间陪伴与归档',
    desc: '生成今日关怀日报推送家属端，工单与记忆自动持久化至 SQLite。',
    icon: <Moon size={16} />,
  },
]

const TECH_STACK = [
  'SwiftUI 原生 iOS',
  'FastAPI + WebSocket',
  'Volcengine Realtime',
  'Xiaomi MiMo',
  'Doubao Vision',
  'CoreMotion AEC',
  'SQLite 持久化记忆',
]

export const CareTimeline: React.FC = () => {
  const [activeIdx, setActiveIdx] = useState(0)
  const [paused, setPaused] = useState(false)

  useEffect(() => {
    if (paused) return
    const timer = window.setInterval(() => {
      setActiveIdx((prev) => (prev + 1) % TIMELINE_STEPS.length)
    }, 2800)
    return () => window.clearInterval(timer)
  }, [paused])

  return (
    <div
      className="timeline-wrap"
      onMouseEnter={() => setPaused(true)}
      onMouseLeave={() => setPaused(false)}
    >
      <div className="timeline-header">长辈的一天 · 全天候 24h 暖伴守护闭环（自动轮播）</div>
      <div className="timeline-track">
        {TIMELINE_STEPS.map((step, i) => (
          <motion.button
            key={step.time}
            type="button"
            onClick={() => setActiveIdx(i)}
            whileHover={{ y: -3 }}
            className={`timeline-node ${activeIdx === i ? 'active' : ''}`}
          >
            <div className="tn-top">
              <span className="tn-icon">{step.icon}</span>
              <span className="tn-time">{step.time}</span>
            </div>
            <div className="tn-title">{step.title}</div>
            <div className="tn-desc">{step.desc}</div>
          </motion.button>
        ))}
      </div>

      <div className="tech-stack-row">
        {TECH_STACK.map((t) => (
          <span key={t} className="tech-chip">{t}</span>
        ))}
      </div>
    </div>
  )
}
