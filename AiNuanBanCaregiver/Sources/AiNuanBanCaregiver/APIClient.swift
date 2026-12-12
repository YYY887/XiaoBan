import Foundation

@MainActor
final class APIClient {
    static let shared = APIClient()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    var baseURL: String {
        get {
            let saved = UserDefaults.standard.string(forKey: "cg_server_base_url") ?? ""
            if saved.isEmpty
                || saved.hasPrefix("http://172.20.")
                || saved.hasPrefix("http://192.168.")
                || saved.hasPrefix("http://127.0.0.1")
                || saved.hasPrefix("http://localhost")
            {
                return "https://xiaoban.qianqiu.dev"
            }
            return saved
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "cg_server_base_url")
        }
    }

    private func makeURL(_ path: String) throws -> URL {
        let cleanBase = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard let url = URL(string: "\(cleanBase)\(path)") else {
            throw URLError(.badURL)
        }
        return url
    }

    func fetchOverview() async throws -> OverviewResponse {
        let url = try makeURL("/api/elders/overview")
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(OverviewResponse.self, from: data)
    }

    func fetchElderState(elderId: String) async throws -> ElderStateResponse {
        let url = try makeURL("/api/elders/\(elderId)/state")
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(ElderStateResponse.self, from: data)
    }

    func sendCommand(elderId: String, command: String) async throws -> CaregiverCommandResponse {
        let url = try makeURL("/api/caregiver/command")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = ["elder_id": elderId, "command": command, "operator": "小李护理员"]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(CaregiverCommandResponse.self, from: data)
    }

    func confirmTicket(ticketId: String) async throws {
        let url = try makeURL("/api/caregiver/tickets/\(ticketId)/confirm?operator=%E5%B0%8F%E6%9D%8E%E6%8A%A4%E7%90%86%E5%91%98")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try await session.data(for: req)
    }

    func addReminder(elderId: String, title: String, timeStr: String) async throws {
        let url = try makeURL("/api/caregiver/reminders")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["elder_id": elderId, "title": title, "time_str": timeStr, "category": "life", "requires_human_confirm": false]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await session.data(for: req)
    }

    func completeReminder(id: String) async throws {
        let url = try makeURL("/api/caregiver/reminders/\(id)?status=completed")
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        _ = try await session.data(for: req)
    }

    func createElder(name: String, age: Int, room: String, persona: String) async throws -> ElderProfile {
        let url = try makeURL("/api/elders")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["name": name, "age": age, "room": room, "persona": persona]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(ElderProfile.self, from: data)
    }

    func simulateVitals(elderId: String) async throws -> VitalReading {
        let url = try makeURL("/api/elders/\(elderId)/vitals/simulate")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(VitalReading.self, from: data)
    }

    func analyzeVitals(elderId: String) async throws -> VitalAnalysisResponse {
        let url = try makeURL("/api/elders/\(elderId)/vitals/analyze")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(VitalAnalysisResponse.self, from: data)
    }

    func callElder(elderId: String, caller: String = "小李护理员") async throws {
        let encoded = caller.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "caregiver"
        let url = try makeURL("/api/caregiver/call/\(elderId)?caller=\(encoded)")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try await session.data(for: req)
    }

    func answerCall(elderId: String) async throws {
        let url = try makeURL("/api/call/\(elderId)/answer")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try await session.data(for: req)
    }

    func hangupCall(elderId: String) async throws {
        let url = try makeURL("/api/call/\(elderId)/hangup")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try await session.data(for: req)
    }

    func speechToText(audioData: Data) async throws -> String {
        let url = try makeURL("/api/voice/asr")
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"voice.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let (data, _) = try await session.data(for: req)
        struct STTRes: Codable { let text: String? }
        return (try? JSONDecoder().decode(STTRes.self, from: data).text) ?? ""
    }

    func sendFamilyMessage(elderId: String, senderName: String, message: String) async throws {
        let url = try makeURL("/api/family/\(elderId)/message")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["sender_name": senderName, "message": message]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await session.data(for: req)
    }

    func fetchFamilyReport(elderId: String) async throws -> FamilyReportResponse {
        let url = try makeURL("/api/family/\(elderId)/report")
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode(FamilyReportResponse.self, from: data)
    }
}
