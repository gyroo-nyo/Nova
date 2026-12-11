# Nova: Build Plan

A free, on-device macOS voice assistant that lives in the notch. Visual spec: [`DESIGN.md`](DESIGN.md).

## Ground rules
- **$0 to run.** Everything runs on device by default. Paid APIs are optional plug-ins that are off by default.
- **Portfolio-grade.** Public repo, README with a demo GIF, architecture diagram, tests, CI, and measured latency.
- **Safe by default.** Anything that writes, deletes, pushes or edits code shows the "wink" confirmation first.

## Machine
Apple M2 with 16 GB, macOS 27, Xcode, Apple Intelligence on.
Apps it drives: **Ghostty** (terminal), **VS Code**, **Zen** (browser) and **Music.app** (Apple Music, subscribed).

## Stack
| Part | Choice | Why |
|---|---|---|
| Wake / talk | Push-to-talk on ⌥Space first, then the "Hey Nova" wake word | A hotkey is reliable to start with |
| Speech to text | Apple `SpeechAnalyzer` (en-IN + hi-IN) for the wake word and live words; the mic level decides when you've finished; **WhisperKit** (large-v3 turbo, 626 MB, on-device) transcribes the whole clip for the final text, with a romanized Hinglish prompt | Tested: Whisper writes "kya kar raha hai tu" correctly where Apple wrote "Yadikatesh". Apple's text is the fallback if Whisper is slow (8s deadline) or missing |
| Intent and tools | Apple Foundation Models (on-device model with tool calling) | Free, fast, private; routes commands to tools |
| Code reasoning and writing | Ollama + `qwen3:8b` (local, ~5 GB) | The on-device Apple model is too small to fix code reliably |
| Optional cloud | Claude API behind the same `ModelBackend` protocol, off by default | Shows the swappable design |
| Screen context | ScreenCaptureKit + Vision OCR (on-device) | "This" works in any app |
| Selected text | Accessibility API | "Search this" or "fix this" on highlighted text |
| Voice out | AVSpeechSynthesizer | Free, built in |
| UI | SwiftUI + AppKit notch panel | Built to `DESIGN.md` |

## The commands (v1)

### 1. "Play a song for this situation" (examples: "late-night debugging ke liye kuch chala do", or just "play something")
- If you describe a vibe, Nova uses that. Otherwise it infers one from context: time of day, whether the last build/test failed, how long you've been coding.
- The model turns the vibe into an Apple Music search; the free iTunes Search API finds the song and Music.app plays it (MusicKit's catalog needs a paid developer ID). "Play my workout playlist" plays one of yours; "stop the music" and "agla gaana" pause and skip.
- Reply example: "Playing *Weightless*, calm, for a failing build at 2am." Face: success arcs.

### 2. "Kya dikkat hai?" (what's wrong here?)
- Until phase 5: sends a screenshot of the front window (after wink) to the AI app you last used (ChatGPT by default), waits for its answer and shows the first line in the notch, full answer copied.
- Gathers context in this order: selected text, then VS Code diagnostics or the open file, then OCR of the front window (Ghostty or anything else).
- Ollama explains the problem in 1–2 lines in the notch. A longer explanation goes to the clipboard.
- Reply example: "`session.ts:42`: `user` can be undefined here; the fetch has no await."

### 3. "Fix this"
- Same context gathering, then Ollama proposes a patch.
- It **always** shows the diff with the wink confirmation (⏎ apply, esc cancel). It never writes silently.
- The patch is applied to the file in VS Code, which reloads it. Undo is one keypress.

### 4. "Search this / search X in Zen"
- "This" means the selected text, otherwise the query you spoke.
- Opens Zen with a search for it: `open -a Zen "<search url>"`.
- Variants: "search docs for X" goes to the relevant docs site; "GitHub pe search karo" searches GitHub.

### 5. "Ask Claude / ChatGPT / Gemini about this" (examples: "send this error to Claude", "ChatGPT se pucho ye kya hai")
- "This" means the front window: Nova takes a screenshot (ScreenCaptureKit), reads the error off it with Vision OCR, and puts the screenshot plus a prompt on the clipboard.
- He opens the named app (Claude.app, ChatGPT.app or Gemini.app, your own accounts, no API keys) in a new chat and pastes. Pasting for you needs Accessibility; without it you press ⌘V.
- A screenshot can hold secrets, so sending always goes through wink first: "Send a screenshot of Ghostty to Claude?"
- Without "this", it sends just the spoken question as text.
- Follow-ups and new errors go to the same chat while you keep working (30 minutes since the last one): "tell him to use a vector instead" / "usko bolo…". "…in a new chat" or "naya chat" starts fresh.
- "Paste it" / "apply the changes" / "le aao": Nova presses the AI's Copy button on its latest answer (the code block if there is one) and, after wink with a preview, pastes it where you were (e.g. VS Code).

### 6. Normal conversation
- Anything that isn't a command is a chat with the on-device model, which remembers the last few turns.
- Replies keep the notch limits (1–2 sentences). A longer answer goes to the clipboard.
- The on-device model is small: good for chat and quick questions, not facts. For those, say "ask Claude".

### 8. "I want to watch X" (or "X dekhna hai")
- Opens X in Stremio. For a series, the episode you were on (read from Stremio's own watch history), or the next one if you'd finished it; otherwise S1 E1. Titles come from Cinemeta, Stremio's free catalog.
- Opens the movie or episode page only. You pick the stream.

### 7. Dev basics (to fill out the demo; pick later)
- "Port 3000 pe kya chal raha hai?" (what's on port 3000?) → `lsof`, reply with the process and PID, plus an option to kill it (with wink).
- "Tests chalao" (run the tests) → detects the project type, runs tests, replies `✓ 142 ok`.
- "Commit kar do" (commit this) → generates a commit message, then confirms with wink.

## Phases
| # | Build | Done when |
|---|---|---|
| 0 | git repo on GitHub, Xcode project (menu-bar app, no Dock icon), `CONTRIBUTING.md`, CI | App launches, CI is green |
| 1 | Notch pill and every face state from `DESIGN.md`, with a debug menu | Face lives in the notch |
| 2 | ⌥Space push-to-talk, waveform, transcript; **Hinglish test of SpeechAnalyzer vs WhisperKit** | Your Hinglish phrases transcribe correctly |
| 3 | Foundation Models intent routing, the `ModelBackend` protocol, tool registry, allowlist and wink confirmation; normal conversation (command 6); talking animation | Commands route to the right tool, and chat works |
| 4 | Commands 4 (search), 1 (music), 5 (ask another AI, with the screenshot) and 8 (watch), the easiest first | All three work by voice |
| 5 ✅ | Context gathering (selection, VS Code, OCR), Ollama, commands 2 and 3 | "Kya dikkat hai" and "fix this" work |
| 6 ✅ | Sound effects (instead of voice replies), wake word, history window, settings, latency metrics | Daily-driver ready |
| 7 ✅ | README, demo GIF, architecture diagram (portfolio site is a separate project, later) | Shareable |

## Open questions
- App name: "Nova" is a placeholder.
- Which dev basic (command 7) to build first.
