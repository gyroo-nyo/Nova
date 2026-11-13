import NovaKit

/// Sample content for every face state, used by the debug menu until real commands exist.
@MainActor
final class DemoScript {
    private let model: HUDModel
    private var running: Task<Void, Never>?

    init(model: HUDModel) { self.model = model }

    static let samples: [(FaceState, HUDContent)] = [
        (.idle, .empty),
        (.listening, .empty),
        (.thinking, HUDContent(transcript: "kya dikkat hai is test mein")),
        (.speaking, HUDContent(
            reply: "Port 3000: node, PID 48211.",
            output: ["node  48211  you  IPv4  *:3000 (LISTEN)"],
            meta: "0.4s · lsof",
            keys: [KeyHint("esc", "dismiss")]
        )),
        (.success, HUDContent(
            reply: "Tests passed in auth.",
            chips: [ResultChip(.ok, 142, "ok"), ResultChip(.fail, 0, "fail")],
            meta: "3.2s · nova · main"
        )),
        (.failure, HUDContent(
            reply: "3 tests failed in auth.",
            output: [
                "SessionTests.refreshExpired",
                "  expected 200, got 401",
                "  Packages/NovaKit/Sources/Auth/session.swift:42",
            ],
            chips: [ResultChip(.fail, 3, "fail"), ResultChip(.ok, 139, "ok")],
            keys: [KeyHint("⏎", "open"), KeyHint("esc", "dismiss")]
        )),
        (.confirm, HUDContent(
            reply: "Apply this fix to session.swift?",
            output: ["- let user = fetchUser()", "+ let user = await fetchUser()"],
            keys: [KeyHint("⏎", "apply"), KeyHint("esc", "cancel")]
        )),
        (.muted, .empty),
    ]

    func stop() { running?.cancel() }

    func show(_ state: FaceState) {
        running?.cancel()
        let content = Self.samples.first { $0.0 == state }?.1 ?? .empty
        model.show(state, content)

        // Amber means "the mic is open". The mic isn't wired up yet, so a listening
        // preview must not linger and suggest it is.
        if state == .listening {
            running = Task { @MainActor [model] in
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                model.show(.idle)
            }
        }
    }

    /// A full request: listen → think → answer → back to idle.
    func playSequence() {
        running?.cancel()
        running = Task { @MainActor [model] in
            let steps: [(FaceState, HUDContent, Double)] = [
                (.listening, .empty, 2.0),
                (.thinking, HUDContent(transcript: "tests chalao auth module ke"), 3.6),
                (.speaking, Self.samples[3].1, 9),
                (.success, Self.samples[4].1, 3.5),
                (.idle, .empty, 0),
            ]
            for (state, content, hold) in steps {
                guard !Task.isCancelled else { return }
                model.show(state, content)
                if state == .thinking { model.working = true } // as if it's a slow job
                try? await Task.sleep(for: .seconds(hold))
            }
        }
    }
}
