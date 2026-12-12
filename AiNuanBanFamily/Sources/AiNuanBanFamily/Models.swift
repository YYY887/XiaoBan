import Foundation

struct ElderProfile: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let age: Int
    let room: String
    let avatar_text: String
}

struct ElderLiveState: Codable, Sendable {
    let elder_id: String
    let location: String
    let call_status: String
    let caller_name: String?
}

struct ElderStateResponse: Codable, Sendable {
    let elder: ElderProfile
    let live_state: ElderLiveState
}

struct FamilyReportResponse: Codable, Sendable {
    let elder_name: String
    let room: String
    let mood_summary: String
    let highlights: [String]
    let care_confirmed: [String]
    let pending_notice: String
    let interaction_count: Int
}
