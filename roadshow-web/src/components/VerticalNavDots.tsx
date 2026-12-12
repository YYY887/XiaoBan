import React from 'react'
import type { DockSlideItem } from './FloatingDock'

interface VerticalNavDotsProps {
  items: DockSlideItem[]
  activeIndex: number
  onSelect: (index: number) => void
}

export const VerticalNavDots: React.FC<VerticalNavDotsProps> = ({
  items,
  activeIndex,
  onSelect,
}) => {
  return (
    <nav className="vnav-dots" aria-label="章节快速导航">
      {items.map((item, idx) => (
        <button
          key={item.id}
          type="button"
          className={`vnav-dot-btn ${idx === activeIndex ? 'active' : ''}`}
          onClick={() => onSelect(idx)}
          aria-label={`${idx + 1}. ${item.label}`}
        >
          <span className="vnav-dot-label">
            {String(idx + 1).padStart(2, '0')} · {item.label}
          </span>
          <span className="vnav-dot-pip" />
        </button>
      ))}
    </nav>
  )
}
