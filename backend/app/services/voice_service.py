import base64
import uuid
from pathlib import Path
from typing import Optional

import edge_tts
import httpx

from app.config import settings

AUDIO_DIR = Path(__file__).resolve().parent.parent.parent / "data" / "audio"


async def synthesize_speech(text: str, rate: Optional[str] = None) -> Optional[str]:
    """
    将文本合成为音频并返回静态访问路径 `/audio/<filename>`。
    支持：
    1. mimo (小米 MiMo-V2.5-TTS)
    2. openai (/audio/speech)
    3. edge (微软 Edge-TTS 兜底)
    """
    clean_text = text.strip()
    if not clean_text:
        return None

    AUDIO_DIR.mkdir(parents=True, exist_ok=True)

    # 0. 豆包实时语音大模型 TTS (SayHello -> 24kHz PCM WAV，甜美桃子音色)
    if settings.TTS_PROVIDER == "doubao" and settings.DOUBAO_APP_ID and settings.DOUBAO_ACCESS_TOKEN:
        try:
            import asyncio
            import io
            import json
            import wave
            import websockets
            from app.services.doubao_realtime import DOUBAO_WS_URL, pack_frame, parse_frame

            headers = {
                "X-Api-App-ID": settings.DOUBAO_APP_ID,
                "X-Api-Access-Key": settings.DOUBAO_ACCESS_TOKEN,
                "X-Api-Resource-Id": "volc.speech.dialog",
                "X-Api-App-Key": settings.DOUBAO_APP_KEY or "PlgvMymc7f3tQnJ6",
                "X-Api-Connect-Id": str(uuid.uuid4()),
            }
            sid = str(uuid.uuid4())
            pcm_chunks: list[bytes] = []
            async with websockets.connect(DOUBAO_WS_URL, additional_headers=headers) as ws:
                await ws.send(pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 1, None, b"{}"))
                await ws.recv()
                sess_cfg = {
                    "asr": {"extra": {"end_smooth_window_ms": 1500}},
                    "tts": {
                        "speaker": settings.DOUBAO_REALTIME_SPEAKER or "multi_female_tianmeitaozi_v3_uranus_bigtts",
                        "audio_config": {"channel": 1, "format": "pcm_s16le", "sample_rate": 24000},
                    },
                    "dialog": {"bot_name": "小伴", "system_role": "你是小伴。", "extra": {"model": "O"}},
                }
                await ws.send(pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 100, sid, json.dumps(sess_cfg).encode("utf-8")))
                await ws.recv()
                await ws.send(pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 300, sid, json.dumps({"content": clean_text}).encode("utf-8")))
                while True:
                    raw = await asyncio.wait_for(ws.recv(), timeout=8.0)
                    mt, ev, _s, _sr, pl = parse_frame(raw)
                    if mt == 0b1011 and ev == 352 and pl:
                        pcm_chunks.append(pl)
                    elif ev in (359, 559):
                        break
                try:
                    await ws.send(pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 102, sid, b"{}"))
                    await ws.send(pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 2, None, b"{}"))
                except Exception:
                    pass
            if pcm_chunks:
                buf = io.BytesIO()
                with wave.open(buf, "wb") as wf:
                    wf.setnchannels(1)
                    wf.setsampwidth(2)
                    wf.setframerate(24000)
                    wf.writeframes(b"".join(pcm_chunks))
                filename = f"{uuid.uuid4().hex[:12]}.wav"
                (AUDIO_DIR / filename).write_bytes(buf.getvalue())
                return f"/audio/{filename}"
        except Exception:
            pass  # 回退到 mimo 或 edge-tts

    # 1. 小米 MiMo TTS
    if settings.TTS_PROVIDER == "mimo" and (settings.TTS_API_KEY or settings.AI_API_KEY):
        api_key = settings.TTS_API_KEY or settings.AI_API_KEY
        base_url = (settings.TTS_BASE_URL or settings.AI_BASE_URL).rstrip("/")
        try:
            async with httpx.AsyncClient(timeout=30.0) as client:
                resp = await client.post(
                    f"{base_url}/chat/completions",
                    headers={
                        "Authorization": f"Bearer {api_key}",
                        "Content-Type": "application/json",
                    },
                    json={
                        "model": settings.TTS_MODEL or "mimo-v2.5-tts",
                        "messages": [
                            {
                                "role": "user",
                                "content": "请用甜美、亲切、像贴心小孙女一样温暖的年轻女声，语速稍慢、吐字清晰自然地跟长辈说话。",
                            },
                            {"role": "assistant", "content": clean_text},
                        ],
                        "audio": {
                            "format": "wav",
                            "voice": settings.TTS_VOICE or "mimo_default",
                        },
                    },
                )
                if resp.status_code == 200:
                    data = resp.json()
                    b64_audio = data["choices"][0]["message"].get("audio", {}).get("data")
                    if b64_audio:
                        filename = f"{uuid.uuid4().hex[:12]}.wav"
                        (AUDIO_DIR / filename).write_bytes(base64.b64decode(b64_audio))
                        return f"/audio/{filename}"
        except Exception:
            pass  # 回退到 edge-tts

    # 2. OpenAI 兼容 /audio/speech
    if settings.TTS_PROVIDER == "openai" and (settings.TTS_API_KEY or settings.AI_API_KEY):
        api_key = settings.TTS_API_KEY or settings.AI_API_KEY
        base_url = (settings.TTS_BASE_URL or settings.AI_BASE_URL).rstrip("/")
        try:
            async with httpx.AsyncClient(timeout=20.0) as client:
                resp = await client.post(
                    f"{base_url}/audio/speech",
                    headers={"Authorization": f"Bearer {api_key}"},
                    json={
                        "model": settings.TTS_MODEL,
                        "input": clean_text,
                        "voice": settings.TTS_VOICE or "alloy",
                        "speed": 0.85,
                    },
                )
                if resp.status_code == 200:
                    filename = f"{uuid.uuid4().hex[:12]}.mp3"
                    (AUDIO_DIR / filename).write_bytes(resp.content)
                    return f"/audio/{filename}"
        except Exception:
            pass

    # 3. 兜底 edge-tts 中文温暖女声
    try:
        filename = f"{uuid.uuid4().hex[:12]}.mp3"
        out_path = AUDIO_DIR / filename
        voice = settings.TTS_VOICE if settings.TTS_VOICE.startswith("zh-") else "zh-CN-XiaoxiaoNeural"
        speech_rate = rate or settings.TTS_RATE or "-15%"
        communicate = edge_tts.Communicate(clean_text, voice=voice, rate=speech_rate)
        await communicate.save(str(out_path))
        return f"/audio/{filename}"
    except Exception:
        return None


