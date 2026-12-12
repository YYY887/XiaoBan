import React from 'react'
import { motion } from 'framer-motion'
import { ChevronLeft, ChevronRight, Maximize2 } from 'lucide-react'

export interface PhoneStackItem {
  id: string
  num: string
  screenshotKey: string
  title: string
  subtitle: string
}

interface PhoneCardStackProps {
  items: PhoneStackItem[]
  activeIndex: number
  onSelectIndex: (index: number) => void
  onZoom?: (item: PhoneStackItem) => void
}

export const PhoneCardStack: React.FC<PhoneCardStackProps> = ({
  items,
  activeIndex,
  onSelectIndex,
  onZoom,
}) => {
  const count = items.length
  if (count === 0) return null

  const goNext = () => onSelectIndex(Math.min(count - 1, activeIndex + 1))
  const goPrev = () => onSelectIndex(Math.max(0, activeIndex - 1))

  const activeItem = items[activeIndex] ?? items[0]

  return (
    <div className="phone-stack-wrap">
      <div className="phone-stack-stage">
        {items.map((item, idx) => {
          const offset = idx - activeIndex
          const abs = Math.abs(offset)
          const isActive = offset === 0
          const isVisible = abs <= 2

          const translateX = offset * 82
          const translateY = abs * 14
          const rotate = offset * 6.5
          const scale = isActive ? 1 : Math.max(0.76, 1 - abs * 0.12)
          const zIndex = 10 - abs
          const opacity = !isVisible ? 0 : isActive ? 1 : Math.max(0.48, 1 - abs * 0.25)

          return (
            <motion.div
              key={item.id}
              initial={false}
              animate={{
                x: translateX,
                y: translateY,
                rotate,
                scale,
                opacity,
                zIndex,
              }}
              transition={{
                type: 'spring',
                stiffness: 270,
                damping: 26,
              }}
              drag={isActive ? 'x' : false}
              dragConstraints={{ left: 0, right: 0 }}
              dragElastic={0.35}
              onDragEnd={(_, info) => {
                if (info.offset.x < -50 || info.velocity.x < -280) {
                  goNext()
                } else if (info.offset.x > 50 || info.velocity.x > 280) {
                  goPrev()
                }
              }}
              whileHover={isActive ? { y: -6 } : { y: translateY - 6 }}
              onClick={() => {
                if (isActive) {
                  onZoom?.(item)
                } else {
                  onSelectIndex(idx)
                }
              }}
              style={{ zIndex }}
              className={`phone-stack-card ${isActive ? 'active' : ''}`}
            >
              <div className="iphone-frame stack-frame">
                <div className="iphone-screen">
                  <img
                    src={`${import.meta.env.BASE_URL}screenshots/${item.screenshotKey}.jpg`}
                    alt={item.title}
                    className="iphone-shot-img"
                    draggable={false}
                  />
                  {isActive && onZoom && (
                    <span className="stack-zoom-hint">
                      <Maximize2 size={12} /> 点击放大预览
                    </span>
                  )}
                </div>
              </div>
            </motion.div>
          )
        })}
      </div>

      <div className="phone-stack-footer">
        <button
          type="button"
          className="stack-arrow-btn"
          onClick={goPrev}
          aria-label="上一张截图"
        >
          <ChevronLeft size={16} />
        </button>
        <div className="iphone-caption">
          <div className="iphone-caption-title">{activeItem.title}</div>
          <div className="iphone-caption-sub">{activeItem.subtitle}</div>
        </div>
        <button
          type="button"
          className="stack-arrow-btn"
          onClick={goNext}
          aria-label="下一张截图"
        >
          <ChevronRight size={16} />
        </button>
      </div>

      <div className="iphone-variants" role="tablist">
        {items.map((item, idx) => (
          <button
            key={item.id}
            type="button"
            className={`iphone-variant-pill ${idx === activeIndex ? 'active' : ''}`}
            onClick={() => onSelectIndex(idx)}
          >
            {item.num}
          </button>
        ))}
      </div>
    </div>
  )
}
