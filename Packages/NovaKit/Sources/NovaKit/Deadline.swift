import Synchronization

/// Runs `operation`, but returns nil after `seconds` even if the operation ignores
/// cancellation and keeps going. Use it around anything that could hang (model loads,
/// transcription) so Nova never gets stuck waiting.
///
/// Unlike a task group, this does not wait for the operation to finish after the
/// deadline: the operation is cancelled and left to wind down on its own.
public func withDeadline<T: Sendable>(
    seconds: Double,
    _ operation: @escaping @Sendable () async throws -> T
) async -> T? {
    let once = ResumeOnce<T?>()
    return await withCheckedContinuation { continuation in
        once.set(continuation)
        let work = Task {
            let value = try? await operation()
            once.resume(with: value)
        }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            work.cancel()
            once.resume(with: nil)
        }
    }
}

/// Resumes a continuation exactly once, from whichever side gets there first.
private final class ResumeOnce<T: Sendable>: Sendable {
    private let state = Mutex<(continuation: CheckedContinuation<T, Never>?, done: Bool)>((nil, false))

    func set(_ continuation: CheckedContinuation<T, Never>) {
        state.withLock { $0.continuation = continuation }
    }

    func resume(with value: T) {
        let continuation = state.withLock { s -> CheckedContinuation<T, Never>? in
            guard !s.done, let c = s.continuation else { return nil }
            s.done = true
            s.continuation = nil
            return c
        }
        continuation?.resume(returning: value)
    }
}
