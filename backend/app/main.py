from pathlib import Path
from typing import Dict, Optional

from fastapi import FastAPI, File, Form, HTTPException, Request, UploadFile, WebSocket, WebSocketDisconnect
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import RedirectResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from app import store
from app.config import apply_provider_preset, settings
from app.models import (
    CaregiverCommandRequest,
    ChatRequest,
    MemoryUpsertRequest,
    ProactiveRequest,
    ReminderCreateRequest,
    RuntimeConfigUpdate,
)
from app.services.ai_service import (
    analyze_elder_image,
    analyze_elder_vitals,
    execute_caregiver_command,
    generate_proactive_message,
    process_elder_message,
)
from app.services.voice_service import AUDIO_DIR, synthesize_speech, transcribe_audio

app = FastAPI(title="AI 暖伴 - 伴老智能体后端", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

AUDIO_DIR.mkdir(parents=True, exist_ok=True)
app.mount("/audio", StaticFiles(directory=str(AUDIO_DIR)), name="audio")


@app.on_event("startup")
def startup() -> None:
    store.init_db()


@app.get("/api/health")
def health():
    return {
        "status": "ok",
        "ai_mode": "llm_api" if settings.AI_API_KEY else "demo_engine",
        "tts_provider": settings.TTS_PROVIDER,
    }


@app.get("/api/config")
def get_config():
    return {
        "ai_provider": settings.AI_PROVIDER,
        "ai_configured": bool(settings.AI_API_KEY),
        "ai_base_url": settings.AI_BASE_URL,
        "ai_model": settings.AI_MODEL,
        "asr_provider": settings.ASR_PROVIDER,
        "asr_configured": bool(settings.ASR_API_KEY or settings.AI_API_KEY or settings.DOUBAO_ACCESS_TOKEN),
        "tts_provider": settings.TTS_PROVIDER,
        "tts_voice": settings.TTS_VOICE,
        "tts_rate": settings.TTS_RATE,
        "doubao_configured": bool(settings.DOUBAO_APP_ID and settings.DOUBAO_ACCESS_TOKEN),
    }


@app.post("/api/config/preset/{provider}")
def switch_provider_preset(provider: str):
    p = provider.strip().lower()
    if p not in ("mimo", "doubao"):
        raise HTTPException(status_code=400, detail="Unsupported provider preset")
    apply_provider_preset(p)
    return get_config()


@app.post("/api/config")
def update_config(payload: RuntimeConfigUpdate):
    if (
        payload.ai_provider in ("mimo", "doubao")
        and payload.ai_api_key is None
        and payload.asr_provider is None
        and payload.tts_provider is None
    ):
        apply_provider_preset(payload.ai_provider)
        return get_config()
    if payload.ai_provider is not None:
        settings.AI_PROVIDER = payload.ai_provider
    if payload.ai_api_key is not None:
        settings.AI_API_KEY = payload.ai_api_key.strip()
    if payload.ai_base_url is not None and payload.ai_base_url.strip():
        settings.AI_BASE_URL = payload.ai_base_url.strip()
    if payload.ai_model is not None and payload.ai_model.strip():
        settings.AI_MODEL = payload.ai_model.strip()
    if payload.asr_provider is not None:
        settings.ASR_PROVIDER = payload.asr_provider
    if payload.asr_api_key is not None:
        settings.ASR_API_KEY = payload.asr_api_key.strip()
    if payload.asr_base_url is not None and payload.asr_base_url.strip():
        settings.ASR_BASE_URL = payload.asr_base_url.strip()
    if payload.tts_provider is not None:
        settings.TTS_PROVIDER = payload.tts_provider
    if payload.tts_voice is not None:
        settings.TTS_VOICE = payload.tts_voice
    if payload.tts_rate is not None:
        settings.TTS_RATE = payload.tts_rate
    if payload.doubao_app_id is not None:
        settings.DOUBAO_APP_ID = payload.doubao_app_id.strip()
    if payload.doubao_access_token is not None:
        settings.DOUBAO_ACCESS_TOKEN = payload.doubao_access_token.strip()
    return get_config()


@app.get("/api/elders")
def get_elders():
    return store.list_elders()


@app.get("/api/elders/overview")
def get_elders_overview():
    all_pending = [t for t in store.list_tickets() if t.status == "pending"]
    return {
        "residents": store.get_all_elders_overview(),
        "global_pending_tickets": all_pending,
        "answered_inquiries": store.list_answered_inquiries(),
    }


class ElderCreateRequest(BaseModel):
    name: str
    age: int = 78
    room: str
    persona: str = "性格温和，喜欢日常陪伴聊天"
    medical_notes: str = "常规日常照护，任何身体不适需第一时间通知值班护理员。"


@app.post("/api/elders")
def create_elder_api(req: ElderCreateRequest):
    return store.create_elder(
        name=req.name.strip(),
        age=req.age,
        room=req.room.strip(),
        persona=req.persona.strip(),
        medical_notes=req.medical_notes.strip(),
    )


@app.get("/api/elders/{elder_id}/state")
def get_elder_state(elder_id: str):
    elder = store.get_elder(elder_id)
    if not elder:
        raise HTTPException(status_code=404, detail="Elder not found")
    return {
        "elder": elder,
        "live_state": store.get_live_state(elder_id),
        "latest_vital": store.get_latest_vital(elder_id),
        "memories": store.list_memories(elder_id),
        "memory_diffs": store.list_memory_diffs(elder_id),
        "reminders": store.list_reminders(elder_id),
        "tickets": store.list_tickets(elder_id),
        "messages": store.list_messages(elder_id),
    }


@app.post("/api/elder/call-caregiver/{elder_id}")
def elder_call_caregiver(elder_id: str):
    elder = store.get_elder(elder_id)
    if not elder:
        raise HTTPException(status_code=404, detail="Elder not found")
    return store.update_call_state(elder_id, "calling_caregiver", elder.name)


@app.post("/api/elder/call-family/{elder_id}")
def elder_call_family(elder_id: str):
    elder = store.get_elder(elder_id)
    if not elder:
        raise HTTPException(status_code=404, detail="Elder not found")
    return store.update_call_state(elder_id, "calling_family", elder.name)


class FallAlertRequest(BaseModel):
    g_force: float = 2.8
    note: str = "传感器检测到疑似剧烈跌倒"


@app.post("/api/elder/{elder_id}/fall")
def report_elder_fall(elder_id: str, payload: FallAlertRequest):
    elder = store.get_elder(elder_id)
    if not elder:
        raise HTTPException(status_code=404, detail="Elder not found")
    live = store.get_live_state(elder_id)
    ticket = store.create_ticket(
        elder_id=elder_id,
        elder_name=elder.name,
        ticket_type="high_risk_medical",
        original_quote=f"{payload.note}（冲击加速度 {payload.g_force:.1f}G）",
        summary=f"🚨 【跌倒紧急预警】{elder.name} 疑似发生跌倒，当前位置：{live['location']}，请立即前往核实！",
    )
    store.update_call_state(elder_id, "calling_caregiver", elder.name)
    msg = store.add_message(
        elder_id,
        "agent",
        f"{elder.name}，检测到您可能跌倒了，已第一时间紧急通知当班护理员并为您呼叫，请先保持不动等待救援！",
        intent="high_risk_medical",
        safety_triggered=True,
    )
    return {"ok": True, "ticket": ticket, "message": msg}


@app.post("/api/caregiver/call/{elder_id}")
def start_call_elder(elder_id: str, caller: str = "小李护理员"):
    is_family = ("家人" in caller) or ("小宇" in caller) or ("亲属" in caller)
    status = "ringing_elder_family" if is_family else "ringing_elder"
    return store.update_call_state(elder_id, status, caller)


@app.post("/api/call/{elder_id}/answer")
def answer_call(elder_id: str):
    live = store.get_live_state(elder_id)
    prev_status = live.get("call_status") or ""
    caller = live.get("caller_name") or ""
    is_family = prev_status in ("calling_family", "ringing_elder_family", "in_call_family") or ("家人" in caller) or ("小宇" in caller)
    next_status = "in_call_family" if is_family else "in_call"
    # 若是由老人主动呼出，caller_name 原先存的是老人名；接通后对方姓名应切换为被叫方（外孙小宇 / 小李护理员）
    if prev_status == "calling_family":
        display_name = "外孙小宇"
    elif prev_status == "calling_caregiver":
        display_name = "小李护理员"
    else:
        default_name = "外孙小宇" if is_family else "小李护理员"
        display_name = caller or default_name
    return store.update_call_state(elder_id, next_status, display_name)


@app.post("/api/call/{elder_id}/hangup")
def hangup_call(elder_id: str):
    return store.update_call_state(elder_id, "idle", None)


class LocationUpdate(BaseModel):
    location: str


@app.post("/api/elder/{elder_id}/location")
def report_location(elder_id: str, payload: LocationUpdate):
    return store.update_location(elder_id, payload.location)


class MusicPlayRequest(BaseModel):
    query: str


@app.post("/api/music/search")
async def search_music(payload: MusicPlayRequest):
    from app.services.music_service import search_and_resolve_music
    track = await search_and_resolve_music(payload.query)
    if not track:
        raise HTTPException(status_code=404, detail="未找到可播放的歌曲")
    return track


@app.post("/api/elder/{elder_id}/music/play")
async def push_music_to_elder(elder_id: str, payload: MusicPlayRequest):
    from app.services.music_service import search_and_resolve_music
    track = await search_and_resolve_music(payload.query)
    if not track:
        raise HTTPException(status_code=404, detail="未找到可播放的歌曲")
    live = store.update_music_state(elder_id, track["title"], track["artist"], track["url"], track.get("cover"))
    return {"ok": True, "track": track, "live_state": live}


@app.post("/api/elder/{elder_id}/music/stop")
def stop_elder_music(elder_id: str):
    return store.update_music_state(elder_id, None, None, None, None)


def _make_livekit_jwt(api_key: str, api_secret: str, room: str, identity: str, name: str = "", ttl: int = 3600) -> str:
    import base64, hashlib, hmac, json, time
    def _b64u(data: bytes) -> str:
        return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")
    now = int(time.time())
    header = {"alg": "HS256", "typ": "JWT"}
    payload = {
        "iss": api_key,
        "sub": identity,
        "name": name or identity,
        "iat": now,
        "nbf": now - 5,
        "exp": now + ttl,
        "video": {
            "roomJoin": True,
            "room": room,
            "canPublish": True,
            "canSubscribe": True,
            "canPublishData": True,
        },
    }
    signing_input = f"{_b64u(json.dumps(header, separators=(',', ':')).encode())}.{_b64u(json.dumps(payload, separators=(',', ':')).encode())}"
    sig = hmac.new(api_secret.encode("utf-8"), signing_input.encode("ascii"), hashlib.sha256).digest()
    return f"{signing_input}.{_b64u(sig)}"


@app.get("/api/livekit/token")
def get_livekit_token(elder_id: str, role: str, name: str = "", channel: str = "default"):
    import os
    api_key = os.getenv("LIVEKIT_API_KEY", "xiaoban_lk_key")
    api_secret = os.getenv("LIVEKIT_API_SECRET", "xiaoban_lk_secret_2026_9f8a7b6c5d4e3f2a")
    livekit_url = os.getenv("LIVEKIT_PUBLIC_URL", "wss://xiaoban.qianqiu.dev")
    room_name = f"call_{elder_id}_{channel}" if channel and channel != "default" else f"call_{elder_id}"
    identity = f"{role}_{elder_id}"
    token = _make_livekit_jwt(api_key, api_secret, room=room_name, identity=identity, name=name or role)
    return {"url": livekit_url, "token": token, "room": room_name, "identity": identity}


@app.get("/rtc/{subpath:path}")
async def proxy_livekit_http(subpath: str, request: Request):
    import httpx
    from fastapi.responses import Response
    qs = request.url.query
    target = f"http://127.0.0.1:7880/rtc/{subpath}{('?' + qs) if qs else ''}"
    fwd_headers = {}
    if auth := request.headers.get("authorization"):
        fwd_headers["Authorization"] = auth
    async with httpx.AsyncClient(timeout=10.0) as client:
        resp = await client.get(target, headers=fwd_headers)
    return Response(content=resp.content, status_code=resp.status_code, media_type=resp.headers.get("content-type", "text/plain"))


async def _relay_livekit_ws(websocket: WebSocket, path: str):
    import asyncio
    import inspect
    import websockets
    await websocket.accept()
    qs = websocket.url.query
    target = f"ws://127.0.0.1:7880{path}{('?' + qs) if qs else ''}"
    fwd_headers = {}
    if auth := websocket.headers.get("authorization"):
        fwd_headers["Authorization"] = auth
    connect_kwargs = {"max_size": None}
    if fwd_headers:
        sig = inspect.signature(websockets.connect)
        if "additional_headers" in sig.parameters:
            connect_kwargs["additional_headers"] = fwd_headers
        else:
            connect_kwargs["extra_headers"] = fwd_headers
    try:
        async with websockets.connect(target, **connect_kwargs) as lk_ws:
            async def client_to_lk():
                try:
                    while True:
                        msg = await websocket.receive()
                        if msg.get("type") == "websocket.disconnect":
                            break
                        if "bytes" in msg and msg["bytes"] is not None:
                            await lk_ws.send(msg["bytes"])
                        elif "text" in msg and msg["text"] is not None:
                            await lk_ws.send(msg["text"])
                except Exception:
                    pass

            async def lk_to_client():
                try:
                    async for msg in lk_ws:
                        if isinstance(msg, (bytes, bytearray)):
                            await websocket.send_bytes(bytes(msg))
                        else:
                            await websocket.send_text(str(msg))
                except Exception:
                    pass

            t1 = asyncio.create_task(client_to_lk())
            t2 = asyncio.create_task(lk_to_client())
            done, pending = await asyncio.wait({t1, t2}, return_when=asyncio.FIRST_COMPLETED)
            for p in pending:
                p.cancel()
    except Exception as e:
        print(f"[livekit-proxy] error: {e}")
    finally:
        try:
            await websocket.close()
        except Exception:
            pass


@app.websocket("/rtc")
async def proxy_livekit_rtc(websocket: WebSocket):
    await _relay_livekit_ws(websocket, "/rtc")


@app.websocket("/rtc/{subpath:path}")
async def proxy_livekit_rtc_subpath(websocket: WebSocket, subpath: str):
    await _relay_livekit_ws(websocket, f"/rtc/{subpath}")


# WebRTC 实时语音通话信令转发中心
_ws_rooms: Dict[str, Dict[str, WebSocket]] = {}


@app.websocket("/ws/call/{elder_id}/{role}")
async def call_signaling_ws(websocket: WebSocket, elder_id: str, role: str):
    await websocket.accept()
    room = _ws_rooms.setdefault(elder_id, {})
    room[role] = websocket
    try:
        while True:
            data = await websocket.receive_json()
            if role == "elder":
                for target_role in ("caregiver", "family"):
                    peer = room.get(target_role)
                    if peer:
                        await peer.send_json(data)
            else:
                peer = room.get("elder")
                if peer:
                    await peer.send_json(data)
    except WebSocketDisconnect:
        if room.get(role) is websocket:
            room.pop(role, None)


@app.websocket("/ws/doubao-realtime/{elder_id}")
async def doubao_realtime_ws(websocket: WebSocket, elder_id: str, mode: str = "call"):
    from app.services.doubao_realtime import bridge_doubao_realtime
    await bridge_doubao_realtime(websocket, elder_id, mode=mode)


@app.post("/api/demo/reset")
def reset_demo():
    store.reset_demo_data()
    return {"ok": True, "message": "演示数据已重置为初始脱敏状态"}


@app.post("/api/elder/vision")
async def elder_vision(
    elder_id: str = Form(...),
    question: str = Form("请帮我看看这是什么，用简单的话告诉我"),
    file: UploadFile = File(...),
):
    import base64
    raw = await file.read()
    if not raw:
        raise HTTPException(status_code=400, detail="Empty image")
    b64 = base64.b64encode(raw).decode("ascii")
    mime = file.content_type or "image/jpeg"
    res = await analyze_elder_image(elder_id, b64, mime, question)
    audio_url = await synthesize_speech(res["reply"])
    if audio_url:
        store.update_message_audio(res["message"].id, audio_url)
        res["message"].audio_url = audio_url
    return {"ok": True, "message": res["message"], "reply": res["reply"], "audio_url": audio_url}


@app.post("/api/elder/chat")
async def elder_chat(req: ChatRequest):
    try:
        result = await process_elder_message(req.elder_id, req.message, local_memories=req.local_memories)
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))

    msg = result["message"]
    # 若只是执行动作指令（如直接呼叫护工），执行成功即刻返回，无需等待语音合成
    if req.with_audio and not result.get("call_caregiver"):
        audio_url = await synthesize_speech(msg.content)
        if audio_url:
            with store.get_conn() as conn:
                conn.execute("UPDATE messages SET audio_url = ? WHERE id = ?", (audio_url, msg.id))
            msg.audio_url = audio_url
    return result


