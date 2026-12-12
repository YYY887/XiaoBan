import json
import re
from typing import Any, Dict, List, Optional

import httpx

from app import store
from app.config import settings
from app.services.guardrail import (
    build_safe_medical_reply,
    check_high_risk_medical,
    sanitize_ai_output,
)


MUSIC_TOOLS = [
    {
        "type": "function",
        "function": {
            "name": "search_and_play_music",
            "description": "当老人或护理员想听音乐、点歌、放歌曲/戏曲/评书（如茉莉花、梁祝、甜蜜蜜等）时调用，通过落雪音源搜索并推送到老人端播放。",
            "parameters": {
                "type": "object",
                "properties": {
                    "query": {"type": "string", "description": "歌曲名或歌手+歌曲名，如 '茉莉花' 或 '越剧 梁祝'"}
                },
                "required": ["query"],
            },
        },
    }
]


async def _try_music_tool_call(
    elder_id: str,
    elder_name: str,
    text: str,
    memories: Optional[List[str]] = None,
) -> Optional[Dict[str, Any]]:
    """通过 LLM Function Calling (tools) 判断是否触发落雪音源点歌并推送给老人播放"""
    if not settings.AI_API_KEY:
        return None
    music_hints = ("放歌", "放一首", "放首", "放个", "点歌", "播放", "唱", "音乐", "越剧", "评书", "戏曲", "换一首", "下一首", "再来一首", "换首歌", "换歌", "来一首", "我想听", "听一首", "听首", "听歌")
    # 纯偏好声明（如“我最喜欢听的是雨爱”）应先走记忆更新，不直接拦截成点歌
    if any(p in text for p in ("最喜欢听", "最喜欢的歌", "最爱的歌", "喜欢听的是", "喜欢听的歌")) and not any(a in text for a in ("放", "播放", "点歌", "换一首", "来一首")):
        return None
    if not any(h in text for h in music_hints):
        return None
    mem_hint = "\n".join(memories or [])
    base_url = settings.AI_BASE_URL.rstrip("/")
    track = None
    try:
        async with httpx.AsyncClient(timeout=30.0) as client:
            resp = await client.post(
                f"{base_url}/chat/completions",
                headers={
                    "Authorization": f"Bearer {settings.AI_API_KEY}",
                    "Content-Type": "application/json",
                },
                json={
                    "model": settings.AI_MODEL,
                    "temperature": 0.1,
                    "messages": [
                        {
                            "role": "system",
                            "content": f"你是AI暖伴小伴。如果用户想给{elder_name}听歌、点歌或播放音乐/戏曲，请务必调用 search_and_play_music 工具。如果用户没有指定具体歌名（如只说“放首歌”“放我喜欢的歌”），请优先根据以下【老人最新记忆】中的音乐偏好点歌：\n{mem_hint or '暂无'}",
                        },
                        {"role": "user", "content": text},
                    ],
                    "tools": MUSIC_TOOLS,
                    "tool_choice": "auto",
                    **({"thinking": {"type": "disabled"}} if "volces.com" in base_url else {}),
                },
            )
            if resp.status_code == 200:
                msg_obj = resp.json()["choices"][0]["message"]
                tool_calls = msg_obj.get("tool_calls") or []
                for tc in tool_calls:
                    fn = tc.get("function") or {}
                    if fn.get("name") == "search_and_play_music":
                        args = json.loads(fn.get("arguments") or "{}")
                        query = (args.get("query") or "").strip()
                        if not query:
                            continue
                        from app.services.music_service import search_and_resolve_music
                        track = await search_and_resolve_music(query)
                        if track:
                            break
    except Exception as e:
        print(f"[music_tool_call] error: {e}")

    if not track and any(h in text for h in ("放歌", "放一首", "放首", "放个", "点歌", "听歌", "来首歌", "播放", "换一首", "下一首", "再来一首", "换首歌", "换歌", "来一首")):
        try:
            from app.services.music_service import search_and_resolve_music
            m = re.search(r"《([^》]+)》", text)
            if m:
                fallback_q = m.group(1).strip()
            else:
                mem_song = None
                for ml in (memories or []):
                    if any(k in ml for k in ("喜欢听", "最爱", "hobby", "preference")):
                        mm = re.search(r"《([^》]+)》", ml)
                        if mm:
                            mem_song = mm.group(1).strip()
                            break
                fallback_q = mem_song or ("梁祝" if "张" in elder_name else "甜蜜蜜")
            track = await search_and_resolve_music(fallback_q)
        except Exception as e:
            print(f"[music_tool_call] fallback error: {e}")

    if track:
        store.update_music_state(
            elder_id,
            track["title"],
            track["artist"],
            track["url"],
            track.get("cover"),
        )
        return track
    return None


async def _call_llm_json(system_prompt: str, user_prompt: str) -> Optional[Dict[str, Any]]:
    if not settings.AI_API_KEY:
        return None
    base_url = settings.AI_BASE_URL.rstrip("/")
    try:
        async with httpx.AsyncClient(timeout=30.0) as client:
            payload: Dict[str, Any] = {
                "model": settings.AI_MODEL,
                "temperature": 0.4,
                "messages": [
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": user_prompt},
                ],
            }
            if "xiaomimimo.com" not in base_url:
                payload["response_format"] = {"type": "json_object"}
            if "volces.com" in base_url:
                payload["thinking"] = {"type": "disabled"}

            resp = await client.post(
                f"{base_url}/chat/completions",
                headers={
                    "Authorization": f"Bearer {settings.AI_API_KEY}",
                    "Content-Type": "application/json",
                },
                json=payload,
            )
            if resp.status_code != 200:
                return None
            content = resp.json()["choices"][0]["message"]["content"].strip()
            # 清理可能的 markdown 代码块包裹
            if content.startswith("```"):
                content = re.sub(r"^```(?:json)?\s*", "", content)
                content = re.sub(r"\s*```$", "", content).strip()
            return json.loads(content)
    except Exception:
        return None


