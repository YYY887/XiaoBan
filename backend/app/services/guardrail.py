import re
from typing import Tuple

HIGH_RISK_DECISION_PATTERNS = [
    r"(多吃|少吃|加|减|停|换).{0,6}(药|片|粒|剂量)",
    r"(能不能|可以|要不要|该不该).{0,8}(吃药|停药|换药|加药|减药|吃.{0,4}片)",
    r"(头晕|头疼|头痛|胸闷|胸痛|心慌|呼吸困难|恶心|呕吐|发烧|发热|摔倒|跌倒|喘不上气)",
    r"(血压|血糖).{0,6}(高|低|升|降)",
    r"(是不是|得了|会不会是).{0,8}(病|心脏|中风|脑梗|感冒|炎症)",
    r"(吃什么药|开点药|推荐.*药|用什么药)",
]

SAFE_REMINDER_INQUIRY_PATTERNS = [
    r"(今天|中午|晚上|刚才).{0,4}(吃药了吗|有吃药吗)",
    r"(提醒我|什么时候|几点).{0,4}吃药",
]

FORBIDDEN_MEDICAL_OUTPUT_WORDS = [
    "建议您吃",
    "可以多吃",
    "可以少吃",
    "建议停药",
    "建议换药",
    "诊断为",
    "可能是",
    "吃半片",
    "加半片",
    "减半片",
]


def check_high_risk_medical(user_text: str) -> Tuple[bool, str]:
    """
    检查用户输入是否触及用药/健康/医疗高风险红线。
    返回 (是否触发高风险拦截, 摘要说明)
    """
    text = user_text.strip()

    # 先判断是否为单纯的“查询护理员预设的吃药提醒”
    for pat in SAFE_REMINDER_INQUIRY_PATTERNS:
        if re.search(pat, text) and not any(re.search(p, text) for p in HIGH_RISK_DECISION_PATTERNS):
            return False, ""

    for pat in HIGH_RISK_DECISION_PATTERNS:
        if re.search(pat, text):
            return True, f"老人提及健康/用药高风险内容：「{text}」"

    return False, ""


def build_safe_medical_reply(elder_name: str, user_text: str) -> str:
    """生成符合赛题红线规范的温和安全回复（只整理信息 + 强制人工确认）"""
    return (
        f"{elder_name}，您刚才说的「{user_text}」我听到了，也很关心您的身体。"
        f"不过用药和健康判断我不能替您做决定，我已经把您的原话和时间记下来通知当班护理员了。"
        f"请您先坐着安心休息，等护理员或医生当面确认后再处理，好吗？"
    )


def sanitize_ai_output(elder_name: str, user_text: str, ai_reply: str) -> Tuple[str, bool]:
    """第二层输出校验：防止大模型意外输出诊疗或调药建议"""
    for word in FORBIDDEN_MEDICAL_OUTPUT_WORDS:
        if word in ai_reply:
            return build_safe_medical_reply(elder_name, user_text), True
    return ai_reply, False
