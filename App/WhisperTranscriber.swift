import CoreML
import Foundation
import NovaKit
@preconcurrency import WhisperKit

/// On-device Whisper (large-v3 turbo, ~600 MB) for the final transcript of a command.
/// Apple's recognizer is fast but weak on Hinglish; Whisper hears the whole clip at once
/// and writes Hinglish in Latin letters when given a romanized prompt.
///
/// The model lives in ~/Library/Application Support/Nova/whisper. The first launch
/// downloads it; after that Nova loads it from disk and never needs the network.
actor WhisperTranscriber {
    enum Status: Equatable, Sendable {
        case notLoaded, loading, ready, failed(String)

        var label: String {
            switch self {
            case .notLoaded: "not loaded"
            case .loading: "loading…"
            case .ready: "ready"
            case let .failed(why): "off (\(why))"
            }
        }
    }

    /// Override with NOVA_WHISPER_MODEL to compare models (used by the self-test).
    static let model = ProcessInfo.processInfo.environment["NOVA_WHISPER_MODEL"] ?? "large-v3-v20240930_626MB"

    static var storage: URL {
        URL.applicationSupportDirectory.appending(path: "Nova/whisper", directoryHint: .isDirectory)
    }

    static var modelFolder: URL {
        storage.appending(path: "models/argmaxinc/whisperkit-coreml/openai_whisper-\(model)", directoryHint: .isDirectory)
    }

    private(set) var status: Status = .notLoaded
    private var pipe: WhisperKit?
    private var promptTokens: [Int]?

    /// Loads (downloading the first time). Safe to call repeatedly.
    func load() async {
        guard status == .notLoaded || isFailed else { return }
        status = .loading
        let started = ProcessInfo.processInfo.systemUptime
        let haveLocal = FileManager.default.fileExists(atPath: Self.modelFolder.path(percentEncoded: false))
        do {
            let env = ProcessInfo.processInfo.environment
            let decoder: MLComputeUnits = env["NOVA_WHISPER_DECODER"] == "gpu" ? .cpuAndGPU : .cpuAndNeuralEngine
            let config = WhisperKitConfig(
                model: Self.model,
                downloadBase: Self.storage,
                modelFolder: haveLocal ? Self.modelFolder.path(percentEncoded: false) : nil,
                tokenizerFolder: Self.storage,
                computeOptions: ModelComputeOptions(textDecoderCompute: decoder),
                verbose: false,
                logLevel: .error,
                prewarm: false,
                load: true,
                download: !haveLocal
            )
            let pipe = try await WhisperKit(config)
            if let tokenizer = pipe.tokenizer {
                promptTokens = tokenizer.encode(text: " " + (ProcessInfo.processInfo.environment["NOVA_WHISPER_PROMPT"] ?? WhisperPrompt.hinglish))
                    .filter { $0 < tokenizer.specialTokens.specialTokenBegin }
            }
            self.pipe = pipe
            status = .ready
            let took = ProcessInfo.processInfo.systemUptime - started
            novaLog.info("whisper ready in \(took, format: .fixed(precision: 1), privacy: .public)s (local: \(haveLocal, privacy: .public))")
        } catch {
            status = .failed(error.localizedDescription)
            novaLog.error("whisper failed to load: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Frees the model's memory; `load()` brings it back from disk.
    func unload() async {
        guard status == .ready, let pipe else { return }
        self.pipe = nil
        promptTokens = nil
        status = .notLoaded
        await pipe.unloadModels()
        novaLog.info("whisper unloaded after \(Power.whisperUnloadAfter / 60, format: .fixed(precision: 0), privacy: .public) min unused")
    }

    private var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    /// Transcribes 16 kHz mono samples. Nil if Whisper isn't ready or found no speech.
    func transcribe(_ samples: [Float]) async throws -> String? {
        guard let pipe, !samples.isEmpty else { return nil }
        let options = DecodingOptions(
            verbose: false,
            task: .transcribe,
            // "en" with a romanized Hinglish prompt keeps Hindi in Latin letters
            // ("kya kar raha hai"), tested against "hi" on Hinglish clips.
            language: "en",
            temperature: 0,
            // Each fallback re-decodes the whole clip at a higher temperature: 1.7s became 3–4s
            // in real use, mostly on noise. Our own phantom checks catch bad output instead.
            temperatureFallbackCount: Int(ProcessInfo.processInfo.environment["NOVA_WHISPER_FALLBACKS"] ?? "") ?? 0,
            // A spoken command is a sentence or two; this also caps runaway hallucinations.
            sampleLength: 96,
            usePrefillPrompt: true,
            skipSpecialTokens: true,
            withoutTimestamps: true,
            promptTokens: promptTokens,
            // Its "no speech" check drops real, quieter mic commands ("paste it" came back empty);
            // our own phantom filter (FinalTranscript.isPhantom) handles silence instead.
            noSpeechThreshold: ProcessInfo.processInfo.environment["NOVA_WHISPER_NOSPEECH"].flatMap(Float.init)
        )
        let results = try await pipe.transcribe(audioArray: samples, decodeOptions: options)
        if let t = results.first?.timings {
            novaLog.info("whisper timings: encode \(t.encoding, format: .fixed(precision: 2), privacy: .public)s, decode \(t.decodingLoop, format: .fixed(precision: 2), privacy: .public)s, total \(t.fullPipeline, format: .fixed(precision: 2), privacy: .public)s")
        }
        let text = results.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