@app.post("/api/elder/proactive")
async def elder_proactive(req: ProactiveRequest):
    try:
        result = await generate_proactive_message(req.elder_id, req.trigger_type, req.custom_topic)
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))

    msg = result["message"]
    # 若只是执行动作指令（如直接呼叫护工），执行成功即刻返回，无需等待语音合成
    if req.with_audio and not result.get("call_caregiver"):
        audio_url = await synthesize_speech(msg.content)
        if audio_url:
            with store.get_conn() as conn:
                conn.execute("UPDATE messages SET audio_url = ? WHERE id = ?", (audio_url, msg.id))
            msg.audio_url = audio_url
    return result


@app.post("/api/voice/asr")
async def voice_asr(file: UploadFile = File(...)):
    content = await file.read()
    return await transcribe_audio(content, filename=file.filename or "voice.webm")


class TTSRequest(BaseModel):
    text: str
    rate: Optional[str] = None


@app.post("/api/voice/tts")
async def voice_tts(req: TTSRequest):
    audio_url = await synthesize_speech(req.text, rate=req.rate)
    return {"ok": bool(audio_url), "audio_url": audio_url}


@app.post("/api/caregiver/command")
async def caregiver_command(req: CaregiverCommandRequest):
    try:
        res = await execute_caregiver_command(req.elder_id, req.command, req.operator)
    except ValueError as e:
        return {"ok": False, "ack": f"执行失败：{e}", "actions_taken": [], "pushed_message": None}
    except Exception as e:
        return {"ok": False, "ack": f"执行失败，请重试（{e}）", "actions_taken": [], "pushed_message": None}

    res["ok"] = True
    return res


