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
}

struct VitalReading: Codable, Sendable {
    let id: String
    let elder_id: String
    let blood_sugar: Double
    let blood_lipid: Double
    let systolic_bp: Int
    let diastolic_bp: Int
    let heart_rate: Int
    let source: String
    let recorded_at: String
}

struct VitalAnalysisResponse: Codable, Sendable {
    let risk_level: String
    let summary: String
    let precautions: [String]
    let disclaimer: String
}

struct MemoryItem: Codable, Identifiable, Sendable {
    let id: String
    let elder_id: String
    let category: String
    let key: String
    let value: String
    let status: String
    let source: String
    let updated_at: String
}

struct MemoryDiffLog: Codable, Identifiable, Sendable {
    let id: String
    let elder_id: String
    let action: String
    let key: String
    let old_value: String?
    let new_value: String
    let reason: String
    let timestamp: String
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
}

struct CaregiverTicket: Codable, Identifiable, Sendable {
    let id: String
    let elder_id: String
    let elder_name: String
    let ticket_type: String
    let original_quote: String
    let summary: String
    let status: String
    let confirmed_by: String?
    let created_at: String
    let confirmed_at: String?
}

struct AnsweredInquiry: Codable, Identifiable, Sendable {
    let id: String
    let elder_id: String
    let elder_name: String
    let question: String
    let answer: String?
    let status: String
}

struct ResidentOverviewItem: Codable, Identifiable, Sendable {
    var id: String { elder.id }
    let elder: ElderProfile
    let live_state: ElderLiveState
    let med_status: String
    let pending_tickets: Int
    let high_risk_count: Int
}

struct OverviewResponse: Codable, Sendable {
    let residents: [ResidentOverviewItem]
    let global_pending_tickets: [CaregiverTicket]
    let answered_inquiries: [AnsweredInquiry]?
}

struct ElderStateResponse: Codable, Sendable {
    let elder: ElderProfile
    let live_state: ElderLiveState
    let latest_vital: VitalReading?
    let memories: [MemoryItem]
    let memory_diffs: [MemoryDiffLog]
    let reminders: [ReminderTask]
    let tickets: [CaregiverTicket]
}

struct CaregiverCommandResponse: Codable, Sendable {
    let ok: Bool?
    let ack: String
    let actions_taken: [String]?
}

struct FamilyReportResponse: Codable, Sendable {
    let elder_name: String
    let room: String?
    let location: String?
    let summary: String?
    let mood_summary: String?
    let elder_quotes: [String]?
    let highlights: [String]?
    let care_confirmed: [String]?
    let pending_notice: String?
    let interaction_count: Int?
    let med_status: String?
    let vital: VitalReading?
}