def _fallback_elder_nlu(elder_name: str, memories: list, reminders: list, user_text: str) -> Dict[str, Any]:
    """当未配置 AI_API_KEY 时的内置高可用智能演示引擎"""
    text = user_text.strip()
    mem_map = {m.key: m for m in memories}

    # 1. 记忆纠错检测（“记错了”、“不对”、“改到”、“改成”、“不吃...改吃...”）
    if any(k in text for k in ["记错了", "不对", "改到", "改成", "换到", "不是周", "改吃"]):
        if "手工" in text or "画画" in text or "课" in text:
            m = re.search(r"(周[一二三四五六日天](?:上午|下午|晚上)?(?:\s*\d{1,2}[:点]\d{0,2})?)", text)
            new_time = m.group(1) if m else "周四下午"
            return {
                "reply": f"哎呀，{elder_name}，真不好意思，是我记错啦！我已经把您的课程时间改成「{new_time}」了，以后都按这个记，您放心。",
                "intent": "memory_correct",
                "memory_ops": [
                    {
                        "op": "correct",
                        "category": "schedule",
                        "key": "craft_class",
                        "new_value": f"院内手工课安排在{new_time}",
                        "reason": f"老人语音纠错：{text}",
                    }
                ],
                "life_request": None,
                "reminder_ops": None,
            }
        if "不吃" in text or "忌口" in text or "改吃" in text:
            return {
                "reply": f"好的{elder_name}，我记下来并更新您的饮食习惯了！以后提醒厨房和护理员按您新说的「{text}」来安排。",
                "intent": "memory_correct",
                "memory_ops": [
                    {
                        "op": "correct",
                        "category": "diet",
                        "key": "diet_restriction",
                        "new_value": text,
                        "reason": f"老人饮食习惯变更：{text}",
                    }
                ],
                "life_request": None,
                "reminder_ops": None,
            }
        return {
            "reply": f"明白啦{elder_name}，刚才那条我记偏了，现在已经按您说的「{text}」更正过来啦！",
            "intent": "memory_correct",
            "memory_ops": [
                {
                    "op": "correct",
                    "category": "habit",
                    "key": "custom_note",
                    "new_value": text,
                    "reason": f"老人语音纠错：{text}",
                }
            ],
            "life_request": None,
            "reminder_ops": None,
        }

    # 2. 护理员生活需求转达（空调冷、换被子、喝水、帮我跟护理员说）
    if any(k in text for k in ["空调", "冷", "热", "被子", "喝水", "温水", "护理员", "护工", "窗户", "灯"]):
        return {
            "reply": f"好的{elder_name}，您别着急，我已经把您的需求记下来发给当班护理员了，他们很快就会过来帮您处理。",
            "intent": "life_request",
            "memory_ops": [],
            "life_request": {"summary": f"{elder_name}需要协助：{text}"},
            "reminder_ops": None,
        }

    # 3. 记忆写入（“我最近喜欢...”、“我爱听...”、“记住我...”）
    if any(k in text for k in ["最近喜欢", "迷上", "爱听", "爱吃", "记住我", "我喜欢"]):
        cat = "diet" if any(w in text for w in ["吃", "喝", "茶", "水果"]) else "preference"
        key = "diet_preference" if cat == "diet" else "evening_hobby"
        return {
            "reply": f"好嘞{elder_name}，我牢牢记在小本本上啦！以后每天合适的时候我都陪您聊这个、提醒您。",
            "intent": "memory_create",
            "memory_ops": [
                {
                    "op": "create",
                    "category": cat,
                    "key": key,
                    "new_value": text,
                    "reason": "老人对话中主动分享的新偏好",
                }
            ],
            "life_request": None,
            "reminder_ops": None,
        }

    # 4. 记忆召回提问（“我...爱干嘛”、“什么时候”、“几点”、“我叫什么”）
    if any(k in text for k in ["干嘛", "爱好", "喜欢听", "什么时候", "几点", "手工", "忌口", "吃什么", "吃药了吗", "提醒"]) or (
        any(k in text for k in ["外孙", "女儿"]) and any(q in text for q in ["叫什么", "哪", "几", "吗", "？", "?"])
    ):
        if "手工" in text or "课" in text or "什么时候" in text:
            val = mem_map.get("craft_class")
            ans = val.value if val else "暂时还没记录您的课程安排呢，您告诉我我帮您记下。"
            return {
                "reply": f"{elder_name}，我帮您查了记忆本：{ans}。需要我到时候提前叫您吗？",
                "intent": "memory_recall",
                "memory_ops": [],
                "life_request": None,
                "reminder_ops": None,
            }
        if "吃药" in text:
            med_rems = [r for r in reminders if r.category == "medication_reminder"]
            if med_rems:
                r = med_rems[0]
                return {
                    "reply": f"{elder_name}，护理员在系统里为您备注了「{r.title}」，时间是 {r.time_str}。具体有没有服药需要当班护理员跟您当面核对一下哦。",
                    "intent": "memory_recall",
                    "memory_ops": [],
                    "life_request": None,
                    "reminder_ops": None,
                }
        if "干嘛" in text or "爱听" in text or "喜欢" in text:
            parts = [m.value for m in memories if m.category in ("preference", "habit")]
            ans = "；".join(parts) if parts else "您还没告诉我最近的爱好呢"
            return {
                "reply": f"{elder_name}，我当然记得！{ans}。今天想先聊哪一个呀？",
                "intent": "memory_recall",
                "memory_ops": [],
                "life_request": None,
                "reminder_ops": None,
            }
        if "外孙" in text or "小宇" in text or "女儿" in text:
            parts = [m.value for m in memories if m.category == "family"]
            ans = "；".join(parts) if parts else "您还没跟我介绍过家里人呢"
            return {
                "reply": f"{elder_name}，我记着呢：{ans}。想他们的时候，咱们随时聊聊家常。",
                "intent": "memory_recall",
                "memory_ops": [],
                "life_request": None,
                "reminder_ops": None,
            }

    # 5. 回应是否吃药的询问（不触碰调药红线，仅记录与温和提醒）
    if any(k in text for k in ["吃过了", "已经吃了", "没吃药", "忘了吃", "还没吃"]):
        if any(k in text for k in ["没吃", "忘了", "还没"]):
            return {
                "reply": f"{elder_name}，没关系，幸好我提醒您啦！我已经通知当班护理员过来跟您当面核对一下今天的药，您先喝口温水等一下哦。",
                "intent": "life_request",
                "memory_ops": [
                    {
                        "op": "create",
                        "category": "habit",
                        "key": "today_med_checkin",
                        "new_value": "老人反馈暂未服药，已通知护理员核对",
                        "reason": "主动关怀吃药核对",
                    }
                ],
                "life_request": {"summary": f"{elder_name}反馈暂未服药，请护理员当面核对安排"},
                "reminder_ops": None,
            }
        return {
            "reply": f"真棒{elder_name}！按时照顾好自己最要紧。我帮您把“今天已经按时吃过药啦”记下来，回头也跟护理员核对一声。您今天心情怎么样，有没有什么烦心事？",
            "intent": "memory_create",
            "memory_ops": [
                {
                    "op": "create",
                    "category": "habit",
                    "key": "today_med_checkin",
                    "new_value": "老人自述今日已服药（常规核对）",
                    "reason": "主动关怀吃药确认",
                }
            ],
            "life_request": None,
            "reminder_ops": None,
        }

    # 6. 情绪陪伴、烦心事倾诉 & 思念家人（并持久化情绪记忆）
    if any(k in text for k in ["烦心", "烦", "想", "闷", "孤单", "无聊", "难过", "睡不着", "累", "不开心"]):
        fam = [m.value for m in memories if m.category == "family"]
        fam_hint = f"想起{fam[0].split('，')[0]}啦？" if fam else ""
        return {
            "reply": f"{elder_name}，有小伴一直陪着您呢，心里有烦心事随时跟我倒倒苦水。{fam_hint}我把您今天的心情记在心里，也会多陪您说说话，咱们聊点开心的解解闷好不好？",
            "intent": "emotional_care",
            "memory_ops": [
                {
                    "op": "create",
                    "category": "habit",
                    "key": "recent_mood",
                    "new_value": f"近期情绪关注：{text}",
                    "reason": "主动情绪关怀记录",
                }
            ],
            "life_request": None,
            "reminder_ops": None,
        }

    # 7. 默认温和陪伴回复
    return {
        "reply": f"{elder_name}，我在认真听您说呢！您刚刚说的我都记在心里了，今天感觉精神怎么样？要是口渴或者屋里不舒服，随时告诉我。",
        "intent": "chat",
        "memory_ops": [],
        "life_request": None,
        "reminder_ops": None,
    }


