import React from 'react'

interface MarqueeItem {
  tag: string
  text: string
  tone: 'warm' | 'sky' | 'mint' | 'rose'
}

const ITEMS_ROW_1: MarqueeItem[] = [
  { tag: '情感呼唤', text: '“我想我孙子了” → 自动拨通外孙小宇', tone: 'warm' },
  { tag: 'AI 识图', text: '“看不清药上的字” → 自动唤起相机识字播报', tone: 'sky' },
  { tag: '跌倒守护', text: 'CoreMotion 疑似跌倒 → 护工端 3 秒定位预警', tone: 'rose' },
  { tag: '家人传话', text: '“明天下午来看您” → 小伴自动语音温柔播报', tone: 'mint' },
  { tag: '戏曲点播', text: '“放段越剧《梁祝》” → 说话自动暂停，说完续播', tone: 'warm' },
]

const ITEMS_ROW_2: MarqueeItem[] = [
  { tag: '护工群管', text: '@全部老人 发布体检提醒 · 回执自动汇总工作台', tone: 'sky' },
  { tag: '主动关怀', text: '“今天吃药了吗？有烦心事吗？” 每日主动问候', tone: 'mint' },
  { tag: '体征解析', text: '血压 125/75 · 血糖 6.1 → AI 一键生成健康建议', tone: 'warm' },
  { tag: '记忆沉淀', text: 'SQLite 持久化记忆 · 越聊越懂长辈作息与喜好', tone: 'sky' },
  { tag: '亲情连线', text: '视频看望 + 实时定位 + 关怀日报，远方也安心', tone: 'rose' },
]

function MarqueeTrack({ items, reverse = false }: { items: MarqueeItem[]; reverse?: boolean }) {
  const doubled = [...items, ...items]
  return (
    <div className={`marquee-track ${reverse ? 'reverse' : ''}`}>
      {doubled.map((item, idx) => (
        <div key={idx} className={`marquee-pill tone-${item.tone}`}>
          <span className="marquee-tag">{item.tag}</span>
          <span className="marquee-text">{item.text}</span>
        </div>
      ))}
    </div>
  )
}

export const ScenarioMarquee: React.FC = () => {
  return (
    <div className="marquee-shell" aria-label="真实暖心场景流">
      <MarqueeTrack items={ITEMS_ROW_1} />
      <MarqueeTrack items={ITEMS_ROW_2} reverse />
    </div>
  )
}