@app.post("/api/caregiver/reminders")
def add_reminder(req: ReminderCreateRequest):
    return store.create_reminder(
        elder_id=req.elder_id,
        title=req.title,
        time_str=req.time_str,
        category=req.category,
        requires_human_confirm=req.requires_human_confirm,
        created_by="caregiver",
    )


@app.patch("/api/caregiver/reminders/{reminder_id}")
def patch_reminder(reminder_id: str, status: str):
    updated = store.update_reminder_status(reminder_id, status)
    if not updated:
        raise HTTPException(status_code=404, detail="Reminder not found")
    return updated


@app.delete("/api/caregiver/reminders/{reminder_id}")
def remove_reminder(reminder_id: str):
    ok = store.delete_reminder(reminder_id)
    if not ok:
        raise HTTPException(status_code=404, detail="Reminder not found")
    return {"ok": True}


@app.post("/api/caregiver/memories")
def upsert_memory_api(req: MemoryUpsertRequest):
    return store.upsert_memory(
        elder_id=req.elder_id,
        category=req.category,
        key=req.key,
        new_value=req.value,
        source="caregiver",
        reason=req.reason,
        is_correction=True,
    )


@app.post("/api/caregiver/tickets/{ticket_id}/confirm")
def confirm_ticket_api(ticket_id: str, operator: str = "小李护理员"):
    t = store.confirm_ticket(ticket_id, operator=operator)
    if not t:
        raise HTTPException(status_code=404, detail="Ticket not found")
    return t


