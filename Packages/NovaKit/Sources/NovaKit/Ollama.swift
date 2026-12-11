import Foundation
import Synchronization

/// A local model that reads and fixes code. Only Ollama today; a protocol so tests can fake it.
public protocol CodeModel: Sendable {
    /// Whether it's running with its model pulled.
    func isReady() async -> Bool
    func complete(_ prompt: String, system: String) async throws -> String
    /// Like `isReady`, but starts the model's server first when it isn't running.
    func ensureRunning() async -> Bool
}

public extension CodeModel {
    func ensureRunning() async -> Bool { await isReady() }
}

/// Ollama on this Mac (`brew install ollama`, `ollama pull qwen3:8b`). Nothing leaves the Mac.
/// Reads and fixes code ("what's wrong here", "fix this", the merge for "paste it").
public struct Ollama: CodeModel {
    public static let defaultModel = "qwen3:8b"
    public var model: String
    let base = URL(string: "http://127.0.0.1:11434")!

    public init(model: String = UserDefaults.standard.string(forKey: "ollamaModel") ?? Self.defaultModel) {
        self.model = model
    }

    /// Only looks: never starts the server (see `ensureRunning`).
    public func isReady() async -> Bool {
        await hasModel() ?? false
    }

    /// Ollama doesn't run at login: when it isn't up, Nova starts `ollama serve` and waits for it.
    /// Only for code help ("what's wrong here", "fix this", "paste it").
    public func ensureRunning() async -> Bool {
        if let ready = await hasModel() { return ready }
        guard Self.startServer() else { return false }
        for _ in 0..<40 { // up to 10 s for the port to come up
            try? await Task.sleep(for: .milliseconds(250))
            if let ready = await hasModel() { return ready }
        }
        return false
    }

    /// Whether the model is pulled; nil when nothing answers on the port.
    private func hasModel() async -> Bool? {
        var request = URLRequest(url: base.appending(path: "api/tags"))
        request.timeoutInterval = 1.5
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        guard let tags = try? JSONDecoder().decode(Tags.self, from: data) else { return false }
        return tags.models.contains { $0.name == model || $0.name == model + ":latest" }
    }

    /// The `ollama serve` Nova started, if any. Stopped when Nova quits (`stopServer`).
    private static let server = Mutex<Process?>(nil)
    static let binaries = ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]

    private static func startServer() -> Bool {
        guard let path = binaries.first(where: { FileManager.default.isExecutableFile(atPath: $0) }),
              Shell.isAllowed(path, ["serve"]) else { return false }
        return server.withLock { running in
            if running?.isRunning == true { return true }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ["serve"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return false }
            running = process
            UserDefaults.standard.set(Int(process.processIdentifier), forKey: pidKey)
            return true
        }
    }

    public static func stopServer() {
        server.withLock { running in
            running?.terminate()
            running = nil
        }
        UserDefaults.standard.removeObject(forKey: pidKey)
    }

    /// The pid of the `ollama serve` Nova started, kept until it's stopped.
    static let pidKey = "ollamaServePid"

    /// After a crash (or `pkill`) the `ollama serve` Nova started keeps running: stop it on the next
    /// launch, only if that pid is still an Ollama binary.
    public static func stopOrphan() {
        let pid = pid_t(UserDefaults.standard.integer(forKey: pidKey))
        guard pid > 0 else { return }
        UserDefaults.standard.removeObject(forKey: pidKey)
        var path = [CChar](repeating: 0, count: 4096) // PROC_PIDPATHINFO_MAXSIZE
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
              isOllama(path.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }) else { return }
        kill(pid, SIGTERM)
    }

    /// Whether a running program's path is one of the Ollama binaries (brew links them into the Cellar).
    static func isOllama(_ executable: String) -> Bool {
        binaries.contains { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path == executable }
    }

    public func complete(_ prompt: String, system: String) async throws -> String {
        var request = URLRequest(url: base.appending(path: "api/generate"))
        request.httpMethod = "POST"
        request.timeoutInterval = 120 // a cold start loads ~5 GB first
        request.httpBody = try JSONEncoder().encode(Generate(
            model: model, prompt: prompt, system: system, stream: false,
            options: .init(temperature: 0.1, num_ctx: 8192, num_predict: 700), keep_alive: "5m", think: false))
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
        /// qwen3 thinks out loud first unless told not to: slower, and the thinking isn't the answer.
        let think: Bool
    }
    private struct Answer: Decodable { let response: String }
}
