import React, { useEffect, useRef, useState } from 'react'

interface ShoalProps {
  words?: string[]
  density?: number
  fear?: number
  className?: string
  bgColor?: string
  particleColor?: string
}

interface Particle {
  x: number
  y: number
  vx: number
  vy: number
  tx: number
  ty: number
  size: number
  alpha: number
  hueShift: number
}

export const Shoal: React.FC<ShoalProps> = ({
  words = ['小伴AI', 'AI暖伴', '活在未来'],
  density = 1.35,
  fear = 1,
  className = '',
  bgColor = '#0f172a',
  particleColor = '#f8fafc',
}) => {
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const containerRef = useRef<HTMLDivElement>(null)
  const [wordIdx, setWordIdx] = useState(0)
  const [hasEntered, setHasEntered] = useState(false)
  const mouseRef = useRef({ x: -9999, y: -9999, active: false })
  const particlesRef = useRef<Particle[]>([])

  // Trigger dramatic fly-in from outside edges when first scrolled into view
  useEffect(() => {
    const el = containerRef.current
    if (!el) return
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting) {
          setHasEntered(true)
          observer.disconnect()
        }
      },
      { threshold: 0.25 },
    )
    observer.observe(el)
    return () => observer.disconnect()
  }, [])

  // Auto-cycle words smoothly
  useEffect(() => {
    if (!hasEntered || words.length <= 1) return
    const timer = window.setInterval(() => {
      particlesRef.current.forEach((p) => {
        p.vx += (Math.random() - 0.5) * 18
        p.vy += (Math.random() - 0.5) * 18
      })
      setWordIdx((i) => (i + 1) % words.length)
    }, 3600)
    return () => window.clearInterval(timer)
  }, [hasEntered, words.length])

  useEffect(() => {
    const canvas = canvasRef.current
    if (!canvas) return
    const ctx = canvas.getContext('2d')
    if (!ctx) return

    let animId = 0
    let width = 0
    let height = 0

    const sampleWordTargets = (text: string, w: number, h: number) => {
      const off = document.createElement('canvas')
      off.width = w
      off.height = h
      const octx = off.getContext('2d')
      if (!octx) return []

      const fontSize = Math.min(w * 0.22, h * 0.42, 210)
      octx.clearRect(0, 0, w, h)
      octx.fillStyle = '#ffffff'
      octx.textAlign = 'center'
      octx.textBaseline = 'middle'
      octx.font = `900 ${fontSize}px "PingFang SC", "Microsoft YaHei", -apple-system, sans-serif`
      octx.fillText(text, w / 2, h / 2)

      const img = octx.getImageData(0, 0, w, h).data
      const gap = Math.max(4, Math.round(7 / Math.max(0.6, density)))
      const pts: { x: number; y: number }[] = []
      for (let y = 0; y < h; y += gap) {
        for (let x = 0; x < w; x += gap) {
          const alpha = img[(y * w + x) * 4 + 3]
          if (alpha > 128) {
            pts.push({ x, y })
          }
        }
      }
      return pts
    }

    const rebuildParticles = (text: string) => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2)
      const rect = canvas.getBoundingClientRect()
      width = Math.max(320, Math.floor(rect.width))
      height = Math.max(240, Math.floor(rect.height))
      canvas.width = width * dpr
      canvas.height = height * dpr
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0)

      const targets = sampleWordTargets(text, width, height)
      const prev = particlesRef.current
      const next: Particle[] = targets.map((t, i) => {
        const old = prev.length > 0 ? prev[i % prev.length] : null
        let startX = 0
        let startY = 0
        if (old) {
          startX = old.x
          startY = old.y
        } else {
          // Spawn outside the 4 edges so particles swim in to form "小伴AI"
          const edge = i % 4
          if (edge === 0) { startX = -80 - Math.random() * 180; startY = Math.random() * height }
          else if (edge === 1) { startX = width + 80 + Math.random() * 180; startY = Math.random() * height }
          else if (edge === 2) { startX = Math.random() * width; startY = -80 - Math.random() * 160 }
          else { startX = Math.random() * width; startY = height + 80 + Math.random() * 160 }
        }
        return {
          x: startX,
          y: startY,
          vx: old ? old.vx : (Math.random() - 0.5) * 6,
          vy: old ? old.vy : (Math.random() - 0.5) * 6,
          tx: t.x,
          ty: t.y,
          size: 1.5 + (i % 3) * 0.55,
          alpha: 0.65 + (i % 4) * 0.08,
          hueShift: i % 5,
        }
      })
      particlesRef.current = next
    }

    if (hasEntered) {
      rebuildParticles(words[wordIdx % words.length])
    }

    const onResize = () => rebuildParticles(words[wordIdx % words.length])
    window.addEventListener('resize', onResize)

    const tick = () => {
      ctx.fillStyle = bgColor
      ctx.fillRect(0, 0, width, height)

      const mx = mouseRef.current.x
      const my = mouseRef.current.y
      const fearRadius = 110 * fear

      const parts = particlesRef.current
      for (let i = 0; i < parts.length; i++) {
        const p = parts[i]
        // Spring back to target letter position
        const dx = p.tx - p.x
        const dy = p.ty - p.y
        p.vx += dx * 0.045
        p.vy += dy * 0.045

        // Mouse repulsion ("shoal" scattering)
        if (mouseRef.current.active) {
          const mdx = p.x - mx
          const mdy = p.y - my
          const dist = Math.hypot(mdx, mdy)
          if (dist < fearRadius && dist > 0.1) {
            const force = ((fearRadius - dist) / fearRadius) * 4.2 * fear
            p.vx += (mdx / dist) * force
            p.vy += (mdy / dist) * force
          }
        }

        // Gentle organic drift
        p.vx *= 0.84
        p.vy *= 0.84
        p.x += p.vx
        p.y += p.vy

        ctx.globalAlpha = p.alpha
        ctx.fillStyle =
          p.hueShift === 0
            ? '#fb923c'
            : p.hueShift === 1
              ? '#38bdf8'
              : particleColor
        ctx.beginPath()
        ctx.arc(p.x, p.y, p.size, 0, Math.PI * 2)
        ctx.fill()
      }
      ctx.globalAlpha = 1
      animId = requestAnimationFrame(tick)
    }

    animId = requestAnimationFrame(tick)

    return () => {
      cancelAnimationFrame(animId)
      window.removeEventListener('resize', onResize)
    }
  }, [words, wordIdx, density, fear, bgColor, particleColor, hasEntered])

  return (
    <div
      ref={containerRef}
      className={`shoal-stage ${className}`}
      onMouseMove={(e) => {
        const rect = e.currentTarget.getBoundingClientRect()
        mouseRef.current = {
          x: e.clientX - rect.left,
          y: e.clientY - rect.top,
          active: true,
        }
      }}
      onMouseLeave={() => {
        mouseRef.current.active = false
      }}
      onClick={() => {
        // Scatter particles outward and advance to next word
        particlesRef.current.forEach((p) => {
          p.vx += (Math.random() - 0.5) * 26
          p.vy += (Math.random() - 0.5) * 26
        })
        setWordIdx((i) => (i + 1) % words.length)
      }}
      title="移动鼠标穿过粒子，或点击切换词组"
    >
      <canvas ref={canvasRef} className="shoal-canvas" />
      <div className="shoal-overlay">
        <div className="shoal-row">
          <span className="shoal-kicker">AI 暖伴 · 超级智能体</span>
          <span className="shoal-meta">赛道 B · 银发经济</span>
        </div>
        <div className="shoal-row bottom">
          <span className="shoal-hint">移动鼠标惊散粒子群，点击屏幕切换「小伴AI / AI暖伴 / 活在未来」</span>
          <span className="shoal-index">No. {String(wordIdx + 1).padStart(2, '0')}</span>
        </div>
      </div>
    </div>
  )
}