@app.get("/api/family/{elder_id}/report")
def family_daily_report(elder_id: str):
    elder = store.get_elder(elder_id)
    if not elder:
        raise HTTPException(status_code=404, detail="Elder not found")
    memories = store.list_memories(elder_id, active_only=True)
    tickets = store.list_tickets(elder_id)
    messages = store.list_messages(elder_id)
    live = store.get_live_state(elder_id) or {}
    vital = store.get_latest_vital(elder_id)
    confirmed_tickets = [t for t in tickets if t.status == "confirmed"]
    pending_risk = [t for t in tickets if t.status == "pending" and t.ticket_type == "high_risk_medical"]
    elder_quotes = [m.content for m in messages if m.role == "elder"][-5:]
    location = live.get("location") or elder.room
    mood_summary = "今日整体情绪平稳温和，与小伴进行了愉快的语音互动。"
    if elder_quotes:
        summary = f"{elder.name}今日在{location}状态平稳，共与小伴互动 {len([m for m in messages if m.role == 'elder'])} 次。{mood_summary}"
    else:
        summary = f"{elder.name}今日在{location}休息规律，各项生活照护均正常，无异常预警。"

    return {
        "elder_name": elder.name,
        "room": elder.room,
        "location": location,
        "summary": summary,
        "mood_summary": mood_summary,
        "elder_quotes": elder_quotes,
        "highlights": [m.value for m in memories[:4]],
        "care_confirmed": [f"{t.summary}（已由 {t.confirmed_by} 确认处理）" for t in confirmed_tickets[:5]],
        "pending_notice": f"当前有 {len(pending_risk)} 条健康提醒等待护理员当面核实，确认后将同步给您。" if pending_risk else "今日各项生活照护均正常，无未确认异常。",
        "interaction_count": len([m for m in messages if m.role == "elder"]),
        "med_status": "已服药" if any("吃药" in t.summary and t.status == "confirmed" for t in tickets) else "按计划照护中",
        "vital": vital,
    }