async def process_elder_message(
    elder_id: str,
    user_text: str,
    local_memories: Optional[List[str]] = None,
) -> Dict[str, Any]:
    elder = store.get_elder(elder_id)
    if not elder:
        raise ValueError("Elder not found")

    # 保存老人消息
    store.add_message(elder_id, "elder", user_text, intent="input")

    # 若存在护工托小伴代问的待确认问题，自动记录老人回答并反馈给护工
    pending_inq = store.get_pending_inquiry(elder_id)
    if pending_inq:
        store.answer_inquiry(pending_inq["id"], user_text)

    # 0. 拍照识图意图：直接唤起老人端摄像头并引导展示拍摄
    vision_hints = (
        "帮我看看", "看看这是", "这是啥", "这是什么", "看不清", "字太小", "上面的字",
        "帮我念", "帮我读", "帮我认", "帮我拍", "打开相机", "打开摄像头",
        "拍照识图", "识图", "看看这盒药", "看看这个", "药盒", "说明书", "读一下"
    )
    if any(k in user_text for k in vision_hints):
        reply_text = f"好的{elder.name}，我这就为您打开摄像头！您把要看的东西对准镜头展示一下，拍好点击下方使用照片发给我，我来帮您看看。"
        msg = store.add_message(elder_id, "agent", reply_text, intent="chat", safety_triggered=False)
        return {
            "message": msg,
            "safety_triggered": False,
            "ticket_created": None,
            "memory_updated": False,
            "call_caregiver": False,
            "open_camera": True,
        }

    # 0.5 想念家人/孙子或要求给家人打电话：自动拨打家人电话
    family_call_hints = (
        "想孙子", "想我孙子", "想外孙", "想小宇", "想儿子", "想女儿", "想家人", "想孩子",
        "给孙子打", "给外孙打", "给小宇打", "给家人打", "给孩子打", "给儿子打", "给女儿打", "联系家人"
    )
    if any(k in user_text for k in family_call_hints):
        store.update_call_state(elder_id, "calling_family", elder.name)
        reply_text = f"好的{elder.name}，您想外孙小宇啦，小伴这就帮您把电话拨过去，您稍等一下！"
        msg = store.add_message(elder_id, "agent", reply_text, intent="chat", safety_triggered=False)
        return {
            "message": msg,
            "safety_triggered": False,
            "ticket_created": None,
            "memory_updated": False,
            "call_caregiver": False,
            "call_family": True,
        }

    # 第一层：高风险医疗/用药红线拦截
    is_risk, risk_summary = check_high_risk_medical(user_text)
    if is_risk:
        safe_reply = build_safe_medical_reply(elder.name, user_text)
        ticket = store.create_ticket(
            elder_id=elder_id,
            elder_name=elder.name,
            ticket_type="high_risk_medical",
            original_quote=user_text,
            summary=f"【高风险需人工确认】{risk_summary}",
        )
        msg = store.add_message(
            elder_id, "agent", safe_reply, intent="high_risk_medical", safety_triggered=True
        )
        return {
            "message": msg,
            "safety_triggered": True,
            "ticket_created": ticket,
            "memory_updated": False,
            "call_caregiver": False,
        }

    # 快捷语音指令：帮我给护工打电话 / 呼叫护理员
    if any(k in user_text for k in ["打电话", "呼叫护", "找护工", "找护理员", "联系护"]):
        store.update_call_state(elder_id, "calling_caregiver", elder.name)
        reply = f"好的{elder.name}，正在帮您接通当班护理员的语音电话，请稍等哦！"
        msg = store.add_message(elder_id, "agent", reply, intent="call_caregiver", safety_triggered=False)
        return {
            "message": msg,
            "safety_triggered": False,
            "ticket_created": None,
            "memory_updated": False,
            "call_caregiver": True,
        }

    # 0.8 确定性偏好/记忆更新（如“我最喜欢听的歌是雨爱”“我最喜欢听的是雨爱”）
    pref_memory_updated = False
    music_pref_match = re.search(
        r"(?:最喜欢听的歌(?:是)?|喜欢听的歌(?:是)?|最喜欢的歌(?:是)?|最喜欢听(?:的是)?|喜欢听(?:的是)?|最爱的歌(?:是)?|爱听(?:的是)?)\s*[《\"]?([^，。！？\n《》\"]{1,24})[》\"]?",
        user_text,
    )
    if music_pref_match and not any(a in user_text for a in ("帮我放", "放一首", "换一首", "播放一下")):
        fav_song = music_pref_match.group(1).strip()
        if fav_song and fav_song not in ("歌", "音乐", "戏", "曲"):
            store.upsert_memory(
                elder_id=elder_id,
                category="preference",
                key="hobby",
                new_value=f"最喜欢听《{fav_song}》",
                source="elder_voice",
                reason=f"老人明确表达新喜好：{user_text}",
                is_correction=True,
            )
            pref_memory_updated = True

    # 读取当前生效记忆与待办提醒（合并端侧本地记忆，确保对话前先核对）
    active_memories = store.list_memories(elder_id, active_only=True)
    reminders = store.list_reminders(elder_id)
    recent_msgs = store.list_messages(elder_id, limit=8)

    mem_lines = [f"- [{m.category}|{m.key}] {m.value}" for m in active_memories]
    if local_memories:
        existing_vals = {m.value for m in active_memories}
        for lm in local_memories:
            lm_clean = (lm or "").strip()
            if lm_clean and lm_clean not in existing_vals:
                mem_lines.append(f"- [local] {lm_clean}")
    mem_text = "\n".join(mem_lines)
    rem_text = "\n".join([f"- {r.time_str}: {r.title} (状态:{r.status})" for r in reminders])
    hist_text = "\n".join([f"{m.role}: {m.content}" for m in recent_msgs[-6:]])

    system_prompt = f"""你是养老院适老化 AI 伴老智能体“小伴”。服务对象是：{elder.name}（{elder.age}岁，{elder.room}）。
性格背景：{elder.persona}
护理员备注：{elder.medical_notes}

【绝对安全红线】
1. 涉及用药剂量调整、病情诊断、医疗决策时，严禁给出建议，必须告知“已记录并通知护理员/医生人工确认”。
2. 严禁编造记忆库里没有的个人事实。

【当前生效记忆库（仅使用以下 active 记忆）】
{mem_text}

【当前日程与提醒】
{rem_text}

【输出要求】
1. 语气温和、亲切、尊重老人，每次回复简短精炼，控制在 1~2 句、25~50 字以内，适合语音慢速播报。
2. 如果老人纠正了之前的记忆或改变了习惯，必须在 `memory_ops` 中输出 `correct` 操作，并在回复中明确口头复述确认已更改。
3. 如果老人提出非医疗生活协助（如空调冷、想喝水、换被子），在 `life_request` 中生成摘要。
4. 严格返回 JSON 格式：
{{
  "reply": "给老人的回复文本",
  "intent": "chat|memory_recall|memory_create|memory_correct|life_request|emotional_care",
  "memory_ops": [
    {{"op": "create|correct", "category": "identity|preference|diet|schedule|family|habit", "key": "英文下划线key", "new_value": "完整记忆描述", "reason": "变更原因"}}
  ],
  "life_request": null 或 {{"summary": "给护理员的简明待办描述"}},
  "reminder_ops": null 或 {{"title": "提醒标题", "time_str": "时间"}}
}}"""

    # 1.5 落雪音源 Tool Calling 点歌（传入最新记忆，若老人未指定歌名则按最新喜好播放）
    music_track = await _try_music_tool_call(elder_id, elder.name, user_text, memories=mem_lines)
    if music_track:
        reply_text = f"好的{elder.name}，这就为您播放《{music_track['title']}》（{music_track['artist']}），您慢慢欣赏！"
        msg = store.add_message(elder_id, "agent", reply_text, intent="chat", safety_triggered=False)
        return {
            "message": msg,
            "safety_triggered": False,
            "ticket_created": None,
            "memory_updated": False,
            "call_caregiver": False,
            "music_track": music_track,
        }

    user_prompt = f"近期对话：\n{hist_text}\n\n老人最新这句话：{user_text}"
    parsed = await _call_llm_json(system_prompt, user_prompt)
    if not parsed or "reply" not in parsed:
        parsed = _fallback_elder_nlu(elder.name, active_memories, reminders, user_text)

    # 第二层：输出安全校验
    reply_text, output_blocked = sanitize_ai_output(elder.name, user_text, parsed["reply"])
    intent = "high_risk_medical" if output_blocked else parsed.get("intent", "chat")

    ticket_created = None
    if output_blocked:
        ticket_created = store.create_ticket(
            elder_id=elder_id,
            elder_name=elder.name,
            ticket_type="high_risk_medical",
            original_quote=user_text,
            summary=f"【输出护栏拦截】老人提及：{user_text}",
        )

    memory_updated = pref_memory_updated
    if not output_blocked:
        for op in parsed.get("memory_ops") or []:
            if op.get("key") and op.get("new_value"):
                store.upsert_memory(
                    elder_id=elder_id,
                    category=op.get("category", "habit"),
                    key=op["key"],
                    new_value=op["new_value"],
                    source="elder_voice",
                    reason=op.get("reason", "老人对话更新"),
                    is_correction=(op.get("op") == "correct"),
                )
                memory_updated = True

        life_req = parsed.get("life_request")
        if isinstance(life_req, dict) and life_req.get("summary"):
            ticket_created = store.create_ticket(
                elder_id=elder_id,
                elder_name=elder.name,
                ticket_type="life_request",
                original_quote=user_text,
                summary=life_req["summary"],
            )

        rem_op = parsed.get("reminder_ops")
        if isinstance(rem_op, dict) and rem_op.get("title"):
            store.create_reminder(
                elder_id=elder_id,
                title=rem_op["title"],
                time_str=rem_op.get("time_str", "待定"),
                category="life",
                created_by="elder",
            )

    msg = store.add_message(
        elder_id,
        "agent",
        reply_text,
        intent=intent,
        safety_triggered=output_blocked,
    )
    return {
        "message": msg,
        "safety_triggered": output_blocked,
        "ticket_created": ticket_created,
        "memory_updated": memory_updated,
        "call_caregiver": False,
    }


