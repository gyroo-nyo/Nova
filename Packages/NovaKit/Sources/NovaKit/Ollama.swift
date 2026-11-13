import Foundation

/// A local model that reads and fixes code. Only Ollama today; a protocol so tests can fake it.
public protocol CodeModel: Sendable {
    /// Whether it's running with its model pulled.
    func isReady() async -> Bool
    func complete(_ prompt: String, system: String) async throws -> String
}

/// Ollama on this Mac (`brew install ollama`, `ollama pull qwen2.5-coder:7b`). Nothing leaves the Mac.
public struct Ollama: CodeModel {
    public static let defaultModel = "qwen2.5-coder:7b"
    public var model: String
    let base = URL(string: "http://127.0.0.1:11434")!

    public init(model: String = UserDefaults.standard.string(forKey: "ollamaModel") ?? Self.defaultModel) {
        self.model = model
    }

    public func isReady() async -> Bool {
        var request = URLRequest(url: base.appending(path: "api/tags"))
        request.timeoutInterval = 1.5
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let tags = try? JSONDecoder().decode(Tags.self, from: data) else { return false }
        return tags.models.contains { $0.name == model || $0.name == model + ":latest" }
    }

    public func complete(_ prompt: String, system: String) async throws -> String {
        var request = URLRequest(url: base.appending(path: "api/generate"))
        request.httpMethod = "POST"
        request.timeoutInterval = 120 // a cold start loads ~5 GB first
        request.httpBody = try JSONEncoder().encode(Generate(
            model: model, prompt: prompt, system: system, stream: false,
            options: .init(temperature: 0.1, num_ctx: 8192, num_predict: 700), keep_alive: "15m"))
        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode(Answer.self, from: data).response
    }

    private struct Tags: Decodable { struct Model: Decodable { let name: String }; let models: [Model] }
    private struct Generate: Encodable {
        struct Options: Encodable { let temperature: Double; let num_ctx: Int; let num_predict: Int }
        let model, prompt, system: String
        let stream: Bool
        let options: Options
        let keep_alive: String
    }
    private struct Answer: Decodable { let response: String }
}
