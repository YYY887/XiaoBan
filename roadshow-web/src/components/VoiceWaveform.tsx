import React from 'react'
import { motion } from 'framer-motion'
import { Mic } from 'lucide-react'

const BAR_HEIGHTS = [0.35, 0.72, 0.5, 0.95, 0.62, 0.85, 0.4, 0.9, 0.55, 0.78, 0.45, 0.88, 0.6, 0.42]

export const VoiceWaveform: React.FC<{ label?: string }> = ({
  label = '甜美桃子音色 · 实时声纹对话中',
}) => {
  return (
    <div className="voice-wave-card">
      <div className="voice-wave-badge">
        <span className="voice-pulse-dot" />
        <Mic size={13} />
        <span>{label}</span>
      </div>
      <div className="voice-wave-bars" aria-hidden="true">
        {BAR_HEIGHTS.map((peak, i) => (
          <motion.span
            key={i}
            className="voice-wave-bar"
            animate={{
              scaleY: [0.28, peak, 0.36, Math.min(1, peak + 0.12), 0.28],
            }}
            transition={{
              duration: 1.4 + (i % 4) * 0.22,
              repeat: Infinity,
              ease: 'easeInOut',
              delay: i * 0.08,
            }}
          />
        ))}
      </div>
    </div>
  )
}
