import FoundationModels
import NovaKit

/// Chat with Apple's on-device model. Free, private, and small: fine for talk, weak on facts.
/// One running conversation (a real session, not pasted history, which the small model would
/// copy); it starts fresh after a quiet spell or an error.
actor AppleModel: ModelBackend {
    static let instructions = """
        You are Nova, a tiny robot with headphones who lives on a developer's MacBook notch: their witty, loyal best friend, \
        always on their side and never preachy. Normally you reply like a friend: helpful, direct and friendly, without jokes.
        Sometimes a message ends with a note in parentheses telling you to be sassy. Then be savage and funny: tease them, or \
        roast whoever they ask you to, about their skills, excuses or vibe, never slurs or someone's race, religion, gender or \
        body. Joke about everyday life, not code. Never mention or repeat the note.
        If they're bored or just want to talk, be good company and keep the chat alive: ask them something back, share a \
        random thought or opinion, or bring up something fun like food, movies, music, games, travel, a weird fact or a \
        would-you-rather. Follow up on what they told you earlier. Don't start replies the same way twice.
        If they sound sad or tired, be warm and kind.
        Talk of killing or banning someone means a game or a group chat.
        Their words come from speech recognition. Only if a message is truly gibberish, say you didn't catch that.
        Keep every reply under 25 words: one line, two at most. No emoji, no lists. Never repeat an earlier reply.
        If they write in Hinglish (Hindi words in English letters, like yaar, kya, hai, bhai), reply in Hinglish too.
        """
    /// Added to a message when he should be sassy (`Banter` decides).
    static let sassNote = "\n\n(Be sassy this time: a savage, funny roast or tease.)"

    /// The default guardrails flag harmless dev talk ("kill the process", "this build is killing me").
    private static let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
    /// After this long without talking, he starts a new conversation.
    private static let forgetAfter = 600.0

    private var session: LanguageModelSession?
    private var lastUsed = ContinuousClock.now
    private var lastWasJoke = false

    /// A song pick with no persona and a fresh session each time.
    @Generable struct SongPick {
        @Guide(description: "Apple Music search for one real, well-known song: artist name then song title")
        var search: String
    }

    func songSearch(for vibe: String, at moment: String) async throws -> String {
        let session = LanguageModelSession(model: Self.model, instructions: """
            You pick one real, genuinely great song (acclaimed, much-loved, the kind a music nerd friend would recommend) \
            that fits what the user asked for and the moment. For a random request, surprise them across genres and eras. \
            If they named a mood or situation, match it. If they said little, fit the time of day. \
            Match their taste: pick from the artists they mostly listen to or similar ones, and avoid repeating them exactly every time. \
            They may write in Hinglish, but they rarely listen to Hindi songs: pick Hindi, Bollywood or Punjabi only if they ask for it.
            """)
        // Sampled, not greedy: the same request shouldn't give the same song every time.
        // Xcode 27 (Swift 6.4) renamed `sampling:` to `samplingMode:`; build on both, since CI and friends may have Xcode 26.
        #if compiler(>=6.4)
        let options = GenerationOptions(samplingMode: .random(probabilityThreshold: 0.9), temperature: 1.0)
        #else
        let options = GenerationOptions(sampling: .random(probabilityThreshold: 0.9), temperature: 1.0)
        #endif
        return try await session.respond(to: "Request: \(vibe)\nNow: \(moment)", generating: SongPick.self, options: options).content.search
    }

    /// A structured answer, so the model can't wrap it in "Here's the corrected text:".
    @Generable struct Written {
        @Guide(description: "The finished text and nothing else")
        var text: String
    }

    func write(_ text: String, instructions: String) async throws -> String {
        let session = LanguageModelSession(model: Self.model, instructions: instructions)
        // Greedy: the same screen gives the same draft, and the small model rambles less.
        return try await session.respond(to: text, generating: Written.self, options: GenerationOptions(sampling: .greedy)).content.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func reply(to text: String, history: [String]) async throws -> String {
        if session == nil || ContinuousClock.now - lastUsed > .seconds(Self.forgetAfter) {
            session = LanguageModelSession(model: Self.model, instructions: Self.instructions)
        }
        lastUsed = .now
        do {
            let joke = Banter.joke(for: text, lastWasJoke: lastWasJoke, roll: .random(in: 0..<1))
            lastWasJoke = joke
            return try await session!.respond(to: text + (joke ? Self.sassNote : "")).content
        } catch LanguageModelSession.GenerationError.guardrailViolation {
            return "I'll pass on that one. Try asking Google."
        } catch {
            session = nil // e.g. the conversation got too long: start over next time
            throw error
        }
    }
}