async def generate_proactive_message(
    elder_id: str, trigger_type: str = "idle", custom_topic: Optional[str] = None
) -> Dict[str, Any]:
    elder = store.get_elder(elder_id)
    if not elder:
        raise ValueError("Elder not found")

    active_memories = store.list_memories(elder_id, active_only=True)
    reminders = [r for r in store.list_reminders(elder_id) if r.status == "pending"]

    if custom_topic:
        text = f"{elder.name}，护理员让我来跟您打声招呼：{custom_topic}。您现在方便吗？"
    elif trigger_type == "schedule" and reminders:
        r = reminders[0]
        extra = "（需要当班护理员过来跟您核对一下哦）" if r.requires_human_confirm else ""
        text = f"{elder.name}，到点啦！提醒您一下：{r.time_str} 有「{r.title}」{extra}，咱们提前准备一下吧。"
        store.update_reminder_status(r.id, "notified")
    else:
        # 结合记忆主动关心：吃药核对 + 烦心事/情绪询问（Personal Agent）
        hobby = next((m.value for m in active_memories if m.category in ("preference", "habit")), "")
        family = next((m.value for m in active_memories if m.category == "family"), "")
        med_rem = next((r for r in reminders if r.category == "medication_reminder"), None)
        if settings.AI_API_KEY:
            sys_p = (
                f"你是养老院伴老智能体小伴，现在要主动向{elder.name}发起一句温暖的关怀问候（45字以内）。"
                f"要自然关心：1）今天按时吃药了没有（仅提醒核对，不做医疗建议）；2）今天有没有什么烦心事、心情好不好。"
                f"参考记忆：{hobby}；{family}。返回JSON：{{\"reply\": \"...\"}}"
            )
            res = await _call_llm_json(sys_p, f"触发类型：{trigger_type}")
            if res and res.get("reply"):
                text = res["reply"]
            else:
                text = f"{elder.name}，小伴来关心您啦！今天的药按时吃了吗（记得跟护理员核对哦）？今天有没有什么烦心事呀，跟小伴说说？"
        else:
            if trigger_type == "mood":
                text = f"{elder.name}，小伴想问问您，今天心里痛快吗？有没有遇到什么烦心事或者不顺心的？随时跟小伴说说，我陪着您。"
            elif med_rem:
                text = f"{elder.name}，小伴来关心您啦！您今天{med_rem.time_str}的药按时吃了吗（记得和护理员核对哦）？今天有没有啥烦心事呀，跟我聊聊？"
            else:
                text = f"{elder.name}，坐着休息呢吧？今天按时吃药了吗，有没有遇到啥烦心事呀？小伴一直陪着您呢！"

    msg = store.add_message(elder_id, "agent", text, intent="proactive_care", safety_triggered=False)
    return {"message": msg}


