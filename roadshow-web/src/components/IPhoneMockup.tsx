import React, { useEffect, useState } from 'react'
import { AnimatePresence, motion } from 'framer-motion'

interface IPhoneVariant {
  key: string
  label: string
}

interface IPhoneMockupProps {
  screenshotKey: string
  controlledKey?: string
  title: string
  subtitle: string
  fallbackContent: React.ReactNode
  variants?: IPhoneVariant[]
  onSelectVariant?: (key: string) => void
}

export const IPhoneMockup: React.FC<IPhoneMockupProps> = ({
  screenshotKey,
  controlledKey,
  title,
  subtitle,
  fallbackContent,
  variants,
  onSelectVariant,
}) => {
  const [internalKey, setInternalKey] = useState(screenshotKey)
  const activeKey = controlledKey ?? internalKey
  const candidates = [
    `${import.meta.env.BASE_URL}screenshots/${activeKey}.jpg`,
    `${import.meta.env.BASE_URL}screenshots/${activeKey}.png`,
    `${import.meta.env.BASE_URL}screenshots/${activeKey}.jpeg`,
  ]
  const [tryIdx, setTryIdx] = useState(0)
  const [hasEverLoaded, setHasEverLoaded] = useState(false)

  // Preload all variant screenshots so scrolling switches with 0ms latency
  useEffect(() => {
    variants?.forEach((v) => {
      const img = new Image()
      img.src = `${import.meta.env.BASE_URL}screenshots/${v.key}.jpg`
    })
  }, [variants])

  useEffect(() => {
    setTryIdx(0)
  }, [activeKey])

  const handleSelectVariant = (key: string) => {
    if (key === activeKey) return
    setInternalKey(key)
    onSelectVariant?.(key)
  }

  const handleImgError = () => {
    if (tryIdx < candidates.length - 1) {
      setTryIdx((i) => i + 1)
    } else {
      setTryIdx(candidates.length)
    }
  }

  return (
    <motion.div
      className="iphone-wrap"
      initial={{ opacity: 0, y: 28, scale: 0.96 }}
      whileInView={{ opacity: 1, y: 0, scale: 1 }}
      viewport={{ once: false, amount: 0.2 }}
      transition={{ duration: 0.65, ease: [0.22, 1, 0.36, 1] }}
      whileHover={{ y: -4 }}
    >
      <div className="iphone-frame">
        {!hasEverLoaded && <div className="iphone-island" />}
        <div className="iphone-screen">
          {!hasEverLoaded && fallbackContent}
          <AnimatePresence mode="sync" initial={false}>
            {tryIdx < candidates.length && (
              <motion.img
                key={activeKey}
                src={candidates[tryIdx]}
                alt={title}
                className="iphone-shot-img iphone-shot-animated"
                initial={{ opacity: 0, y: 20, scale: 0.97 }}
                animate={{ opacity: 1, y: 0, scale: 1 }}
                exit={{ opacity: 0, y: -16, scale: 0.98 }}
                transition={{ duration: 0.38, ease: [0.22, 1, 0.36, 1] }}
                onLoad={() => setHasEverLoaded(true)}
                onError={handleImgError}
              />
            )}
          </AnimatePresence>
        </div>
      </div>
      <div className="iphone-caption">
        <div className="iphone-caption-title">{title}</div>
        <div className="iphone-caption-sub">{subtitle}</div>
      </div>
      {variants && variants.length > 1 && (
        <div className="iphone-variants" role="tablist" aria-label={`${title}截图切换`}>
          {variants.map((v) => (
            <button
              key={v.key}
              type="button"
              className={`iphone-variant-pill ${activeKey === v.key ? 'active' : ''}`}
              onClick={() => handleSelectVariant(v.key)}
            >
              {v.label}
            </button>
          ))}
        </div>
      )}
    </motion.div>
  )
}
