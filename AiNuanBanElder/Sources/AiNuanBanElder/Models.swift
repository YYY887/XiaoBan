import Foundation

struct ElderProfile: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let age: Int
    let room: String
    let avatar_text: String
    let persona: String
    let medical_notes: String
}

struct ElderLiveState: Codable, Sendable {
    let elder_id: String
    let location: String
    let location_updated_at: String
    let call_status: String
    let caller_name: String?
    let music_title: String?
    let music_artist: String?
    let music_url: String?
    let music_cover: String?
    let music_updated_at: String?
}

struct ReminderTask: Codable, Identifiable, Sendable {
    let id: String
    let elder_id: String
    let title: String
    let time_str: String
    let category: String
    let requires_human_confirm: Bool
    let status: String
    let created_by: String
    let created_at: String
}

struct ChatMessage: Codable, Identifiable, Sendable {
    let id: String
    let elder_id: String
    let role: String
    let content: String
    let intent: String
    let safety_triggered: Bool
    let audio_url: String?
    let timestamp: String
}

struct MemoryItem: Codable, Sendable {
    let id: String
    let category: String
    let key: String
    let value: String
    let status: String
}

struct ElderStateResponse: Codable, Sendable {
    let elder: ElderProfile
    let live_state: ElderLiveState
    let reminders: [ReminderTask]
    let messages: [ChatMessage]
    let memories: [MemoryItem]?
}

struct ChatActionResponse: Codable, Sendable {
    let message: ChatMessage
    let safety_triggered: Bool
    let memory_updated: Bool
    let call_caregiver: Bool?
    let call_family: Bool?
    let open_camera: Bool?
}

struct ProactiveResponse: Codable, Sendable {
    let message: ChatMessage
}

struct ASRResponse: Codable, Sendable {
    let ok: Bool
    let text: String
    let message: String?
}

struct TTSResponse: Codable, Sendable {
    let ok: Bool
    let audio_url: String?
}