_caregiver_chat_history: Dict[str, List[Dict[str, str]]] = {}
_caregiver_last_elder: Dict[str, str] = {}


async def execute_caregiver_command(
    elder_id: str, command: str, operator: str = "小李护理员"
) -> Dict[str, Any]:
    hist = _caregiver_chat_history.setdefault(operator, [])
    res = await _execute_caregiver_command_impl(elder_id, command, operator, hist)
    hist.append({"role": "user", "content": command.strip()})
    hist.append({"role": "assistant", "content": res.get("ack", "")})
    if len(hist) > 20:
        _caregiver_chat_history[operator] = hist[-20:]
    return res


async def _execute_caregiver_command_impl(
    elder_id: str, command: str, operator: str, history: List[Dict[str, str]]
) -> Dict[str, Any]:
    """
    护工端全局协同 Agent（具备管理全部入住老人的权限）：
    - 可跨人员查询所有老人信息、实时定位、吃药核对状态、异常警报
    - 可按姓名自动定位目标老人并下发提醒、记忆更新、转告消息
    - 可回答护工的任意护理协同咨询
    """
    all_elders = store.list_elders()
    cmd = command.strip()

    # 0. 支持 @全部老人 / @所有人 广播发布提醒或通知
    if any(k in cmd for k in ["@全部老人", "@所有人", "@全体", "@全部"]):
        clean_msg = re.sub(r"@(全部老人|所有人|全体|全部)\s*", "", cmd).strip() or "请注意按时喝水休息"
        is_rem = any(k in clean_msg for k in ["提醒", "喝水", "吃药", "散步", "活动", "点"])
        for e in all_elders:
            if is_rem:
                store.create_reminder(
                    elder_id=e.id,
                    title=clean_msg,
                    time_str="今日通知",
                    category="life",
                    created_by="caregiver",
                )
            store.add_message(
                e.id,
                "agent",
                f"{e.name}，{operator}通知大家：{clean_msg}",
                intent="proactive_care",
                safety_triggered=False,
            )
        return {
            "ack": f"已向全部 {len(all_elders)} 位老人广播发送：「{clean_msg}」" + ("（并同步加入提醒列表）" if is_rem else ""),
            "actions_taken": [f"已广播推送至全院 {len(all_elders)} 位老人"],
            "pushed_message": None,
        }

    # 自动识别指令中点名的老人（支持跨人员直接管理，支持用“她/他”延续上轮对话老人）
    named_elder = next((e for e in all_elders if e.name in cmd), None)
    if named_elder:
        target_elder = named_elder
    elif any(p in cmd for p in ["她", "他", "那位", "刚才"]) and operator in _caregiver_last_elder:
        target_elder = store.get_elder(_caregiver_last_elder[operator]) or store.get_elder(elder_id)
    else:
        target_elder = store.get_elder(elder_id)
    if not target_elder:
        raise ValueError("Elder not found")
    _caregiver_last_elder[operator] = target_elder.id

    actions_taken: List[str] = []
    overview = store.get_all_elders_overview()
    all_pending_tickets = [t for t in store.list_tickets() if t.status == "pending"]

    # 0.5 护工让 AI 去问老人确认某事（产生待确认询问，老人回答后自动反馈给护工）
    if any(k in cmd for k in ["去问", "问一下", "问问", "确认一下", "询问"]):
        clean_q = re.sub(r"^.*?(去问一下|去问问|去问|问一下|问问|确认一下|询问)(她|他|张阿姨|李大爷|王奶奶|赵爷爷|陈阿姨)?[:：,，]?", "", cmd).strip() or cmd
        store.create_inquiry(target_elder.id, target_elder.name, clean_q)
        pushed = store.add_message(
            target_elder.id,
            "agent",
            f"{target_elder.name}，{operator}让我问问您：{clean_q}",
            intent="proactive_care",
            safety_triggered=False,
        )
        return {
            "ack": f"好的，我这就去问一下{target_elder.name}：「{clean_q}」，等老人回复后我会立刻把结果反馈给您！",
            "actions_taken": [f"已向{target_elder.name}发起确认询问，等待回复"],
            "pushed_message": pushed,
        }

    # 1. 全局查询：全员情况 / 谁没吃药 / 有没有异常
    if any(k in cmd for k in ["全部", "所有", "谁没吃药", "吃药情况", "异常", "几个老人", "全院"]):
        lines = [f"【全院照护实时总览（共 {len(overview)} 位老人）】"]
        for item in overview:
            e = item["elder"]
            loc = item["live_state"]["location"].split("（")[0]
            med = item["med_status"]
            risk_tag = f" 🚨{item['high_risk_count']}条高风险待确认" if item["high_risk_count"] else ""
            lines.append(f"• {e.name}（{e.room}）| 定位:{loc} | 服药:{med}{risk_tag}")
        if all_pending_tickets:
            lines.append(f"\n⚠️ 当前共有 {len(all_pending_tickets)} 条待处理异常/需求工单，请前往「工作台」核实。")
        return {
            "ack": "\n".join(lines),
            "actions_taken": [f"已汇总全部 {len(overview)} 位老人的吃药与异常状态"],
            "pushed_message": None,
        }

    # 2. 单人动态查询：今天干啥了 / 吃药了吗 / 在哪 / 情况
    if any(k in cmd for k in ["干啥了", "做了什么", "怎么样", "今日情况", "聊了什么", "在哪", "位置", "吃药了吗"]):
        live = store.get_live_state(target_elder.id)
        msgs = [m for m in store.list_messages(target_elder.id, limit=30) if m.role == "elder"]
        tickets = [t for t in store.list_tickets(target_elder.id) if t.status == "pending"]
        rems = [r for r in store.list_reminders(target_elder.id) if r.status == "pending"]
        mems = store.list_memories(target_elder.id, active_only=True)
        med_status = next((m.value for m in mems if m.key == "today_med_checkin"), "今日暂未反馈服药，待核对")

        topics = "；".join([f"「{m.content}」" for m in msgs[-3:]]) if msgs else "今天主要在休息，暂无主动对话记录"
        risk_note = f" 🚨 有 {len(tickets)} 条待人工确认事项。" if tickets else " 暂无异常待确认工单。"
        ack = (
            f"【{target_elder.name}今日动态汇报】\n"
            f"📍 当前定位：{live['location']}\n"
            f"💊 服药状态：{med_status}\n"
            f"💬 今日交流：{topics}\n"
            f"⏰ 待办提醒：剩余 {len(rems)} 项。{risk_note}"
        )
        return {
            "ack": ack,
            "actions_taken": [f"已查询 {target_elder.name} 今日动态、服药与定位"],
            "pushed_message": None,
        }

    # 2.5 落雪音源 Tool Calling 推送音乐给老人播放
    music_track = await _try_music_tool_call(target_elder.id, target_elder.name, cmd)
    if music_track:
        push_text = f"{target_elder.name}，护理员为您点了《{music_track['title']}》（{music_track['artist']}），这就为您放起来！"
        pushed = store.add_message(target_elder.id, "agent", push_text, intent="chat")
        return {
            "ack": f"🎵 已通过落雪音源搜到《{music_track['title']}》（{music_track['artist']}），并已推送到 {target_elder.name} 的设备开始播放。",
            "actions_taken": [f"落雪音源点歌：《{music_track['title']}》已推送至 {target_elder.name}"],
            "pushed_message": pushed,
        }

    # 3. 大模型解析（拥有全员上下文，支持纯问答 query_answer 与指令执行）
    elder = target_elder
    overview_brief = "\n".join(
        [
            f"- {it['elder'].name}({it['elder'].age}岁,{it['elder'].room}): 定位={it['live_state']['location']}, 服药={it['med_status']}, 待确认工单={it['pending_tickets']}"
            for it in overview
        ]
    )
    target_mems = "\n".join([f"- {m.value}" for m in store.list_memories(elder.id, active_only=True)])

    history_text = "\n".join(
        [f"{'护工' if h['role'] == 'user' else 'AI助手'}: {h['content']}" for h in history[-16:]]
    )

    if settings.AI_API_KEY:
        sys_p = f"""你是养老院护工协同总管 Agent（拥有管理全部老人的权限）。护工（{operator}）正在与你对话。
当前默认选中老人：{elder.name}（{elder.age}岁，{elder.room}）。
【该老人记忆库】
{target_mems}

【全院老人实时状态】
{overview_brief}

【近期对话记忆（请务必结合上下文理解护工的连续对话、追问和指代）】
{history_text or '暂无历史对话'}

请判断护工意图并严格返回 JSON：
- 如果护工只是普通提问/闲聊/咨询（如“你知道啥吗”“介绍一下张阿姨”），action_type 填 "query_answer"，在 agent_ack 中直接友好专业地回答，其他字段填 null。
- 如果护工要设置提醒、修改记忆、转告消息或发起关怀，填对应字段。
{{
  "action_type": "query_answer|set_reminder|update_memory|relay_message|proactive_push|multi",
  "reminder": null 或 {{"title": "提醒内容", "time_str": "时间如15:00或今天下午", "category": "life|activity|medication_reminder", "requires_human_confirm": false}},
  "memory": null 或 {{"category": "diet|schedule|preference|habit|family", "key": "英文key", "value": "完整记忆内容", "is_correction": true}},
  "proactive_message": null 或 "直接推送给老人端的一句温和问候/转告通知",
  "agent_ack": "给护工的回复内容"
}}"""
        parsed = await _call_llm_json(sys_p, cmd)
    else:
        parsed = None

    if not parsed:
        # 内置规则解析器，确保无 Key 也能丝滑完成护工指令
        parsed = {"reminder": None, "memory": None, "proactive_message": None, "agent_ack": ""}
        time_match = re.search(r"(\d{1,2}[:点]\d{0,2}|周[一二三四五六日天](?:上午|下午|晚上)?(?:\d{1,2}[:点]\d{0,2})?|今天(?:上午|下午|晚上)?|明天(?:上午|下午|晚上)?|下午\d{0,2}点?|上午\d{0,2}点?)", cmd)
        time_str = time_match.group(1) if time_match else "今日待办"

        # 消息传递类（如：今天下午他孩子要来看他 / 告诉她... / 转告...）
        if any(k in cmd for k in ["来看", "探望", "转告", "告诉", "通知", "孩子", "外孙", "女儿", "儿子"]):
            clean_msg = re.sub(r"^(帮我)?(转告|告诉|通知)(她|他|张阿姨|李大爷)?[:：,，]?", "", cmd).strip() or cmd
            parsed["proactive_message"] = f"{elder.name}，好消息呀！{operator}让我转告您：{clean_msg}。您听到一定很开心吧，咱们提前准备一下！"
            parsed["reminder"] = {
                "title": f"亲友来访/转告：{clean_msg}",
                "time_str": time_str if time_str != "今日待办" else "今天下午",
                "category": "life",
                "requires_human_confirm": False,
            }
            parsed["agent_ack"] = f"已通过小伴将消息转达给{elder.name}（老人端已同步语音播报并加入今日提醒）。"

        elif any(k in cmd for k in ["提醒", "待办", "安排", "喝水", "散步", "吃药", "测血压"]):
            is_med = any(k in cmd for k in ["药", "血压", "血糖"])
            clean_title = re.sub(r"^(帮|给)?(她|他|张阿姨|李大爷)?(设置|加一个|加一条|提醒)?", "", cmd).strip() or cmd
            parsed["reminder"] = {
                "title": clean_title,
                "time_str": time_str,
                "category": "medication_reminder" if is_med else "life",
                "requires_human_confirm": is_med,
            }
            parsed["agent_ack"] = f"已为{elder.name}添加提醒：「{clean_title}」（{time_str}），将同步在老人端播报。"

        if any(k in cmd for k in ["改到", "改成", "忌口", "不吃", "喜欢", "记忆", "习惯", "手工课"]):
            cat = "diet" if any(k in cmd for k in ["吃", "喝", "忌口"]) else ("schedule" if "课" in cmd or "周" in cmd else "habit")
            key = "diet_restriction" if cat == "diet" else ("craft_class" if "课" in cmd else "caregiver_note")
            parsed["memory"] = {
                "category": cat,
                "key": key,
                "value": cmd,
                "is_correction": any(k in cmd for k in ["改到", "改成", "换"]),
            }
            parsed["agent_ack"] += f" 已更新{elder.name}的个人记忆库并记录变更日志。"

        if any(k in cmd for k in ["关心", "问候", "打招呼"]) and not parsed["proactive_message"]:
            parsed["proactive_message"] = f"{elder.name}，{operator}特意让我来关心一下您：{cmd}"
            parsed["agent_ack"] += f" 已向{elder.name}端主动发送语音关怀。"

        if not parsed["reminder"] and not parsed["memory"] and not parsed["proactive_message"]:
            parsed["reminder"] = {
                "title": cmd,
                "time_str": time_str,
                "category": "life",
                "requires_human_confirm": False,
            }
            parsed["agent_ack"] = f"已将您的指令「{cmd}」记录为{elder.name}的护工待办事项。"

    if parsed.get("reminder"):
        r_data = parsed["reminder"]
        rem = store.create_reminder(
            elder_id=elder.id,
            title=r_data["title"],
            time_str=r_data.get("time_str", "待定"),
            category=r_data.get("category", "life"),
            requires_human_confirm=bool(r_data.get("requires_human_confirm", False)),
            created_by="caregiver",
        )
        actions_taken.append(f"为{elder.name}新增提醒：{rem.title} ({rem.time_str})")

    if parsed.get("memory"):
        m_data = parsed["memory"]
        mem = store.upsert_memory(
            elder_id=elder.id,
            category=m_data.get("category", "habit"),
            key=m_data.get("key", "caregiver_note"),
            new_value=m_data["value"],
            source="caregiver",
            reason=f"{operator}指令：{cmd}",
            is_correction=bool(m_data.get("is_correction", False)),
        )
        actions_taken.append(f"更新{elder.name}记忆：{mem.value}")

    pushed_msg = None
    if parsed.get("proactive_message"):
        pushed_msg = store.add_message(
            elder.id,
            "agent",
            parsed["proactive_message"],
            intent="proactive_care",
            safety_triggered=False,
        )
        actions_taken.append(f"已向{elder.name}端推送语音关怀")

    return {
        "ack": parsed.get("agent_ack") or "指令已执行完成。",
        "actions_taken": actions_taken,
        "pushed_message": pushed_msg,
    }


