import React, { useRef } from 'react'
import { motion, useMotionValue, useSpring, useTransform, type MotionValue } from 'framer-motion'
import { ChevronLeft, ChevronRight, Maximize2, Minimize2 } from 'lucide-react'

export interface DockSlideItem {
  id: number
  label: string
  icon: React.ReactNode
}

interface FloatingDockProps {
  items: DockSlideItem[]
  activeIndex: number
  onSelect: (index: number) => void
  onPrev: () => void
  onNext: () => void
  isFullscreen: boolean
  onToggleFullscreen: () => void
}

function DockIconButton({
  item,
  index,
  active,
  mouseX,
  onClick,
}: {
  item: DockSlideItem
  index: number
  active: boolean
  mouseX: MotionValue<number>
  onClick: () => void
}) {
  const ref = useRef<HTMLButtonElement>(null)
  const distance = useTransform(mouseX, (val) => {
    const bounds = ref.current?.getBoundingClientRect() ?? { x: 0, width: 0 }
    return val - bounds.x - bounds.width / 2
  })
  const widthSync = useTransform(distance, [-120, 0, 120], [40, 58, 40])
  const width = useSpring(widthSync, { mass: 0.12, stiffness: 190, damping: 14 })

  return (
    <motion.button
      ref={ref}
      style={{ width, height: width }}
      onClick={onClick}
      className={`dock-item ${active ? 'active' : ''}`}
      title={`${index + 1}. ${item.label}`}
    >
      <span className="dock-tooltip">{index + 1}. {item.label}</span>
      <span className="dock-icon">{item.icon}</span>
      {active && <span className="dock-active-dot" />}
    </motion.button>
  )
}

export const FloatingDock: React.FC<FloatingDockProps> = ({
  items,
  activeIndex,
  onSelect,
  onPrev,
  onNext,
  isFullscreen,
  onToggleFullscreen,
}) => {
  const mouseX = useMotionValue(Infinity)

  return (
    <div className="dock-wrapper">
      <div
        className="dock-bar"
        onMouseMove={(e) => mouseX.set(e.pageX)}
        onMouseLeave={() => mouseX.set(Infinity)}
      >
        <button
          className="dock-nav-btn"
          onClick={onPrev}
          disabled={activeIndex === 0}
          title="上一页 (←)"
        >
          <ChevronLeft size={18} />
        </button>

        <div className="dock-divider" />

        <div className="dock-items-row">
          {items.map((item, idx) => (
            <DockIconButton
              key={item.id}
              item={item}
              index={idx}
              active={idx === activeIndex}
              mouseX={mouseX}
              onClick={() => onSelect(idx)}
            />
          ))}
        </div>

        <div className="dock-divider" />

        <button
          className="dock-nav-btn"
          onClick={onNext}
          disabled={activeIndex === items.length - 1}
          title="下一页 (→ / Space)"
        >
          <ChevronRight size={18} />
        </button>

        <button
          className="dock-nav-btn"
          onClick={onToggleFullscreen}
          title={isFullscreen ? '退出全屏' : '全屏路演'}
        >
          {isFullscreen ? <Minimize2 size={16} /> : <Maximize2 size={16} />}
        </button>
      </div>
    </div>
  )
}