async def transcribe_audio(file_bytes: bytes, filename: str = "voice.wav") -> dict:
    """
    语音识别 ASR：
    支持小米 MiMo-V2.5-ASR (/chat/completions input_audio) 及 OpenAI /audio/transcriptions。
    """
    api_key = settings.ASR_API_KEY or settings.AI_API_KEY
    if not api_key:
        return {
            "ok": False,
            "fallback": "browser_speech",
            "text": "",
            "message": "未配置云端 ASR Key",
        }

    base_url = (settings.ASR_BASE_URL or settings.AI_BASE_URL).rstrip("/")
    ext = Path(filename).suffix.lstrip(".").lower() or "wav"
    if ext not in ("wav", "mp3", "webm", "ogg", "m4a"):
        ext = "wav"

    # 0. 豆包 / 火山引擎一键语音识别 ASR (openspeech.bytedance.com)
    if settings.ASR_PROVIDER == "doubao" and settings.DOUBAO_APP_ID and settings.DOUBAO_ACCESS_TOKEN:
        try:
            async with httpx.AsyncClient(timeout=25.0) as client:
                resp = await client.post(
                    "https://openspeech.bytedance.com/api/v1/auc/submit",
                    headers={
                        "Authorization": f"Bearer; {settings.DOUBAO_ACCESS_TOKEN}",
                        "X-Api-App-Key": settings.DOUBAO_APP_ID,
                        "X-Api-Access-Key": settings.DOUBAO_ACCESS_TOKEN,
                        "X-Api-Resource-Id": "volc.bigasr.auc_turbo",
                        "X-Api-Request-Id": uuid.uuid4().hex,
                        "Content-Type": "application/json",
                    },
                    json={
                        "user": {"uid": "ainuanban_elder"},
                        "audio": {"format": ext, "data": base64.b64encode(file_bytes).decode("utf-8")},
                        "request": {"model_name": "bigmodel"},
                    },
                )
                if resp.status_code == 200:
                    data = resp.json()
                    text = data.get("result", {}).get("text", "").strip()
                    if text:
                        return {"ok": True, "text": text}
        except Exception:
            pass

    # 1. 小米 MiMo-V2.5-ASR
    if settings.ASR_PROVIDER == "mimo" or "xiaomimimo.com" in base_url:
        try:
            b64 = base64.b64encode(file_bytes).decode("utf-8")
            async with httpx.AsyncClient(timeout=30.0) as client:
                resp = await client.post(
                    f"{base_url}/chat/completions",
                    headers={
                        "Authorization": f"Bearer {api_key}",
                        "Content-Type": "application/json",
                    },
                    json={
                        "model": settings.ASR_MODEL or "mimo-v2.5-asr",
                        "messages": [
                            {
                                "role": "user",
                                "content": [
                                    {
                                        "type": "input_audio",
                                        "input_audio": {"data": f"data:audio/{ext};base64,{b64}"},
                                    }
                                ],
                            }
                        ],
                        "asr_options": {"language": "zh"},
                    },
                )
                if resp.status_code == 200:
                    text = resp.json()["choices"][0]["message"]["content"].strip()
                    return {"ok": True, "text": text}
                return {"ok": False, "text": "", "message": f"MiMo ASR 返回 {resp.status_code}: {resp.text[:200]}"}
        except Exception as e:
            return {"ok": False, "text": "", "message": str(e)}

    # 2. OpenAI Whisper 兼容
    try:
        async with httpx.AsyncClient(timeout=25.0) as client:
            files = {"file": (filename, file_bytes, f"audio/{ext}")}
            data = {"model": settings.ASR_MODEL, "language": "zh"}
            resp = await client.post(
                f"{base_url}/audio/transcriptions",
                headers={"Authorization": f"Bearer {api_key}"},
                files=files,
                data=data,
            )
            if resp.status_code == 200:
                payload = resp.json()
                return {"ok": True, "text": payload.get("text", "").strip()}
            return {"ok": False, "text": "", "message": f"ASR 接口返回 {resp.status_code}"}
    except Exception as e:
        return {"ok": False, "text": "", "message": str(e)}
