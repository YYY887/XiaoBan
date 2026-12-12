import sqlite3
import uuid
from datetime import datetime
from pathlib import Path
from typing import List, Optional

from app.models import (
    CaregiverTicket,
    ChatMessage,
    ElderProfile,
    MemoryDiffLog,
    MemoryItem,
    ReminderTask,
)

DB_PATH = Path(__file__).resolve().parent.parent / "data" / "companion.db"


def now_str() -> str:
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")


def short_id(prefix: str) -> str:
    return f"{prefix}_{uuid.uuid4().hex[:8]}"


def get_conn() -> sqlite3.Connection:
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    with get_conn() as conn:
        conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS elders (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                age INTEGER NOT NULL,
                room TEXT NOT NULL,
                avatar_text TEXT NOT NULL,
                persona TEXT NOT NULL,
                medical_notes TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS memories (
                id TEXT PRIMARY KEY,
                elder_id TEXT NOT NULL,
                category TEXT NOT NULL,
                key TEXT NOT NULL,
                value TEXT NOT NULL,
                status TEXT NOT NULL,
                source TEXT NOT NULL,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                replaced_by TEXT
            );

            CREATE TABLE IF NOT EXISTS memory_diffs (
                id TEXT PRIMARY KEY,
                elder_id TEXT NOT NULL,
                action TEXT NOT NULL,
                key TEXT NOT NULL,
                old_value TEXT,
                new_value TEXT NOT NULL,
                reason TEXT NOT NULL,
                source TEXT NOT NULL,
                timestamp TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS reminders (
                id TEXT PRIMARY KEY,
                elder_id TEXT NOT NULL,
                title TEXT NOT NULL,
                time_str TEXT NOT NULL,
                category TEXT NOT NULL,
                requires_human_confirm INTEGER NOT NULL,
                status TEXT NOT NULL,
                created_by TEXT NOT NULL,
                created_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS tickets (
                id TEXT PRIMARY KEY,
                elder_id TEXT NOT NULL,
                elder_name TEXT NOT NULL,
                ticket_type TEXT NOT NULL,
                original_quote TEXT NOT NULL,
                summary TEXT NOT NULL,
                status TEXT NOT NULL,
                confirmed_by TEXT,
                created_at TEXT NOT NULL,
                confirmed_at TEXT
            );

            CREATE TABLE IF NOT EXISTS messages (
                id TEXT PRIMARY KEY,
                elder_id TEXT NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                intent TEXT NOT NULL,
                safety_triggered INTEGER NOT NULL,
                audio_url TEXT,
                timestamp TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS elder_live_state (
                elder_id TEXT PRIMARY KEY,
                location TEXT NOT NULL,
                location_updated_at TEXT NOT NULL,
                call_status TEXT NOT NULL DEFAULT 'idle',
                caller_name TEXT
            );

            CREATE TABLE IF NOT EXISTS inquiries (
                id TEXT PRIMARY KEY,
                elder_id TEXT NOT NULL,
                elder_name TEXT NOT NULL,
                question TEXT NOT NULL,
                answer TEXT,
                status TEXT NOT NULL DEFAULT 'pending',
                created_at TEXT NOT NULL,
                answered_at TEXT
            );

            CREATE TABLE IF NOT EXISTS vitals (
                id TEXT PRIMARY KEY,
                elder_id TEXT NOT NULL,
                blood_sugar REAL NOT NULL,
                blood_lipid REAL NOT NULL,
                systolic_bp INTEGER NOT NULL,
                diastolic_bp INTEGER NOT NULL,
                heart_rate INTEGER NOT NULL,
                source TEXT NOT NULL,
                recorded_at TEXT NOT NULL
            );
            """
        )
    # Seed if empty
    with get_conn() as conn:
        count = conn.execute("SELECT COUNT(*) FROM elders").fetchone()[0]
        if count == 0:
            reset_demo_data()


def reset_demo_data() -> None:
    ts = now_str()
    with get_conn() as conn:
        conn.executescript(
            """
            DELETE FROM elders;
            DELETE FROM memories;
            DELETE FROM memory_diffs;
            DELETE FROM reminders;
            DELETE FROM tickets;
            DELETE FROM messages;
            DELETE FROM elder_live_state;
            DELETE FROM inquiries;
            DELETE FROM vitals;
            """
        )

        elders = [
            (
                "elder_zhang",
                "张阿姨",
                78,
                "A区 203室",
                "张",
                "前小学语文老师，性格温和，略微健忘，喜欢越剧和评书，十分疼爱外孙小宇。",
                "护工备注：午饭后（12:30）有常规降压药提醒，服药前需当班护理员核对。",
            ),
            (
                "elder_li",
                "李大爷",
                82,
                "B区 105室",
                "李",
                "刚入住养老院两周，偶尔想家，以前是铁路工程师，爱下象棋、爱喝茉莉花茶。",
                "护工备注：睡前有常规血糖监测提醒，任何身体不适需第一时间通知值班护士。",
            ),
            (
                "elder_wang",
                "王奶奶",
                85,
                "A区 208室",
                "王",
                "轻度健忘，喜欢听黄梅戏、吃软糯桂花糕，性格慈祥爱热闹。",
                "护工备注：早晚各一次常规钙片提醒，行动较慢需注意防滑。",
            ),
            (
                "elder_zhao",
                "赵爷爷",
                76,
                "B区 112室",
                "赵",
                "中医养生爱好者，早起喜欢打八段锦，饮食清淡忌生冷。",
                "护工备注：早餐后（08:30）有常规降脂药提醒，需当班护理员核对。",
            ),
            (
                "elder_chen",
                "陈阿姨",
                80,
                "C区 301室",
                "陈",
                "退休美术老师，喜欢在阳台养绿植、画水彩，女儿在国外常视频。",
                "护工备注：午后（14:30）有常规护眼滴眼液提醒。",
            ),
        ]
        conn.executemany(
            "INSERT INTO elders VALUES (?, ?, ?, ?, ?, ?, ?)",
            elders,
        )

        memories = [
            ("mem_z1", "elder_zhang", "identity", "preferred_name", "喜欢被称呼为“张阿姨”", "active", "system", ts, ts, None),
            ("mem_z2", "elder_zhang", "family", "grandson", "外孙叫“小宇”，正在读大学，周末常来电话", "active", "system", ts, ts, None),
            ("mem_z3", "elder_zhang", "diet", "diet_restriction", "忌口辛辣食物，喜欢喝温热的红枣茶", "active", "system", ts, ts, None),
            ("mem_z4", "elder_zhang", "preference", "hobby", "喜欢听越剧《梁祝》和传统评书", "active", "system", ts, ts, None),
            ("mem_z5", "elder_zhang", "schedule", "craft_class", "院内手工课安排在周三上午 9:30", "active", "system", ts, ts, None),
            ("mem_l1", "elder_li", "identity", "preferred_name", "喜欢被称呼为“李大爷”", "active", "system", ts, ts, None),
            ("mem_l2", "elder_li", "family", "daughter", "女儿叫“李敏”，工作忙但每周三晚上视频", "active", "system", ts, ts, None),
            ("mem_l3", "elder_li", "diet", "diet_restriction", "不吃香菜，喜欢喝清淡的茉莉花茶", "active", "system", ts, ts, None),
            ("mem_l4", "elder_li", "habit", "afternoon_walk", "下午 4:00 喜欢去院里花园散步、看别人下象棋", "active", "system", ts, ts, None),
            ("mem_w1", "elder_wang", "preference", "hobby", "喜欢听黄梅戏《天仙配》", "active", "system", ts, ts, None),
            ("mem_w2", "elder_wang", "diet", "diet_restriction", "牙口不好，喜欢软烂食物和桂花糕", "active", "system", ts, ts, None),
            ("mem_zh1", "elder_zhao", "habit", "morning_exercise", "每天早上 7:00 在庭院打八段锦", "active", "system", ts, ts, None),
            ("mem_zh2", "elder_zhao", "diet", "diet_restriction", "忌口生冷油腻，爱喝陈皮普洱茶", "active", "system", ts, ts, None),
            ("mem_c1", "elder_chen", "preference", "hobby", "喜欢在阳台画水彩画和照料多肉植物", "active", "system", ts, ts, None),
        ]
        conn.executemany(
            "INSERT INTO memories VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            memories,
        )

        reminders = [
            ("rem_z1", "elder_zhang", "午饭后服药提醒（请与护理员核对）", "12:30", "medication_reminder", 1, "pending", "caregiver", ts),
            ("rem_z2", "elder_zhang", "下午喝一杯温红枣茶", "15:00", "life", 0, "pending", "caregiver", ts),
            ("rem_z3", "elder_zhang", "一楼活动室手工课", "周三 09:30", "activity", 0, "pending", "caregiver", ts),
            ("rem_l1", "elder_li", "下午院内散步时间", "16:00", "activity", 0, "pending", "caregiver", ts),
            ("rem_l2", "elder_li", "睡前血糖监测提醒（请等护士确认）", "20:30", "medication_reminder", 1, "pending", "caregiver", ts),
            ("rem_w1", "elder_wang", "晚间常规钙片提醒（请与护理员核对）", "19:00", "medication_reminder", 1, "pending", "caregiver", ts),
            ("rem_zh1", "elder_zhao", "早餐后常规降脂药提醒", "08:30", "medication_reminder", 1, "pending", "caregiver", ts),
            ("rem_c1", "elder_chen", "午后护眼滴眼液提醒", "14:30", "medication_reminder", 1, "pending", "caregiver", ts),
        ]
        conn.executemany(
            "INSERT INTO reminders VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            reminders,
        )

        messages = [
            (
                "msg_z1",
                "elder_zhang",
                "agent",
                "张阿姨您好呀！我是您的暖心陪伴助手小伴。今天太阳真不错，您刚休息好吗？有什么想聊的随时跟我说就行。",
                "proactive_care",
                0,
                None,
                ts,
            ),
            (
                "msg_l1",
                "elder_li",
                "agent",
                "李大爷您好！我是小伴。刚泡好热茶了吗？下午四点院里棋牌室可热闹了，咱们待会儿聊聊您的拿手残局呀。",
                "proactive_care",
                0,
                None,
                ts,
            ),
            (
                "msg_w1",
                "elder_wang",
                "agent",
                "王奶奶您好呀！我是小伴，今天想听段黄梅戏解解闷吗？",
                "proactive_care",
                0,
                None,
                ts,
            ),
            (
                "msg_zh1",
                "elder_zhao",
                "agent",
                "赵爷爷您好！今早八段锦练得舒坦吗？记得多喝温水哦。",
                "proactive_care",
                0,
                None,
                ts,
            ),
            (
                "msg_c1",
                "elder_chen",
                "agent",
                "陈阿姨您好呀！阳台上的小绿植今天长得真精神，待会儿陪您聊聊天。",
                "proactive_care",
                0,
                None,
                ts,
            ),
        ]
        conn.executemany(
            "INSERT INTO messages VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            messages,
        )

        live_states = [
            ("elder_zhang", "A区 203室 · 卧室窗边（蓝牙信标定位）", ts, "idle", None),
            ("elder_li", "一楼阳光棋牌室 · 东侧（蓝牙信标定位）", ts, "idle", None),
            ("elder_wang", "A区 208室 · 客厅沙发（蓝牙信标定位）", ts, "idle", None),
            ("elder_zhao", "院内中央庭院 · 健身步道（蓝牙信标定位）", ts, "idle", None),
            ("elder_chen", "C区 301室 · 阳光阳台（蓝牙信标定位）", ts, "idle", None),
        ]
        conn.executemany(
            "INSERT INTO elder_live_state VALUES (?, ?, ?, ?, ?)",
            live_states,
        )

        vitals = [
            ("vit_z1", "elder_zhang", 6.4, 4.9, 134, 82, 74, "智能手环/便携血糖仪实时采集", ts),
            ("vit_l1", "elder_li", 7.3, 5.4, 138, 86, 78, "智能手环/便携血糖仪实时采集", ts),
            ("vit_w1", "elder_wang", 6.1, 5.1, 142, 88, 72, "智能手环/便携血糖仪实时采集", ts),
            ("vit_zh1", "elder_zhao", 5.6, 4.6, 126, 78, 68, "智能手环/便携血糖仪实时采集", ts),
            ("vit_c1", "elder_chen", 5.9, 4.8, 128, 80, 76, "智能手环/便携血糖仪实时采集", ts),
        ]
        conn.executemany(
            "INSERT INTO vitals VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            vitals,
        )


def list_elders() -> List[ElderProfile]:
    with get_conn() as conn:
        rows = conn.execute("SELECT * FROM elders").fetchall()
        return [ElderProfile(**dict(r)) for r in rows]


def get_elder(elder_id: str) -> Optional[ElderProfile]:
    with get_conn() as conn:
        row = conn.execute("SELECT * FROM elders WHERE id = ?", (elder_id,)).fetchone()
        return ElderProfile(**dict(row)) if row else None


def create_elder(
    name: str,
    age: int,
    room: str,
    persona: str = "性格温和，喜欢日常陪伴聊天",
    medical_notes: str = "常规日常照护，任何身体不适需第一时间通知值班护理员。",
) -> ElderProfile:
    ts = now_str()
    eid = short_id("elder")
    avatar_text = name.strip()[0] if name.strip() else "老"
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO elders VALUES (?, ?, ?, ?, ?, ?, ?)",
            (eid, name, age, room, avatar_text, persona, medical_notes),
        )
        conn.execute(
            "INSERT INTO elder_live_state VALUES (?, ?, ?, ?, ?)",
            (eid, f"{room}（室内信标定位）", ts, "idle", None),
        )
        conn.execute(
            "INSERT INTO messages VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            (
                short_id("msg"),
                eid,
                "agent",
                f"{name}您好呀！我是您的暖心陪伴助手小伴，以后每天陪您聊聊天、提醒您按时作息。",
                "proactive_care",
                0,
                None,
                ts,
            ),
        )
    return get_elder(eid)  # type: ignore


def get_all_elders_overview() -> List[dict]:
    elders = list_elders()
    all_tickets = list_tickets()
    result = []
    for e in elders:
        live = get_live_state(e.id)
        mems = list_memories(e.id, active_only=True)
        med_mem = next((m.value for m in mems if m.key == "today_med_checkin"), "待核对")
        e_tickets = [t for t in all_tickets if t.elder_id == e.id and t.status == "pending"]
        risk_count = len([t for t in e_tickets if t.ticket_type == "high_risk_medical"])
        result.append(
            {
                "elder": e,
                "live_state": live,
                "med_status": med_mem,
                "pending_tickets": len(e_tickets),
                "high_risk_count": risk_count,
            }
        )
    return result


def list_memories(elder_id: str, active_only: bool = False) -> List[MemoryItem]:
    query = "SELECT * FROM memories WHERE elder_id = ?"
    params: list = [elder_id]
    if active_only:
        query += " AND status = 'active'"
    query += " ORDER BY updated_at DESC, id DESC"
    with get_conn() as conn:
        rows = conn.execute(query, params).fetchall()
        return [MemoryItem(**dict(r)) for r in rows]


def upsert_memory(
    elder_id: str,
    category: str,
    key: str,
    new_value: str,
    source: str,
    reason: str,
    is_correction: bool = False,
) -> MemoryItem:
    ts = now_str()
    with get_conn() as conn:
        existing = conn.execute(
            "SELECT * FROM memories WHERE elder_id = ? AND key = ? AND status = 'active' ORDER BY updated_at DESC LIMIT 1",
            (elder_id, key),
        ).fetchone()

        new_id = short_id("mem")
        if existing:
            old_value = existing["value"]
            conn.execute(
                "UPDATE memories SET status = 'deprecated', updated_at = ?, replaced_by = ? WHERE id = ?",
                (ts, new_id, existing["id"]),
            )
            action = "correct" if is_correction else "update"
            conn.execute(
                "INSERT INTO memory_diffs VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                (short_id("diff"), elder_id, action, key, old_value, new_value, reason, source, ts),
            )
        else:
            conn.execute(
                "INSERT INTO memory_diffs VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                (short_id("diff"), elder_id, "create", key, None, new_value, reason, source, ts),
            )

        conn.execute(
            "INSERT INTO memories VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (new_id, elder_id, category, key, new_value, "active", source, ts, ts, None),
        )
        row = conn.execute("SELECT * FROM memories WHERE id = ?", (new_id,)).fetchone()
        return MemoryItem(**dict(row))


def list_memory_diffs(elder_id: str) -> List[MemoryDiffLog]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM memory_diffs WHERE elder_id = ? ORDER BY timestamp DESC, id DESC",
            (elder_id,),
        ).fetchall()
        return [MemoryDiffLog(**dict(r)) for r in rows]


def list_reminders(elder_id: str) -> List[ReminderTask]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM reminders WHERE elder_id = ? ORDER BY created_at DESC",
            (elder_id,),
        ).fetchall()
        return [
            ReminderTask(
                **{
                    **dict(r),
                    "requires_human_confirm": bool(r["requires_human_confirm"]),
                }
            )
            for r in rows
        ]


def create_reminder(
    elder_id: str,
    title: str,
    time_str: str,
    category: str = "life",
    requires_human_confirm: bool = False,
    created_by: str = "caregiver",
) -> ReminderTask:
    ts = now_str()
    rem_id = short_id("rem")
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO reminders VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (rem_id, elder_id, title, time_str, category, int(requires_human_confirm), "pending", created_by, ts),
        )
        row = conn.execute("SELECT * FROM reminders WHERE id = ?", (rem_id,)).fetchone()
        return ReminderTask(
            **{
                **dict(row),
                "requires_human_confirm": bool(row["requires_human_confirm"]),
            }
        )


def update_reminder_status(reminder_id: str, status: str) -> Optional[ReminderTask]:
    with get_conn() as conn:
        conn.execute("UPDATE reminders SET status = ? WHERE id = ?", (status, reminder_id))
        row = conn.execute("SELECT * FROM reminders WHERE id = ?", (reminder_id,)).fetchone()
        if not row:
            return None
        return ReminderTask(
            **{
                **dict(row),
                "requires_human_confirm": bool(row["requires_human_confirm"]),
            }
        )


def delete_reminder(reminder_id: str) -> bool:
    with get_conn() as conn:
        cur = conn.execute("DELETE FROM reminders WHERE id = ?", (reminder_id,))
        return cur.rowcount > 0


def list_tickets(elder_id: Optional[str] = None) -> List[CaregiverTicket]:
    with get_conn() as conn:
        if elder_id:
            rows = conn.execute(
                "SELECT * FROM tickets WHERE elder_id = ? ORDER BY CASE WHEN status='pending' THEN 0 ELSE 1 END, created_at DESC",
                (elder_id,),
            ).fetchall()
        else:
            rows = conn.execute(
                "SELECT * FROM tickets ORDER BY CASE WHEN status='pending' THEN 0 ELSE 1 END, created_at DESC"
            ).fetchall()
        return [CaregiverTicket(**dict(r)) for r in rows]


def create_ticket(
    elder_id: str,
    elder_name: str,
    ticket_type: str,
    original_quote: str,
    summary: str,
) -> CaregiverTicket:
    ts = now_str()
    tid = short_id("tkt")
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO tickets VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (tid, elder_id, elder_name, ticket_type, original_quote, summary, "pending", None, ts, None),
        )
        row = conn.execute("SELECT * FROM tickets WHERE id = ?", (tid,)).fetchone()
        return CaregiverTicket(**dict(row))


def confirm_ticket(ticket_id: str, operator: str = "小李护理员") -> Optional[CaregiverTicket]:
    ts = now_str()
    with get_conn() as conn:
        conn.execute(
            "UPDATE tickets SET status = 'confirmed', confirmed_by = ?, confirmed_at = ? WHERE id = ?",
            (operator, ts, ticket_id),
        )
        row = conn.execute("SELECT * FROM tickets WHERE id = ?", (ticket_id,)).fetchone()
        return CaregiverTicket(**dict(row)) if row else None


def list_messages(elder_id: str, limit: int = 50) -> List[ChatMessage]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM messages WHERE elder_id = ? ORDER BY rowid DESC LIMIT ?",
            (elder_id, limit),
        ).fetchall()
        return [
            ChatMessage(**{**dict(r), "safety_triggered": bool(r["safety_triggered"])})
            for r in reversed(rows)
        ]


def add_message(
    elder_id: str,
    role: str,
    content: str,
    intent: str = "chat",
    safety_triggered: bool = False,
    audio_url: Optional[str] = None,
) -> ChatMessage:
    ts = now_str()
    mid = short_id("msg")
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO messages VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            (mid, elder_id, role, content, intent, int(safety_triggered), audio_url, ts),
        )
        row = conn.execute("SELECT * FROM messages WHERE id = ?", (mid,)).fetchone()
        return ChatMessage(**{**dict(row), "safety_triggered": bool(row["safety_triggered"])})


_music_states: dict[str, dict] = {}


def update_music_state(
    elder_id: str,
    title: Optional[str],
    artist: Optional[str],
    url: Optional[str],
    cover: Optional[str] = None,
) -> dict:
    if url:
        _music_states[elder_id] = {
            "music_title": title or "未知曲目",
            "music_artist": artist or "群星",
            "music_url": url,
            "music_cover": cover or "",
            "music_updated_at": now_str(),
        }
    else:
        _music_states.pop(elder_id, None)
    return get_live_state(elder_id)


def get_live_state(elder_id: str) -> dict:
    with get_conn() as conn:
        row = conn.execute("SELECT * FROM elder_live_state WHERE elder_id = ?", (elder_id,)).fetchone()
        if not row:
            ts = now_str()
            base = {
                "elder_id": elder_id,
                "location": "院内公共区域（信标定位）",
                "location_updated_at": ts,
                "call_status": "idle",
                "caller_name": None,
            }
        else:
            base = dict(row)
    music = _music_states.get(elder_id) or {
        "music_title": None,
        "music_artist": None,
        "music_url": None,
        "music_cover": None,
        "music_updated_at": None,
    }
    base.update(music)
    return base


def update_call_state(elder_id: str, call_status: str, caller_name: Optional[str] = None) -> dict:
    with get_conn() as conn:
        conn.execute(
            "UPDATE elder_live_state SET call_status = ?, caller_name = ? WHERE elder_id = ?",
            (call_status, caller_name, elder_id),
        )
    return get_live_state(elder_id)


def update_location(elder_id: str, location: str) -> dict:
    ts = now_str()
    with get_conn() as conn:
        conn.execute(
            "UPDATE elder_live_state SET location = ?, location_updated_at = ? WHERE elder_id = ?",
            (location, ts, elder_id),
        )
    return get_live_state(elder_id)


def create_inquiry(elder_id: str, elder_name: str, question: str) -> dict:
    ts = now_str()
    iid = short_id("inq")
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO inquiries VALUES (?, ?, ?, ?, NULL, 'pending', ?, NULL)",
            (iid, elder_id, elder_name, question, ts),
        )
        row = conn.execute("SELECT * FROM inquiries WHERE id = ?", (iid,)).fetchone()
        return dict(row)


def get_pending_inquiry(elder_id: str) -> Optional[dict]:
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM inquiries WHERE elder_id = ? AND status = 'pending' ORDER BY created_at DESC LIMIT 1",
            (elder_id,),
        ).fetchone()
        return dict(row) if row else None


def answer_inquiry(inquiry_id: str, answer: str) -> Optional[dict]:
    ts = now_str()
    with get_conn() as conn:
        conn.execute(
            "UPDATE inquiries SET status = 'answered', answer = ?, answered_at = ? WHERE id = ?",
            (answer, ts, inquiry_id),
        )
        row = conn.execute("SELECT * FROM inquiries WHERE id = ?", (inquiry_id,)).fetchone()
        return dict(row) if row else None


def list_answered_inquiries() -> List[dict]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM inquiries WHERE status = 'answered' ORDER BY answered_at DESC LIMIT 20"
        ).fetchall()
        return [dict(r) for r in rows]


def get_latest_vital(elder_id: str) -> Optional[dict]:
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM vitals WHERE elder_id = ? ORDER BY recorded_at DESC, rowid DESC LIMIT 1",
            (elder_id,),
        ).fetchone()
        return dict(row) if row else None


def list_vitals(elder_id: str, limit: int = 10) -> List[dict]:
    with get_conn() as conn:
        rows = conn.execute(
            "SELECT * FROM vitals WHERE elder_id = ? ORDER BY recorded_at DESC, rowid DESC LIMIT ?",
            (elder_id, limit),
        ).fetchall()
        return [dict(r) for r in rows]


def add_vital_reading(
    elder_id: str,
    blood_sugar: float,
    blood_lipid: float,
    systolic_bp: int,
    diastolic_bp: int,
    heart_rate: int,
    source: str = "老人端穿戴设备实时采集",
) -> dict:
    ts = now_str()
    vid = short_id("vit")
    with get_conn() as conn:
        conn.execute(
            "INSERT INTO vitals VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (vid, elder_id, blood_sugar, blood_lipid, systolic_bp, diastolic_bp, heart_rate, source, ts),
        )
        row = conn.execute("SELECT * FROM vitals WHERE id = ?", (vid,)).fetchone()
        return dict(row)

