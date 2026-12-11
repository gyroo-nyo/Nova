/// Everything you can say, for the "What can I say?" window. Each example is a real phrase:
/// a test routes every one through `Router`, so this list can't promise what Nova won't do.
public enum Commands {
    public struct Command: Sendable, Identifiable {
        public var id: String { say }
        public let say: String, does: String
        /// False for things that aren't spoken commands (the wake word, a shortcut, plain chat).
        public let routed: Bool
        init(_ say: String, _ does: String, routed: Bool = true) { self.say = say; self.does = does; self.routed = routed }
    }

    public struct Group: Sendable, Identifiable {
        public var id: String { title }
        public let title: String, symbol: String, commands: [Command]
        public init(title: String, symbol: String, commands: [Command]) { self.title = title; self.symbol = symbol; self.commands = commands }
    }

    public static let groups: [Group] = [
        Group(title: "Talk to Nova", symbol: "waveform", commands: [
            Command("Hey Nova", "Wakes him up. Say your command right after, then stop talking.", routed: false),
            Command("⌥ Space", "Talk without saying \"Hey Nova\".", routed: false),
            Command("Hold right ⌘", "Talk while you hold it, let go to send.", routed: false),
            Command("How's your day going?", "Anything that isn't a command is a chat.", routed: false),
            Command("What can you do?", "Opens this list."),
        ]),
        Group(title: "Music", symbol: "music.note", commands: [
            Command("Play some Kendrick Lamar", "The artist's best album, from track 1."),
            Command("Play Blinding Lights", "That song, then the rest of its album."),
            Command("Play something for late-night coding", "A song picked for the moment and your taste."),
            Command("Play the top songs", "Something from the charts."),
            Command("Play my workout playlist", "One of your playlists."),
            Command("Play more", "The artist's next best album."),
            Command("Play it again", "This song from the start."),
            Command("Play the album again", "This album from track 1."),
            Command("Next song", "Skips ahead. \"Previous song\" goes back."),
            Command("Previous song", "Goes back a song."),
            Command("Pause", "\"Resume\" carries on."),
            Command("Resume", "Carries on playing."),
            Command("Turn it up", "Louder. \"Turn it down\" is quieter."),
            Command("Turn it down", "Quieter."),
            Command("What's playing?", "The song, artist and album."),
        ]),
        Group(title: "Search and questions", symbol: "magnifyingglass", commands: [
            Command("Search swift actors", "A Google search in your default browser."),
            Command("Search this", "Searches the text you've selected."),
            Command("Search GitHub for swift actors", "GitHub's search."),
            Command("Search the docs for NavigationStack", "Apple's developer docs."),
            Command("Who is Linus Torvalds?", "Google AI Mode answers it in your browser."),
            Command("Weather in Delhi", "Live things (weather, prices, scores) go to Google AI Mode."),
            Command("What's the gold rate?", "Today's gold price, right in the notch."),
            Command("What time is it?", "The time and date."),
        ]),
        Group(title: "Code help (local)", symbol: "wrench.and.screwdriver", commands: [
            Command("Kya dikkat hai?", "Reads your selection, open file and screen and says what's wrong in a line. Runs on your Mac (Ollama)."),
            Command("Fix this", "Fixes the selection or the open file. Shows the change and waits for ⏎ first."),
        ]),
        Group(title: "Writing", symbol: "text.cursor", commands: [
            Command("Proofread this", "Fixes the spelling and grammar of the text you've selected, right where it is."),
        ]),
        Group(title: "Ask an AI", symbol: "bubble.left.and.text.bubble.right", commands: [
            Command("Ask ChatGPT what a monad is", "Sends it to the ChatGPT app, in your own account. Claude and Gemini work too."),
            Command("Send this error to Claude", "With a screenshot of your window. Nova asks before anything is sent."),
            Command("Tell him it still crashes", "A follow-up in the same chat."),
            Command("Ask Gemini in a new chat why my build fails", "Starts a fresh chat."),
            Command("Paste it", "Brings the AI's code back to where you were. Nova asks first."),
            Command("Replace the whole file with it", "Swaps the file for the AI's version (⌘Z undoes it). Nova asks first."),
        ]),
        Group(title: "Watch", symbol: "play.tv", commands: [
            Command("I want to watch Wednesday", "Opens it in Stremio where you left off, or on your movie site."),
            Command("I want to watch Vision Quest 1985", "A year (or \"the old one\") picks the right version."),
        ]),
        Group(title: "Games and apps", symbol: "gamecontroller", commands: [
            Command("Open Titanfall 2", "Games in CrossOver, Steam or on your Mac or drive; any app works too."),
            Command("Zen kholo", "Opens an app in Hinglish too."),
        ]),
        Group(title: "Developer", symbol: "terminal", commands: [
            Command("What's on port 3000?", "Which app is using it, with a way to stop it."),
        ]),
    ]

    /// "what can you do", "help", "kya kya kar sakte ho".
    public static func wanted(_ t: String) -> Bool {
        ["help", "commands", "help me nova"].contains(t)
            || ["what can you do", "what all can you do", "what can i say", "what can i ask", "what do you do", "show me the commands",
                "show the commands", "show commands", "list commands", "your commands", "kya kya kar sakte", "kya kar sakte ho", "kya kya kar sakta"]
                .contains { t.contains($0) }
    }
}
