import React, { useEffect } from 'react'
import { AnimatePresence, motion } from 'framer-motion'
import { X } from 'lucide-react'

export interface LightboxImage {
  src: string
  title?: string
  subtitle?: string
  isPhone?: boolean
}

interface ImageLightboxProps {
  image: LightboxImage | null
  onClose: () => void
}

export const ImageLightbox: React.FC<ImageLightboxProps> = ({ image, onClose }) => {
  useEffect(() => {
    if (!image) return
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
    }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  }, [image, onClose])

  return (
    <AnimatePresence>
      {image && (
        <motion.div
          className="lightbox-backdrop"
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          transition={{ duration: 0.22 }}
          onClick={onClose}
          role="dialog"
          aria-modal="true"
          aria-label={image.title ?? '图片放大预览'}
        >
          <motion.div
            className={`lightbox-dialog ${image.isPhone ? 'phone' : 'photo'}`}
            initial={{ opacity: 0, scale: 0.9, y: 18 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.92, y: 12 }}
            transition={{ type: 'spring', stiffness: 320, damping: 28 }}
            onClick={(e) => e.stopPropagation()}
          >
            <button
              type="button"
              className="lightbox-close"
              onClick={onClose}
              aria-label="关闭预览"
            >
              <X size={18} />
            </button>

            <div className={`lightbox-media ${image.isPhone ? 'phone' : ''}`}>
              <img src={image.src} alt={image.title ?? '预览图'} />
            </div>

            {(image.title || image.subtitle) && (
              <div className="lightbox-caption">
                {image.title && <div className="lightbox-title">{image.title}</div>}
                {image.subtitle && <div className="lightbox-sub">{image.subtitle}</div>}
              </div>
            )}
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>
  )
}
