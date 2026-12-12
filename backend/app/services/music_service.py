import time
from pathlib import Path
from typing import Optional

import httpx

GDSTUDIO_API = "https://music-api.gdstudio.xyz/api.php"
OIAPI_163 = "https://oiapi.net/api/Music_163"
AUDIO_DIR = Path(__file__).resolve().parent.parent.parent / "data" / "audio"


async def _cache_audio_locally(client: httpx.AsyncClient, song_id: str, remote_url: str) -> Optional[str]:
    """将落雪音源解析出的外链音频缓存到本地 /audio/；若外链已失效（如403/404）返回 None 以继续尝试下一个音源"""
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    ext = "m4a" if ".m4a" in remote_url.lower() else "mp3"
    filename = f"music_{song_id}.{ext}"
    out_path = AUDIO_DIR / filename
    if out_path.exists() and out_path.stat().st_size > 10000:
        return f"/audio/{filename}"
    try:
        dl = await client.get(remote_url, timeout=20.0)
        if dl.status_code == 200 and len(dl.content) > 10000:
            ct = (dl.headers.get("content-type") or "").lower()
            if "mp4" in ct or "m4a" in ct or "aac" in ct:
                ext = "m4a"
                filename = f"music_{song_id}.{ext}"
                out_path = AUDIO_DIR / filename
            out_path.write_bytes(dl.content)
            return f"/audio/{filename}"
    except Exception:
        pass
    return None


async def search_and_resolve_music(query: str) -> Optional[dict]:
    """
    基于落雪聚合音源（feichangdao/latest.js）搜索歌曲并解析可播放音频 URL。
    优先使用 oiapi 网易云聚合，失败时回退到 gdstudio（星海源）。
    """
    q = query.strip()
    if not q:
        return None

    async with httpx.AsyncClient(timeout=12.0, follow_redirects=True) as client:
        # 1. 尝试 oiapi Music_163（一步返回歌曲名、歌手、封面与播放链接）
        try:
            resp = await client.get(OIAPI_163, params={"name": q, "n": 1})
            if resp.status_code == 200:
                payload = resp.json()
                data = payload.get("data") or {}
                url = data.get("url")
                if url and isinstance(url, str) and url.startswith("http"):
                    singers = data.get("singers") or []
                    artist = "、".join(s.get("name", "") for s in singers if s.get("name")) or "群星"
                    sid = str(data.get("id") or int(time.time()))
                    local_url = await _cache_audio_locally(client, sid, url)
                    if local_url:
                        return {
                            "id": sid,
                            "title": data.get("name") or q,
                            "artist": artist,
                            "url": local_url,
                            "cover": data.get("picurl") or "",
                            "source": "lx_oiapi_163",
                        }
        except Exception:
            pass

        # 2. 回退到 gdstudio（星海音源：先 search 再取 url）
        for src in ("netease", "kuwo"):
            try:
                s_resp = await client.get(
                    GDSTUDIO_API,
                    params={"types": "search", "source": src, "name": q, "count": 3},
                )
                if s_resp.status_code != 200:
                    continue
                items = s_resp.json()
                if not isinstance(items, list) or not items:
                    continue
                for item in items:
                    url_id = item.get("url_id") or item.get("id")
                    if not url_id:
                        continue
                    u_resp = await client.get(
                        GDSTUDIO_API,
                        params={"types": "url", "source": src, "id": url_id, "br": "320"},
                    )
                    if u_resp.status_code != 200:
                        continue
                    u_data = u_resp.json()
                    play_url = u_data.get("url")
                    if play_url and isinstance(play_url, str) and play_url.startswith("http"):
                        artists = item.get("artist") or []
                        artist_str = "、".join(artists) if isinstance(artists, list) else str(artists)
                        local_url = await _cache_audio_locally(client, str(url_id), play_url)
                        if local_url:
                            return {
                                "id": str(url_id),
                                "title": item.get("name") or q,
                                "artist": artist_str or "群星",
                                "url": local_url,
                                "cover": "",
                                "source": f"lx_gdstudio_{src}",
                            }
            except Exception:
                continue

    return None