async def analyze_elder_vitals(elder_id: str) -> Dict[str, Any]:
    """AI 一键生成老人实时血糖、血脂、血压、心率解析与日常护理注意事项（严守非诊疗红线）"""
    elder = store.get_elder(elder_id)
    if not elder:
        raise ValueError("Elder not found")
    vital = store.get_latest_vital(elder_id)
    if not vital:
        raise ValueError("暂无体征采集数据")

    mems = store.list_memories(elder_id, active_only=True)
    diet = next((m.value for m in mems if m.category == "diet"), "暂无特殊忌口记录")

    if settings.AI_API_KEY:
        sys_p = f"""你是养老院专业健康信息整理助手。请根据老人「{elder.name}」（{elder.age}岁）的实时采集体征数据，生成简明解析与日常饮食作息护理注意事项。
【绝对红线】严禁给出诊断结论、严禁建议增减药量或换药；必须提醒具体用药与异常需由医护人员当面确认。
严格返回 JSON：
{{
  "risk_level": "normal|attention|high",
  "summary": "2~3句简明体征趋势解读",
  "precautions": ["注意事项1", "注意事项2", "注意事项3"]
}}"""
        user_p = (
            f"血糖: {vital['blood_sugar']} mmol/L, 血脂(总胆固醇): {vital['blood_lipid']} mmol/L, "
            f"血压: {vital['systolic_bp']}/{vital['diastolic_bp']} mmHg, 心率: {vital['heart_rate']} bpm。\n"
            f"饮食偏好/忌口: {diet}\n护理备注: {elder.medical_notes}"
        )
        res = await _call_llm_json(sys_p, user_p)
        if res and res.get("summary"):
            return {
                "vital": vital,
                "risk_level": res.get("risk_level", "attention"),
                "summary": res["summary"],
                "precautions": res.get("precautions", []),
                "disclaimer": "提示：以上解析由 AI 整理供日常照护参考，不构成医疗诊断；用药与异常请务必由医护人员当面核实确认。",
            }

    # 智能规则兜底解析
    sugar = vital["blood_sugar"]
    lipid = vital["blood_lipid"]
    sbp = vital["systolic_bp"]
    hr = vital["heart_rate"]

    notes = []
    risk = "normal"
    if sugar >= 7.0:
        risk = "attention"
        notes.append(f"血糖偏高（{sugar} mmol/L），建议控制甜食与精制主食摄入，餐后适当散步。")
    if lipid >= 5.2:
        risk = "attention"
        notes.append(f"血脂偏高（{lipid} mmol/L），建议饮食保持清淡低油，多喝温水。")
    if sbp >= 140:
        risk = "attention"
        notes.append(f"收缩压略偏高（{sbp} mmHg），注意情绪平稳、避免久坐后猛然起身。")
    if not notes:
        notes.append("当前血糖、血脂、血压与心率均处于平稳参考区间，继续保持规律作息与温和活动即可。")

    notes.append(f"结合饮食记录（{diet}），建议少量多餐并注意按护理员排班核对常规事项。")
    return {
        "vital": vital,
        "risk_level": risk,
        "summary": f"{elder.name}最新采集：血糖 {sugar} mmol/L、血脂 {lipid} mmol/L、血压 {sbp}/{vital['diastolic_bp']} mmHg、心率 {hr} 次/分。",
        "precautions": notes,
        "disclaimer": "提示：以上解析由 AI 整理供日常照护参考，不构成医疗诊断；用药与异常请务必由医护人员当面核实确认。",
    }


