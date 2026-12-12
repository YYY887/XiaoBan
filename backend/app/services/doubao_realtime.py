import asyncio
import base64
import gzip
import json
import struct
import uuid
from typing import Optional

import websockets
from fastapi import WebSocket, WebSocketDisconnect

from app.config import settings
from app import store

DOUBAO_WS_URL = "wss://openspeech.bytedance.com/api/v3/realtime/dialogue"


def pack_frame(
    msg_type: int,
    flags: int,
    ser: int,
    comp: int,
    event: Optional[int],
    session_id: Optional[str] = None,
    payload: bytes = b"",
) -> bytes:
    header = bytes([0x11, (msg_type << 4) | flags, (ser << 4) | comp, 0x00])
    out = bytearray(header)
    if (flags & 0b0100) and event is not None:
        out.extend(struct.pack(">I", event))
    if session_id is not None:
        sb = session_id.encode("utf-8")
        out.extend(struct.pack(">I", len(sb)))
        out.extend(sb)
    if comp == 1 and payload:
        payload = gzip.compress(payload)
    out.extend(struct.pack(">I", len(payload)))
    out.extend(payload)
    return bytes(out)


def parse_frame(data: bytes):
    header_size = (data[0] & 0x0F) * 4
    msg_type = (data[1] >> 4) & 0x0F
    flags = data[1] & 0x0F
    ser = (data[2] >> 4) & 0x0F
    comp = data[2] & 0x0F
    pos = header_size
    event = None
    if flags & 0b0100:
        event = struct.unpack(">I", data[pos : pos + 4])[0]
        pos += 4
    sid = None
    if msg_type in (0b1001, 0b1011, 0b0001, 0b0010) and event not in (1, 2, 50, 51, 52):
        slen = struct.unpack(">I", data[pos : pos + 4])[0]
        pos += 4
        sid = data[pos : pos + slen].decode("utf-8", "ignore")
        pos += slen
    if msg_type == 0b1111:  # error frame
        code = struct.unpack(">I", data[pos : pos + 4])[0] if len(data) >= pos + 4 else 0
        payload = data[pos + 4 :]
        return msg_type, code, sid, ser, payload
    plen = struct.unpack(">I", data[pos : pos + 4])[0]
    pos += 4
    payload = data[pos : pos + plen]
    if comp == 1 and payload:
        payload = gzip.decompress(payload)
    return msg_type, event, sid, ser, payload


async def _dispatch_ptt_commands(elder_id: str, text: str, client_ws: WebSocket) -> None:
    """旁路执行意图路由（打电话/看东西/放音乐/医疗红线/记忆更新），不阻塞实时语音开口速度"""
    try:
        from app.services.ai_service import process_elder_message

        res = await process_elder_message(elder_id, text)
        state = store.get_live_state(elder_id)
        payload = {
            "type": "command",
            "call_caregiver": bool(res.get("call_caregiver")),
            "call_family": bool(res.get("call_family")),
            "open_camera": bool(res.get("open_camera")),
            "music_url": state.get("music_url") if state else None,
            "music_title": state.get("music_title") if state else None,
        }
        if any([payload["call_caregiver"], payload["call_family"], payload["open_camera"], payload["music_url"]]):
            await client_ws.send_json(payload)
    except Exception:
        pass


