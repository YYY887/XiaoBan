import React, { useEffect, useState } from 'react'

interface CountUpProps {
  to: number
  suffix?: string
  prefix?: string
  durationMs?: number
  decimals?: number
}

export const CountUp: React.FC<CountUpProps> = ({
  to,
  suffix = '',
  prefix = '',
  durationMs = 1100,
  decimals = 0,
}) => {
  const [val, setVal] = useState(0)

  useEffect(() => {
    let raf = 0
    const start = performance.now()
    const step = (now: number) => {
      const p = Math.min(1, (now - start) / durationMs)
      const eased = 1 - Math.pow(1 - p, 3)
      setVal(to * eased)
      if (p < 1) raf = requestAnimationFrame(step)
    }
    raf = requestAnimationFrame(step)
    return () => cancelAnimationFrame(raf)
  }, [to, durationMs])

  return (
    <span>
      {prefix}
      {val.toFixed(decimals)}
      {suffix}
    </span>
  )
}