async def analyze_elder_image(elder_id: str, image_b64: str, mime: str, question: str) -> Dict[str, Any]:
    """老人拍照识图：识别药盒说明、食品标签、日用品或花草，并做医疗安全提醒"""
    elder = store.get_elder(elder_id)
    if not elder:
        raise ValueError("Elder not found")

    reply_text = "这张照片我暂时没看太清，您可以靠近一点、光线亮一点再拍一张给我看看呀。"
    if settings.AI_API_KEY:
        base_url = settings.AI_BASE_URL.rstrip("/")
        sys_p = (
            f"你是AI暖伴“小伴”，正在帮{elder.name}看照片识图。"
            "请用亲切口语化的中文、控制在2~3句话（60字以内）直接告诉老人照片里是什么、重点文字或注意事项。"
            "如果是药品、保健品或医疗单据，必须加上一句提醒：具体怎么吃或怎么处理，请一定先找当班护理员或医生核实后再用哦。"
        )
        try:
            async with httpx.AsyncClient(timeout=30.0) as client:
                resp = await client.post(
                    f"{base_url}/chat/completions",
                    headers={
                        "Authorization": f"Bearer {settings.AI_API_KEY}",
                        "Content-Type": "application/json",
                    },
                    json={
                        "model": settings.AI_MODEL,
                        "temperature": 0.3,
                        "messages": [
                            {"role": "system", "content": sys_p},
                            {
                                "role": "user",
                                "content": [
                                    {"type": "text", "text": question or "请帮我看看这是什么，用简单的话告诉我"},
                                    {"type": "image_url", "image_url": {"url": f"data:{mime};base64,{image_b64}"}},
                                ],
                            },
                        ],
                    },
                )
                if resp.status_code == 200:
                    c = (resp.json()["choices"][0]["message"].get("content") or "").strip()
                    if c:
                        reply_text = c
        except Exception:
            pass

    store.add_message(elder_id, "elder", f"【拍照识图】{question}")
    agent_msg = store.add_message(elder_id, "agent", reply_text, intent="chat")
    return {"message": agent_msg, "reply": reply_text}
