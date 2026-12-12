import React, { useEffect, useRef, useState } from 'react'
import { motion, useScroll } from 'framer-motion'
import { BlurText } from './BlurText'
import type { LightboxImage } from './ImageLightbox'
import { PhoneCardStack } from './PhoneCardStack'

export interface ShowcaseStep {
  id: string
  num: string
  badge: string
  title: string
  desc: string
  screenshotKey: string
  phoneTitle: string
  phoneSubtitle: string
}

interface ProgressiveShowcaseProps {
  kicker: string
  title: string
  steps: ShowcaseStep[]
  fallbackContent?: React.ReactNode
  onZoomImage?: (img: LightboxImage) => void
}

export const ProgressiveShowcase: React.FC<ProgressiveShowcaseProps> = ({
  kicker,
  title,
  steps,
  onZoomImage,
}) => {
  const containerRef = useRef<HTMLDivElement>(null)
  const [activeIdx, setActiveIdx] = useState(0)
  const lockTimerRef = useRef<number | null>(null)
  const isLockedRef = useRef(false)

  const { scrollYProgress } = useScroll({
    target: containerRef,
    offset: ['start start', 'end end'],
  })

  useEffect(() => {
    const unsub = scrollYProgress.on('change', (v) => {
      if (isLockedRef.current) return
      const idx = Math.min(steps.length - 1, Math.max(0, Math.floor(v * steps.length * 0.999)))
      setActiveIdx(idx)
    })
    return () => {
      unsub()
      if (lockTimerRef.current) window.clearTimeout(lockTimerRef.current)
    }
  }, [scrollYProgress, steps.length])

  const jumpToStep = (idx: number) => {
    const clamped = Math.max(0, Math.min(steps.length - 1, idx))
    setActiveIdx(clamped)
    isLockedRef.current = true
    if (lockTimerRef.current) window.clearTimeout(lockTimerRef.current)
    lockTimerRef.current = window.setTimeout(() => {
      isLockedRef.current = false
    }, 550)

    const el = containerRef.current
    if (!el) return
    const rect = el.getBoundingClientRect()
    const containerTop = window.scrollY + rect.top
    const scrollable = Math.max(1, el.offsetHeight - window.innerHeight)
    const targetProgress = (clamped + 0.5) / steps.length
    window.scrollTo({
      top: containerTop + scrollable * Math.min(0.96, targetProgress),
      behavior: 'smooth',
    })
  }

  const currentIdx = activeIdx

  return (
    <div ref={containerRef} className="prog-showcase-outer">
      <div className="prog-showcase-sticky">
        <div className="slide-canvas">
          <div className="slide-inner">
            <div className="slide-header-row">
              <div className="slide-header">
                <span className="slide-kicker">{kicker}</span>
                <h2 className="slide-title"><BlurText text={title} /></h2>
              </div>
              <div className="prog-scroll-hint">
                <span>下滑自动切换</span>
                <strong>{String(currentIdx + 1).padStart(2, '0')} / {String(steps.length).padStart(2, '0')}</strong>
              </div>
            </div>

            <div className="prog-layout">
              <div className="prog-phone-col">
                <PhoneCardStack
                  items={steps.map((s) => ({
                    id: s.id,
                    num: s.num,
                    screenshotKey: s.screenshotKey,
                    title: s.phoneTitle,
                    subtitle: s.phoneSubtitle,
                  }))}
                  activeIndex={currentIdx}
                  onSelectIndex={jumpToStep}
                  onZoom={(item) =>
                    onZoomImage?.({
                      src: `${import.meta.env.BASE_URL}screenshots/${item.screenshotKey}.jpg`,
                      title: item.title,
                      subtitle: item.subtitle,
                      isPhone: true,
                    })
                  }
                />
              </div>

              <div className="prog-steps-col">
                {steps.map((step, idx) => {
                  const isActive = idx === currentIdx
                  const isPassed = idx < currentIdx
                  return (
                    <motion.button
                      key={step.id}
                      type="button"
                      onClick={() => jumpToStep(idx)}
                      className={`prog-step-card ${isActive ? 'active' : ''} ${isPassed ? 'passed' : ''}`}
                      whileHover={{ x: 4 }}
                      transition={{ duration: 0.2 }}
                    >
                      <div className="prog-step-rail">
                        <span className="prog-step-dot">{step.num}</span>
                        {idx < steps.length - 1 && <span className="prog-step-line" />}
                      </div>
                      <div className="prog-step-content">
                        <div className="prog-step-top">
                          <span className="prog-step-badge">{step.badge}</span>
                          {isActive && <span className="prog-step-live">当前展示</span>}
                        </div>
                        <div className="prog-step-title">{step.title}</div>
                        <div className="prog-step-desc">{step.desc}</div>
                      </div>
                    </motion.button>
                  )
                })}
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  )
}
