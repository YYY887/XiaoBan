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
            let saved = UserDefaults.standard.string(forKey: "fm_server_base_url") ?? ""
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
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "fm_server_base_url")
        }
    }

    private func makeURL(_ path: String) throws -> URL {
        let cleanBase = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard let url = URL(string: "\(cleanBase)\(path)") else {
            throw URLError(.badURL)
        }
        return url
    }

    func fetchElders() async throws -> [ElderProfile] {
        let url = try makeURL("/api/elders")
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode([ElderProfile].self, from: data)
    }

    func fetchElderState(elderId: String) async throws -> ElderStateResponse {
        let url = try makeURL("/api/elders/\(elderId)/state")
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(ElderStateResponse.self, from: data)
    }

    func fetchReport(elderId: String) async throws -> FamilyReportResponse {
        let url = try makeURL("/api/family/\(elderId)/report")
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(FamilyReportResponse.self, from: data)
    }

    func sendFamilyMessage(elderId: String, senderName: String, message: String) async throws {
        let url = try makeURL("/api/family/\(elderId)/message")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = ["sender_name": senderName, "message": message]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await session.data(for: req)
    }

    func addReminder(elderId: String, title: String, timeStr: String) async throws {
        let url = try makeURL("/api/caregiver/reminders")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["elder_id": elderId, "title": "【家属提醒】\(title)", "time_str": timeStr, "category": "life", "requires_human_confirm": false]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await session.data(for: req)
    }

    func callElder(elderId: String, caller: String) async throws {
        let encoded = caller.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "family"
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
}
