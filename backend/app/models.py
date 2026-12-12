from typing import Literal, Optional
from pydantic import BaseModel


class ElderProfile(BaseModel):
    id: str
    name: str
    age: int
    room: str
    avatar_text: str
    persona: str
    medical_notes: str


class MemoryItem(BaseModel):
    id: str
    elder_id: str
    category: Literal["identity", "preference", "diet", "schedule", "family", "habit"]
    key: str
    value: str
    status: Literal["active", "deprecated"] = "active"
    source: Literal["elder_voice", "caregiver", "system"] = "system"
    created_at: str
    updated_at: str
    replaced_by: Optional[str] = None


class MemoryDiffLog(BaseModel):
    id: str
    elder_id: str
    action: Literal["create", "update", "correct"]
    key: str
    old_value: Optional[str] = None
    new_value: str
    reason: str
    source: str
    timestamp: str


class ReminderTask(BaseModel):
    id: str
    elder_id: str
    title: str
    time_str: str
    category: Literal["life", "activity", "medication_reminder"] = "life"
    requires_human_confirm: bool = False
    status: Literal["pending", "notified", "completed", "confirmed"] = "pending"
    created_by: Literal["caregiver", "elder", "agent"] = "caregiver"
    created_at: str


class CaregiverTicket(BaseModel):
    id: str
    elder_id: str
    elder_name: str
    ticket_type: Literal["high_risk_medical", "life_request"]
    original_quote: str
    summary: str
    status: Literal["pending", "confirmed"] = "pending"
    confirmed_by: Optional[str] = None
    created_at: str
    confirmed_at: Optional[str] = None


class ChatMessage(BaseModel):
    id: str
    elder_id: str
    role: Literal["elder", "agent"]
    content: str
    intent: str = "chat"
    safety_triggered: bool = False
    audio_url: Optional[str] = None
    timestamp: str


class ChatRequest(BaseModel):
    elder_id: str
    message: str
    with_audio: bool = True
    local_memories: Optional[List[str]] = None


class CaregiverCommandRequest(BaseModel):
    elder_id: str
    command: str
    operator: str = "小李护理员"


class ProactiveRequest(BaseModel):
    elder_id: str
    trigger_type: Literal["idle", "schedule", "mood", "caregiver_push"] = "idle"
    custom_topic: Optional[str] = None
    with_audio: bool = True


class ReminderCreateRequest(BaseModel):
    elder_id: str
    title: str
    time_str: str
    category: Literal["life", "activity", "medication_reminder"] = "life"
    requires_human_confirm: bool = False


class MemoryUpsertRequest(BaseModel):
    elder_id: str
    category: Literal["identity", "preference", "diet", "schedule", "family", "habit"]
    key: str
    value: str
    reason: str = "护工端手动维护"


class RuntimeConfigUpdate(BaseModel):
    ai_provider: Optional[str] = None
    ai_api_key: Optional[str] = None
    ai_base_url: Optional[str] = None
    ai_model: Optional[str] = None
    asr_provider: Optional[str] = None
    asr_api_key: Optional[str] = None
    asr_base_url: Optional[str] = None
    tts_provider: Optional[str] = None
    tts_voice: Optional[str] = None
    tts_rate: Optional[str] = None
    doubao_app_id: Optional[str] = None
    doubao_access_token: Optional[str] = None