@app.post("/api/elders/{elder_id}/vitals/simulate")
def simulate_elder_vitals(elder_id: str):
    import random

    elder = store.get_elder(elder_id)
    if not elder:
        raise HTTPException(status_code=404, detail="Elder not found")
    sugar = round(random.uniform(5.2, 8.2), 1)
    lipid = round(random.uniform(4.1, 6.1), 1)
    sbp = random.randint(118, 152)
    dbp = random.randint(72, 94)
    hr = random.randint(64, 88)
    return store.add_vital_reading(elder_id, sugar, lipid, sbp, dbp, hr)


@app.post("/api/elders/{elder_id}/vitals/analyze")
async def analyze_vitals_api(elder_id: str):
    try:
        return await analyze_elder_vitals(elder_id)
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))


class FamilyMessageRequest(BaseModel):
    sender_name: str = "外孙小宇（家属）"
    message: str


@app.post("/api/family/{elder_id}/message")
def family_send_message(elder_id: str, req: FamilyMessageRequest):
    elder = store.get_elder(elder_id)
    if not elder:
        raise HTTPException(status_code=404, detail="Elder not found")
    msg = store.add_message(
        elder_id,
        "agent",
        f"{elder.name}，{req.sender_name}给您发来消息：「{req.message.strip()}」",
        intent="proactive_care",
        safety_triggered=False,
    )
    return {"ok": True, "message": msg}


_BACKEND_ROOT = Path(__file__).resolve().parent.parent
_SHOW_DIR = _BACKEND_ROOT / "static" / "show"
_WEB_DIR = _BACKEND_ROOT / "static" / "web"


@app.get("/show")
def redirect_show_slash():
    return RedirectResponse(url="/show/")


if _SHOW_DIR.is_dir():
    app.mount("/show", StaticFiles(directory=str(_SHOW_DIR), html=True), name="show")

if _WEB_DIR.is_dir():
    app.mount("/", StaticFiles(directory=str(_WEB_DIR), html=True), name="web")
