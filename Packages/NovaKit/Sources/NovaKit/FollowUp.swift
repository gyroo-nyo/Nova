/// After a reply, Nova listens for your answer without the wake word. Talk nearby (friends,
/// a call) could then start a loop of him answering noise: real log, 7 replies in 40s to
/// chatter like "az awaz" and "vo". So a follow-up only counts when the whole-clip
/// recognizer clearly heard words, and only a few in a row; then it's "hey Nova" again.
public enum FollowUp {
    public static let maxInARow = 3

    /// `heard`: Whisper's (or Apple's final) text for the clip, nil if it heard nothing.
    /// `turn`: how many follow-ups in a row this is, starting at 1.
    public static func accepts(heard: String?, turn: Int) -> Bool {
        guard turn <= maxInARow, let heard else { return false }
        return heard.contains { $0.isLetter }
    }
}
