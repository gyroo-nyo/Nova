import Testing
@testable import NovaKit

@Suite("Wake word")
struct WakeWordTests {
    let matcher = WakeWordMatcher()

    // Real recognizer outputs from testing "hey/oye Nova …".
    @Test("Wakes on real recognizer output and returns the command", arguments: [
        ("Hey Nova, what is running on port 3000?", "what is running on port 3000?"),
        ("koi Nova kya dikkat hai is code Mein?", "kya dikkat hai is code Mein?"),
        ("Nurva late night debugging ke liye kuch gaana Chala do", "late night debugging ke liye kuch gaana Chala do"),
        ("Oh, nova. Yeah, search this", "Yeah, search this"),
        ("oye nowa fix this", "fix this"),
        ("नोवा क्या दिक्कत है", "क्या दिक्कत है"),
    ])
    func wakes(input: String, command: String) {
        #expect(matcher.match(input) == WakeMatch(command: command))
    }

    @Test("Wake word alone gives an empty command")
    func wakeAlone() {
        #expect(matcher.match("Hey Nova.") == WakeMatch(command: ""))
    }

    @Test("Does not wake on similar words or on Nova mid-sentence", arguments: [
        "I never said that",
        "the novel is good",
        "navy blue shirt",
        "please name it nova",
        "run the tests",
        "",
    ])
    func ignores(input: String) {
        #expect(matcher.match(input) == nil)
    }
}
