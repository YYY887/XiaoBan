import Foundation

@MainActor
final class APIClient {
    static let shared = APIClient()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 15
        cfg.waitsForConnectivity = true
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    var baseURL: String {
        get {
            let saved = UserDefaults.standard.string(forKey: "server_base_url") ?? ""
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
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "server_base_url")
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

    func sendChat(elderId: String, message: String, localMemories: [String] = []) async throws -> ChatActionResponse {
        let url = try makeURL("/api/elder/chat")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["elder_id": elderId, "message": message, "with_audio": true]
        if !localMemories.isEmpty {
            body["local_memories"] = localMemories
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(ChatActionResponse.self, from: data)
    }

    func triggerProactive(elderId: String, triggerType: String) async throws -> ProactiveResponse {
        let url = try makeURL("/api/elder/proactive")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["elder_id": elderId, "trigger_type": triggerType, "with_audio": true]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(ProactiveResponse.self, from: data)
    }

    func uploadASR(wavData: Data) async throws -> ASRResponse {
        let url = try makeURL("/api/voice/asr")
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"voice.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(wavData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(ASRResponse.self, from: data)
    }

    func fetchTTS(text: String) async throws -> TTSResponse {
        let url = try makeURL("/api/voice/tts")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = ["text": text]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(TTSResponse.self, from: data)
    }

    func downloadAudioData(audioPath: String) async throws -> Data {
        let url = try makeURL(audioPath)
        let (data, _) = try await session.data(from: url)
        return data
    }

    func callCaregiver(elderId: String) async throws {
        let url = try makeURL("/api/elder/call-caregiver/\(elderId)")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try await session.data(for: req)
    }

    func callFamily(elderId: String) async throws {
        let url = try makeURL("/api/elder/call-family/\(elderId)")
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

    func reportFall(elderId: String, gForce: Double) async throws {
        let url = try makeURL("/api/elder/\(elderId)/fall")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["g_force": gForce, "note": "iPhone 传感器检测到疑似剧烈跌倒"]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await session.data(for: req)
    }

    func switchProviderPreset(_ provider: String) async throws {
        let url = try makeURL("/api/config/preset/\(provider)")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try await session.data(for: req)
    }

    func stopMusic(elderId: String) async throws {
        let url = try makeURL("/api/elder/\(elderId)/music/stop")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        _ = try await session.data(for: req)
    }

    func uploadVision(elderId: String, imageData: Data, question: String = "请帮我看看这是什么，用简单的话告诉我") async throws -> ChatActionResponse {
        let url = try makeURL("/api/elder/vision")
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"elder_id\"\r\n\r\n\(elderId)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"question\"\r\n\r\n\(question)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"photo.jpg\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(imageData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(ChatActionResponse.self, from: data)
    }
}