async def bridge_doubao_realtime(client_ws: WebSocket, elder_id: str, mode: str = "call") -> None:
    await client_ws.accept()
    is_ptt = mode == "ptt"
    elder = store.get_elder(elder_id)
    if not elder:
        await client_ws.send_json({"type": "error", "message": "Elder not found"})
        await client_ws.close()
        return

    if not settings.DOUBAO_APP_ID or not settings.DOUBAO_ACCESS_TOKEN:
        await client_ws.send_json({"type": "error", "message": "Doubao credentials not configured"})
        await client_ws.close()
        return

    memories = [m for m in store.list_memories(elder_id) if m.status == "active"]
    mem_text = "；".join(f"{m.category}:{m.value}" for m in memories[:12]) or "暂无特殊记忆"
    system_role = (
        f"你是AI暖伴“小伴”，是一个声音甜美、亲切温柔、像贴心小孙女一样的伴老智能体。"
        f"你正在通过实时语音电话陪伴{elder.name}（{elder.age}岁，住在{elder.room}）。"
        f"老人特点：{elder.persona}。医疗注意事项：{elder.medical_notes}。"
        f"已知记忆：{mem_text}。"
        f"请用简短自然、口语化、有温度的中文回应，每次1-3句话，语速舒缓，关心老人的饮食起居和情绪。"
        f"若涉及吃药、看病、身体疼痛等高风险医疗问题，提醒老人不要自行做决定，需请当班护理员或医生核实。"
    )

    headers = {
        "X-Api-App-ID": settings.DOUBAO_APP_ID,
        "X-Api-Access-Key": settings.DOUBAO_ACCESS_TOKEN,
        "X-Api-Resource-Id": "volc.speech.dialog",
        "X-Api-App-Key": settings.DOUBAO_APP_KEY or "PlgvMymc7f3tQnJ6",
        "X-Api-Connect-Id": str(uuid.uuid4()),
    }

    session_id = str(uuid.uuid4())
    ai_buf: list[str] = []
    last_asr = ""

    try:
        async with websockets.connect(DOUBAO_WS_URL, additional_headers=headers) as doubao_ws:
            # 1. StartConnection (event=1)
            await doubao_ws.send(pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 1, None, b"{}"))
            await doubao_ws.recv()

            # 2. StartSession (event=100)
            sess_cfg = {
                "asr": {"extra": {"end_smooth_window_ms": 600 if is_ptt else 1500}},
                "tts": {
                    "speaker": settings.DOUBAO_REALTIME_SPEAKER or "multi_female_tianmeitaozi_v3_uranus_bigtts",
                    "audio_config": {"channel": 1, "format": "pcm_s16le", "sample_rate": 24000},
                },
                "dialog": {
                    "bot_name": "小伴",
                    "system_role": system_role,
                    "extra": {"model": "O"},
                },
            }
            await doubao_ws.send(
                pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 100, session_id, json.dumps(sess_cfg).encode("utf-8"))
            )
            await doubao_ws.recv()

            await client_ws.send_json({"type": "ready", "speaker": settings.DOUBAO_REALTIME_SPEAKER})

            # 3. SayHello (event=300) — only in full-duplex phone call mode, skip in PTT
            if not is_ptt:
                hello = f"{elder.name}，我是小伴，现在就像打电话一样，您想聊什么直接说就行呀！"
                await doubao_ws.send(
                    pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 300, session_id, json.dumps({"content": hello}).encode("utf-8"))
                )

            async def forward_client_to_doubao():
                try:
                    while True:
                        msg = await client_ws.receive_json()
                        mtype = msg.get("type")
                        if mtype == "audio_chunk" and msg.get("data"):
                            pcm = base64.b64decode(msg["data"])
                            await doubao_ws.send(
                                pack_frame(0b0010, 0b0100, 0b0000, 0b0001, 200, session_id, pcm)
                            )
                        elif mtype == "end_turn":
                            # 发送 700ms 静音帧触发豆包 VAD 立即收尾并开口回复
                            silence_chunk = b"\x00" * 3200
                            for _ in range(7):
                                await doubao_ws.send(
                                    pack_frame(0b0010, 0b0100, 0b0000, 0b0001, 200, session_id, silence_chunk)
                                )
                                await asyncio.sleep(0.02)
                        elif mtype == "stop":
                            break
                except WebSocketDisconnect:
                    pass
                except Exception:
                    pass

            async def forward_doubao_to_client():
                nonlocal last_asr
                try:
                    while True:
                        raw = await doubao_ws.recv()
                        mt, ev, _sid, sr, pl = parse_frame(raw)
                        if mt == 0b1011 and ev == 352 and pl:
                            b64 = base64.b64encode(pl).decode("ascii")
                            await client_ws.send_json({"type": "audio_chunk", "data": b64})
                        elif sr == 1 and pl:
                            obj = json.loads(pl.decode("utf-8", "ignore"))
                            if ev == 450:
                                # 检测到用户开始说话，通知客户端立即打断播放
                                await client_ws.send_json({"type": "interrupt"})
                            elif ev == 451:
                                results = obj.get("results") or []
                                if results:
                                    text = results[0].get("text", "").strip()
                                    is_interim = results[0].get("is_interim", True)
                                    if text:
                                        last_asr = text
                                        await client_ws.send_json({"type": "asr_text", "text": text, "is_final": not is_interim})
                                        if not is_interim:
                                            if not is_ptt:
                                                store.add_message(elder_id, "elder", text)
                                            else:
                                                asyncio.create_task(_dispatch_ptt_commands(elder_id, text, client_ws))
                            elif ev == 550:
                                chunk = obj.get("content", "")
                                if chunk:
                                    ai_buf.append(chunk)
                                    await client_ws.send_json({"type": "ai_text", "text": "".join(ai_buf)})
                            elif ev == 559:
                                full_ai = "".join(ai_buf).strip()
                                if full_ai:
                                    store.add_message(elder_id, "agent", full_ai, intent="chat")
                                    await client_ws.send_json({"type": "ai_done", "text": full_ai})
                                ai_buf.clear()
                except Exception:
                    pass

            t1 = asyncio.create_task(forward_client_to_doubao())
            t2 = asyncio.create_task(forward_doubao_to_client())
            done, pending = await asyncio.wait([t1, t2], return_when=asyncio.FIRST_COMPLETED)
            for p in pending:
                p.cancel()

            try:
                await doubao_ws.send(pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 102, session_id, b"{}"))
                await doubao_ws.send(pack_frame(0b0001, 0b0100, 0b0001, 0b0001, 2, None, b"{}"))
            except Exception:
                pass
    except Exception as exc:
        try:
            await client_ws.send_json({"type": "error", "message": str(exc)})
        except Exception:
            pass
