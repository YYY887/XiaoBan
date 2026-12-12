from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    AI_PROVIDER: str = "mimo"  # mimo | doubao | openai
    AI_API_KEY: str = ""
    AI_BASE_URL: str = "https://api.xiaomimimo.com/v1"
    AI_MODEL: str = "mimo-v2.6-flash"

    ASR_PROVIDER: str = "mimo"  # mimo | doubao | openai
    ASR_API_KEY: str = ""
    ASR_BASE_URL: str = "https://api.xiaomimimo.com/v1"
    ASR_MODEL: str = "mimo-v2.5-asr"

    TTS_PROVIDER: str = "doubao"  # mimo | doubao | edge | openai
    TTS_VOICE: str = "multi_female_tianmeitaozi_v3_uranus_bigtts"
    TTS_RATE: str = "-15%"
    TTS_API_KEY: str = ""
    TTS_BASE_URL: str = "https://api.xiaomimimo.com/v1"
    TTS_MODEL: str = "mimo-v2.5-tts"

    # 预设密钥备份（用于一键全套切换 小米MiMo <-> 豆包）
    MIMO_API_KEY: str = "sk-c6q5f2ccomkrbwzv704fo69u5lukxg0lsfo883xiwn3t0f51"
    DOUBAO_ARK_API_KEY: str = "997ec87b-afa0-4102-a585-273317866746"

    # 豆包 / 火山引擎语音专用配置（可选）
    DOUBAO_APP_ID: str = ""
    DOUBAO_ACCESS_TOKEN: str = ""
    DOUBAO_APP_KEY: str = "PlgvMymc7f3tQnJ6"
    DOUBAO_REALTIME_SPEAKER: str = "multi_female_tianmeitaozi_v3_uranus_bigtts"
    DOUBAO_TTS_CLUSTER: str = "volcano_tts"
    DOUBAO_ASR_CLUSTER: str = "volcengine_input_common"


settings = Settings()


def apply_provider_preset(provider: str) -> None:
    p = provider.strip().lower()
    if p == "mimo":
        mimo_key = settings.MIMO_API_KEY or settings.TTS_API_KEY or settings.ASR_API_KEY
        settings.AI_PROVIDER = "mimo"
        settings.AI_API_KEY = mimo_key
        settings.AI_BASE_URL = "https://api.xiaomimimo.com/v1"
        settings.AI_MODEL = "mimo-v2.6-flash"
        settings.ASR_PROVIDER = "mimo"
        settings.ASR_API_KEY = mimo_key
        settings.ASR_BASE_URL = "https://api.xiaomimimo.com/v1"
        settings.ASR_MODEL = "mimo-v2.5-asr"
        settings.TTS_PROVIDER = "mimo"
        settings.TTS_API_KEY = mimo_key
        settings.TTS_BASE_URL = "https://api.xiaomimimo.com/v1"
        settings.TTS_MODEL = "mimo-v2.5-tts"
        settings.TTS_VOICE = "mimo_default"
    elif p == "doubao":
        ark_key = settings.DOUBAO_ARK_API_KEY or settings.AI_API_KEY
        settings.AI_PROVIDER = "doubao"
        settings.AI_API_KEY = ark_key
        settings.AI_BASE_URL = "https://ark.cn-beijing.volces.com/api/v3"
        settings.AI_MODEL = "doubao-seed-2-0-mini-260428"
        settings.ASR_PROVIDER = "doubao"
        settings.TTS_PROVIDER = "doubao"
        settings.TTS_VOICE = settings.DOUBAO_REALTIME_SPEAKER or "multi_female_tianmeitaozi_v3_uranus_bigtts"
