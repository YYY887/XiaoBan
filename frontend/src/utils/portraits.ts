export function getPortraitUrl(idOrKey?: string | null): string | null {
  switch (idOrKey) {
    case 'elder_zhang':
    case '张阿姨':
      return '/avatars/elder_zhang.jpg'
    case 'elder_wang':
    case '王爷爷':
      return '/avatars/elder_wang.jpg'
    case 'elder_li':
    case '李奶奶':
      return '/avatars/elder_li.jpg'
    case 'caregiver':
    case '小李护理员':
      return '/avatars/caregiver_li.jpg'
    case 'family':
    case '外孙小宇':
      return '/avatars/family_xiaoyu.jpg'
    default:
      return null
  }
}

let ringtoneAudio: HTMLAudioElement | null = null

export function startCustomRingtone() {
  if (ringtoneAudio) return
  try {
    const a = new Audio('/ringtone.mp3')
    a.loop = true
    a.play().catch(() => {})
    ringtoneAudio = a
  } catch {
    // ignore
  }
}

export function stopCustomRingtone() {
  if (ringtoneAudio) {
    ringtoneAudio.pause()
    ringtoneAudio.currentTime = 0
    ringtoneAudio = null
  }
}
