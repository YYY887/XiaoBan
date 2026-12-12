import React from 'react'
import { motion } from 'framer-motion'

export const AuroraBackground: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  return (
    <div className="aurora-root">
      <div className="aurora-layer">
        <motion.div
          className="aurora-blob blob-1"
          animate={{
            x: [0, 80, -40, 0],
            y: [0, -50, 40, 0],
            scale: [1, 1.15, 0.95, 1],
          }}
          transition={{ duration: 18, repeat: Infinity, ease: 'easeInOut' }}
        />
        <motion.div
          className="aurora-blob blob-2"
          animate={{
            x: [0, -70, 50, 0],
            y: [0, 60, -40, 0],
            scale: [1, 0.92, 1.12, 1],
          }}
          transition={{ duration: 22, repeat: Infinity, ease: 'easeInOut' }}
        />
        <motion.div
          className="aurora-blob blob-3"
          animate={{
            x: [0, 50, -60, 0],
            y: [0, 40, -50, 0],
            scale: [1, 1.08, 0.94, 1],
          }}
          transition={{ duration: 20, repeat: Infinity, ease: 'easeInOut' }}
        />
        <div className="aurora-grid" />
      </div>
      <div className="aurora-content">{children}</div>
    </div>
  )
}
